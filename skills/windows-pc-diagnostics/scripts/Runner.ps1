# A blocked CIM provider or event log should cost one group, not the whole run.
function Start-ProbeWorker {
    param([ValidatePattern('^[A-Za-z]+$')][string]$Group, [int]$Seconds, [switch]$IncludeAppNames)

    $engine = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = Join-Path $PSHOME $engine
    $info.Arguments = '-NoLogo -NoProfile -NonInteractive -File "{0}" -Group {1} -Seconds {2} -ParentId {3}' -f
        (Join-Path $PSScriptRoot 'Worker.ps1'), $Group, $Seconds, $PID
    if ($IncludeAppNames -and $Group -in 'Load','Reliability') { $info.Arguments += ' -IncludeAppNames' }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($info)
    [pscustomobject]@{
        group = $Group
        process = $process
        output = $process.StandardOutput.ReadToEndAsync()
        errors = $process.StandardError.ReadToEndAsync()
    }
}

function Stop-ProbeWorker($Worker) {
    try {
        if (-not $Worker.process.HasExited) {
            try { $Worker.process.Kill() }
            catch { if (!$Worker.process.HasExited) { throw } }
            if (!$Worker.process.WaitForExit(1000)) { throw 'Worker exit was not confirmed.' }
        }
    } finally { $Worker.process.Dispose() }
}

function Invoke-ProbeBatch {
    param([string[]]$Groups, [int]$Seconds, [int]$BudgetMs, [switch]$IncludeAppNames)

    $clock = [Diagnostics.Stopwatch]::StartNew()
    $workers = [Collections.Generic.List[object]]::new()
    try {
        foreach ($group in $Groups) {
            try {
                $workers.Add((Start-ProbeWorker -Group $group -Seconds $Seconds -IncludeAppNames:$IncludeAppNames))
            } catch {
                New-Observation -Id $group.ToLowerInvariant() -Source Worker -Status (Get-ProbeStatus $_)
            }
        }
        foreach ($worker in $workers) {
            $id = $worker.group.ToLowerInvariant()
            # PowerShell cannot interrupt a long synchronous WaitForExit on Stop.
            while (!$worker.process.HasExited -and $clock.ElapsedMilliseconds -lt $BudgetMs) {
                Start-Sleep -Milliseconds 100
            }
            if (!$worker.process.HasExited) {
                New-Observation -Id $id -Source Worker -Status timed_out
                continue
            }
            try {
                if ($worker.process.ExitCode -ne 0 -or !$worker.output.Wait(500) -or
                    $worker.output.Result.Length -gt 262144) { throw 'Invalid response' }
                $rows = $worker.output.Result | ConvertFrom-Json -ErrorAction Stop
                if (!$rows) { throw 'Missing rows' }
                Assert-Observations @($rows) -Groups $worker.group -IncludeAppNames:$IncludeAppNames
                foreach ($row in $rows) { $row }
            } catch {
                New-Observation -Id $id -Source Worker -Status failed
            }
        }
    } finally {
        $unverified = $false
        foreach ($worker in $workers) {
            try { Stop-ProbeWorker $worker } catch { $unverified = $true }
        }
        if ($unverified) { throw 'Could not verify that all diagnostic workers exited. Collection stopped.' }
    }
}
