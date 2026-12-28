# Exercise worker boundaries in isolation, including early pipeline termination.
$ErrorActionPreference = 'Stop'
$folder = Join-Path (Split-Path $PSScriptRoot) 'skills/windows-pc-diagnostics/scripts'
. "$folder/Evidence.ps1"
. "$folder/Contract.ps1"

$fixture = Join-Path ([IO.Path]::GetTempPath()) ("Collector test {0}" -f [guid]::NewGuid())
$runnerFile = Join-Path $fixture 'Runner.ps1'
$workerFile = Join-Path $fixture 'Worker.ps1'
$signal = Join-Path $fixture 'ready.txt'
$packageFiles = @('Collect.ps1','Contract.ps1','Findings.ps1','Evidence.ps1','Read-Report.ps1')
$mockSampler = Join-Path $fixture 'Sampling.ps1'
[void][IO.Directory]::CreateDirectory($fixture)
try {
    Copy-Item -LiteralPath "$folder/Runner.ps1" -Destination $runnerFile
    $valid = New-Observation -Id free_gib -Source DriveInfo -Unit GiB -Value 12
    $json = ConvertTo-Json -InputObject @($valid) -Compress
    Set-Content -Encoding Ascii -LiteralPath $workerFile -Value @(
        'param($Group,$Seconds,$ParentId)'
        'if ($Group -eq "Memory") { [IO.File]::WriteAllText("$PSScriptRoot/ready.txt", "$PID"); Start-Sleep -Seconds 30; return }'
        'if ($Group -eq "Storage") { Start-Sleep -Seconds 30; return }'
        'if ($Group -eq "Device") { [Console]::Error.WriteLine("CANARY"); "C:\CANARY\host.exe"; exit 1 }'
        'if ($Group -eq "Desktop") { "CANARY invalid row"; return }'
        "'$json'"
    )
    . $runnerFile
    $start = (Get-Command Start-ProbeWorker).ScriptBlock
    $owned = [Collections.Generic.List[int]]::new()
    function Start-ProbeWorker($Group, $Seconds) {
        $worker = & $start -Group $Group -Seconds $Seconds
        $owned.Add($worker.process.Id)
        $worker
    }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $rows = @(Invoke-ProbeBatch -Groups Storage,Volume,Device,Desktop -Seconds 3 -BudgetMs 3500 *>&1)
    if ($clock.Elapsed.TotalSeconds -gt 9 -or $rows.Count -ne 4 -or
        $rows[0].status -ne 'timed_out' -or $rows[1].value -ne 12 -or
        $rows[2].status -ne 'failed' -or $rows[3].status -ne 'failed' -or
        ($rows | ConvertTo-Json -Compress) -match 'CANARY') { throw 'Worker failure isolation' }
    if ($owned.Count -ne 4 -or (Get-Process -Id $owned.ToArray() -ErrorAction SilentlyContinue)) {
        throw 'A worker outlived its timeout'
    }

    $owned.Clear()
    $first = Invoke-ProbeBatch -Groups Volume,Storage -Seconds 3 -BudgetMs 9000 | Select-Object -First 1
    if ($first.value -ne 12 -or $owned.Count -ne 2 -or (Get-Process -Id $owned.ToArray() -ErrorAction SilentlyContinue)) {
        throw 'Workers still running after pipeline cancellation'
    }

    # Stop a real PowerShell pipeline while its only worker is blocked.
    $shell = [powershell]::Create()
    try {
        [void]$shell.AddScript({
            param($Folder, $Entry)
            . "$Folder/Evidence.ps1"
            . $Entry
            Invoke-ProbeBatch -Groups Memory -Seconds 3 -BudgetMs 6500
        }).AddArgument($folder).AddArgument($runnerFile)
        $pending = $shell.BeginInvoke()
        $clock.Restart()
        while (!(Test-Path -LiteralPath $signal) -and !$pending.IsCompleted -and $clock.ElapsedMilliseconds -lt 5000) {
            Start-Sleep -Milliseconds 50
        }
        if (!(Test-Path -LiteralPath $signal)) { throw 'Isolated worker did not start' }
        $childId = [int][IO.File]::ReadAllText($signal)
        $clock.Restart()
        $shell.Stop()
        if ($clock.ElapsedMilliseconds -gt 2000 -or (Get-Process -Id $childId -ErrorAction SilentlyContinue)) {
            throw "Stop did not promptly cancel a running probe ($($clock.ElapsedMilliseconds) ms)"
        }
        Write-Output "Stop to worker exit: $($clock.ElapsedMilliseconds) ms."
    } finally { $shell.Dispose() }

    # A failure cleaning up one process must not strand later workers.
    & {
        $stop = (Get-Command Stop-ProbeWorker).ScriptBlock
        $stopped = [Collections.Generic.List[string]]::new()
        function Stop-ProbeWorker($Worker) {
            & $stop $Worker
            $stopped.Add($Worker.group)
            if ($Worker.group -eq 'Volume') { throw 'CANARY stop failure' }
        }
        $controlled = $false
        try { Invoke-ProbeBatch -Groups Volume,Desktop -Seconds 3 -BudgetMs 3500 | Out-Null }
        catch { $controlled = $_.Exception.Message -like 'Could not verify*' }
        if (!$controlled -or $stopped.Count -ne 2) { throw 'Worker cleanup incomplete or unfiltered' }
    }

    # Prove the public switch crosses the process boundary using synthetic names only.
    foreach ($name in $packageFiles) { Copy-Item -LiteralPath "$folder/$name" -Destination $fixture }
    Copy-Item -LiteralPath "$folder/Worker.ps1" -Destination $workerFile -Force
    Set-Content -LiteralPath $mockSampler -Encoding Ascii -Value @(
        'function Get-LoadEvidence([int]$Seconds,[switch]$MemoryOnly,[int]$ParentId,[switch]$IncludeAppNames) {'
        '    $label = if ($IncludeAppNames) { "SyntheticApp" } else { "UnexpectedName" }'
        '    $item = [pscustomobject]@{name=$label;samples=1;avgCpuPercent=42;peakCpuPercent=42;peakPrivateMiB=123}'
        '    New-Observation -Id sample_start -Source Stopwatch -Value ([datetimeoffset]::UtcNow.ToUnixTimeMilliseconds()) -Unit unix_ms'
        '    New-Observation -Id sample_seconds -Source Sampling -Value @(0.1) -Unit s'
        '    New-Observation -Id process.leaders -Source Sampling -Value @($item) -Unit processes'
        '    $label = if ($IncludeAppNames) { "SyntheticGroup" } else { "UnexpectedGroup" }'
        '    $app = [pscustomobject]@{name=$label;samples=1;avgCpuPercent=54;peakCpuPercent=54;peakPrivateMiB=301;peakProcesses=3}'
        '    New-Observation -Id application.leaders -Source Sampling -Value @($app) -Unit applications'
        '    New-Observation -Id application.unclassified -Source Sampling -Value @(0) -Unit count'
        '}'
    )
    $private = & "$fixture/Collect.ps1" -Mode Load -Seconds 3
    $explicit = & "$fixture/Collect.ps1" -Mode Load -Seconds 3 -IncludeAppNames
    if ($private -notmatch 'application.leaders' -or $private -match 'UnexpectedGroup|SyntheticGroup' -or
        $explicit -notmatch 'SyntheticGroup' -or ($explicit | & "$fixture/Read-Report.ps1") -match 'SyntheticGroup' -or
        ($explicit | & "$fixture/Read-Report.ps1" -IncludeAppNames) -notmatch 'SyntheticGroup') { throw 'Application group label boundary' }
    if ($private -notmatch 'process.leaders' -or $private -match 'UnexpectedName|SyntheticApp' -or
        $explicit -notmatch 'SyntheticApp' -or ($explicit | & "$fixture/Read-Report.ps1") -match 'SyntheticApp' -or
        ($explicit | & "$fixture/Read-Report.ps1" -IncludeAppNames) -notmatch 'SyntheticApp') { throw 'Application label boundary' }

    # Exercise the public survey with a fake drive alert, without any host probes.
    Set-Content -LiteralPath $runnerFile -Encoding Ascii -Value @(
        'function Invoke-ProbeBatch($Groups, $Seconds, $BudgetMs) {'
        '    if ($Groups -contains "Load") { throw "Workload must be skipped" }'
        '    if ($Groups -contains "Storage") {'
        '        New-Observation -Id disk_health -Source MSFT_Disk -Value warning'
        '    }'
        '}'
    )
    $report = & "$fixture/Collect.ps1" -Mode Survey | & "$folder/Read-Report.ps1" | ConvertFrom-Json
    $load = $report.observations | Where-Object id -eq 'load'
    if ($load.status -ne 'skipped' -or $report.findings[0].id -ne 'drive_warning' -or
        $report.run.status -ne 'partial' -or $report.changes.Count) { throw 'Survey ignored a drive alert' }
} finally {
    foreach ($name in $packageFiles) {
        $file = Join-Path $fixture $name
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    foreach ($file in $runnerFile,$workerFile,$mockSampler,$signal) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
    Remove-Item -LiteralPath $fixture
}
Write-Output 'Worker timeout, cancellation, cleanup, output filtering and drive safety stop passed.'
