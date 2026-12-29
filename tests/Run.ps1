[CmdletBinding()]
param([switch]$Smoke)

$ErrorActionPreference = 'Stop'
$skill = Join-Path (Split-Path $PSScriptRoot) 'skills/windows-pc-diagnostics'
$scripts = Join-Path $skill 'scripts'
$script:checks = 0
& "$PSScriptRoot/Package.ps1"

function Assert-Check($Condition, $Description) {
    if (-not $Condition) { throw "Failed: $Description" }
    $script:checks++
}

. "$scripts/Evidence.ps1"
. "$scripts/Contract.ps1"
. "$scripts/Findings.ps1"
. "$scripts/Probes.ps1"

function Test-Cases([string]$File) {
    $cases = Get-Content -LiteralPath "$PSScriptRoot/fixtures/$File.json" -Raw | ConvertFrom-Json
    foreach ($case in $cases) {
        $rows = foreach ($field in $case.PSObject.Properties) {
            if ($field.Name -in 'case','expected','mode') { continue }
            New-Observation -Id $field.Name -Value $field.Value -Source 'fixture' -Unit 'test'
        }
        $findings = @(Get-Findings -Observations @($rows))
        $actual = @($findings | ForEach-Object { $_.id }) -join ','
        Assert-Check ($actual -ceq ($case.expected -join ',')) "$($case.case) expected $($case.expected), got $actual"
        foreach ($finding in $findings) {
            Assert-Check ($finding.evidence.Count -gt 0) 'finding needs evidence'
            foreach ($ref in $finding.evidence) {
                Assert-Check ($ref -in $rows.id) "missing evidence $ref"
            }
        }
    }
}

Test-Cases storage
Test-Cases load
Test-Cases startup
Test-Cases gaming
Test-Cases survey
. "$scripts/Sampling.ps1"
Assert-Check ((Get-CpuDelta 2 4 1 4) -eq 50) 'normalize CPU by elapsed time and logical processors'
Assert-Check ($null -eq (Get-CpuDelta 3 1 1 4)) 'counter reset'
Assert-Check ($null -eq (Get-CpuDelta 0 2 0 4)) 'invalid interval'
$previous = @{ Ticks=3000; Transfers=20; Frequency=1000 }
Assert-Check ((Get-LatencyDelta $previous @{Ticks=3075; Transfers=25; Frequency=1000}) -eq 15) 'milliseconds per transfer'
Assert-Check ($null -eq (Get-LatencyDelta $previous $previous)) 'idle disk has no timing'
Assert-Check ($null -eq (Get-LatencyDelta $previous @{Ticks=0; Transfers=25; Frequency=1000})) 'disk counter reset'
$task = @{ElapsedTime=1000; IDProcess=1; PercentProcessorTime=100; Timestamp_Sys100NS=1000; PrivateBytes=4096}
$old = @{tasks=@{'1:1000'=$task}}
$new = @{tasks=@{'1:1000'=@{ElapsedTime=1000; IDProcess=1; PercentProcessorTime=180; Timestamp_Sys100NS=1100}}}
Assert-Check ((Measure-Frame $old $new 4).max_process_percent -eq 20) 'matched process CPU'
Assert-Check ($null -eq (Measure-Frame $old @{tasks=@{'1:1001'=$task}} 4).max_process_percent) 'skip reused PID'
Assert-Check ($null -eq (Measure-Frame $old @{tasks=@{}} 4).max_process_percent) 'exited process'
Assert-Check ((Get-VolumeMetrics -Drive 'E:' -Size 50GB -Free 0).free_percent -eq 0) 'zero free space is measured'
Assert-Check ((Get-VolumeMetrics -Drive 'D:' -Size 100GB -Free 25GB).system_drive -eq 'D:') 'non-C volume'
Assert-Check ($null -eq (Get-VolumeMetrics -Drive 'D:' -Size 0 -Free 0)) 'unknown capacity'
Assert-Check ($null -ne (Get-Command Get-VolumeEvidence -ErrorAction SilentlyContinue)) 'capacity independent of the physical storage provider'
Assert-Check ((New-Observation -Id graphics.adapters -Source 'Display CIM' -Unit count -Value 0).value -eq 0) 'namespaced metric'
Assert-Check ((New-Observation -Id missing -Source CIM -Value 2 -Status denied).value -eq $null) 'redact a failed metric'
Assert-Check ((New-Observation -Id missing -Source CIM -Value $null).status -eq 'unsupported') 'missing is not zero'
$sample = Get-Content "$PSScriptRoot/fixtures/failures.json" -Raw
$reviewed = $sample | & "$scripts/Read-Report.ps1"
Assert-Check ($reviewed -notmatch 'CANARY' -and $reviewed -match 'low_space') 'recompute advice from measurements'
function Assert-Rejected([string]$InputText, [string]$Reason) {
    $rejected = $false
    try { $InputText | & "$scripts/Read-Report.ps1" | Out-Null }
    catch { $rejected = $_.Exception.Message -notmatch 'CANARY' }
    Assert-Check $rejected $Reason
}
Assert-Rejected ($sample.Replace('"schemaVersion": 1','"schemaVersion": 99')) 'unknown version'
& {
    $report = $sample | ConvertFrom-Json
    $report.schemaVersion = 4
    $report.run.mode = 'Startup'
    $report.run.requestedSeconds = 0
    $report.observations = @(
        New-Observation -Id reliability.app_hangs -Source 'Windows event log' -Unit count -Value 6
        New-Observation -Id reliability.hangs_unattributed -Source 'Windows event log' -Unit count -Value 1
        New-Observation -Id reliability.hang_groups -Source 'Windows event log' -Unit apps -Value @(
            [pscustomobject]@{name='Editor.exe';hangs=4;lastAgeSeconds=120}
            [pscustomobject]@{name='Other.exe';hangs=1;lastAgeSeconds=$null}
        )
        New-Observation -Id startup.latest_boot_ms -Source 'Boot event log' -Unit ms -Value 42000
        New-Observation -Id startup.latest_main_path_ms -Source 'Boot event log' -Unit ms -Value 32000
        New-Observation -Id startup.latest_post_boot_ms -Source 'Boot event log' -Unit ms -Value 10000
        New-Observation -Id disk_mapping -Source Storage -Status unsupported
    )
    foreach ($row in $report.observations) { $row.atUtc = $report.run.startedUtc }
    $report.findings = @(Get-Findings $report.observations)
    $json = $report | ConvertTo-Json -Depth 8 -Compress
    $filtered = $json | & "$scripts/Read-Report.ps1"
    Assert-Check ($filtered -match 'recurring_hang' -and $filtered -notmatch 'Editor|Other.exe') 'recompute hang findings without revealing names'
    Assert-Check (($json | & "$scripts/Read-Report.ps1" -IncludeAppNames) -match 'Editor.exe') 'one report may identify a hang group'
    Assert-Rejected ($json.Replace('"schemaVersion":4','"schemaVersion":3')) 'reject v4 evidence in old reports'
    Assert-Rejected ($json.Replace('"hangs":4','"hangs":3')) 'unaccounted hang events'
    Assert-Rejected ($json.Replace('"hangs":4','"crashes":4')) 'crash field in hang table'
    Assert-Rejected ($json.Replace('Other.exe','EDITOR.EXE')) 'duplicate executable in hang events'
    Assert-Rejected ($json.Replace('Editor.exe','C:\\CANARY.exe')) 'paths in hang tables'
    Assert-Rejected ($json.Replace('"value":32000','"value":54000')) 'phase longer than boot'
    Assert-Rejected ($json.Replace('"value":32000','"value":32000.2')) 'fractional boot field'
    $report.observations = @($report.observations | Where-Object id -notlike 'startup.*')
    $report.observations[2].value = @()
    $report.observations[1].value = 0
    $report.observations[0].value = 0
    $report.findings = @()
    $none = $report | ConvertTo-Json -Depth 8 -Compress | & "$scripts/Read-Report.ps1"
    Assert-Check ($none -match 'hang_groups' -and $none -notmatch 'recurring_hang') 'observed zero hangs'
}
Assert-Rejected ($sample.Replace('["free_gib","free_percent"]','["free_gib","missing"]')) 'dangling evidence'
Assert-Rejected ($sample.Replace('0.75','"CANARY"')) 'wrong value type'
Assert-Rejected ($sample.Replace('DriveInfo','hostile CANARY')) 'unexpected source'
Assert-Rejected ($sample.Replace('"GiB"','"ms"')) 'wrong units'
Assert-Rejected ($sample.Replace('0.75','null')) 'absent observed value'
Assert-Rejected 'not-json CANARY' 'malformed input'
Assert-Rejected ($sample.Replace('DriveInfo','Registry setting')) 'provider cannot supply another metric'
Assert-Rejected ($sample.Replace('"changes": []','"changes": ["CANARY"]')) 'unexpected action history'
Assert-Rejected ($sample.Replace('0.75','-1')) 'negative free space'
Assert-Rejected ($sample.Replace('"requestedSeconds": 10','"requestedSeconds": 2')) 'invalid requested sample duration'
Assert-Rejected ('x' * 262145) 'oversize document'
Assert-Rejected ($sample.Replace('"Survey"','"Memory"')) 'storage data mislabeled as memory only'
Assert-Rejected ($sample.Replace('2026-05-01T10:00:01Z','2026-05-02T10:00:01Z')) 'observation outside the reported run'
$sparse = $sample | ConvertFrom-Json
$sparse.observations = @($sparse.observations[0],$sparse.observations[1])
$sparse.run.status = 'complete'
Assert-Rejected ($sparse | ConvertTo-Json -Depth 6) 'complete survey with missing providers'
$timedReport = $sample | ConvertFrom-Json
$timedReport.run.mode = 'Memory'
$timedReport.run.requestedSeconds = 3
$timedReport.findings = @()
$timedReport.observations = @(
    New-Observation -Id sample_start -Source Stopwatch -Value ([datetimeoffset]$timedReport.run.startedUtc).ToUnixTimeMilliseconds() -Unit unix_ms
    New-Observation -Id sample_seconds -Source Sampling -Value @(1,2,3) -Unit s
    New-Observation -Id available_mib -Source Sampling -Value @(1100,1050,1090) -Unit MiB
    New-Observation -Id gap.memory -Source Sampling -Status denied
)
foreach ($row in $timedReport.observations) { $row.atUtc = $timedReport.run.startedUtc }
$null = $timedReport | ConvertTo-Json -Depth 6 | & "$scripts/Read-Report.ps1"
$timedReport.observations[1].value = @(1,2,40)
Assert-Rejected ($timedReport | ConvertTo-Json -Depth 6) 'sample outside the reported run'
$timedReport.observations[1].value = @(1,2,3)
$timedReport.observations[2].value = @(1200,1000)
Assert-Rejected ($timedReport | ConvertTo-Json -Depth 6) 'misaligned series'
$timedReport.observations[2].id = 'cpu_percent'
$timedReport.observations[2].value = @(1,2,3)
$timedReport.observations[2].unit = 'percent'
Assert-Rejected ($timedReport | ConvertTo-Json -Depth 6) 'non-memory counter within a memory-only run'
$clockRows = @(
    New-Observation -Id sample_start -Source Stopwatch -Value 1710000000000 -Unit unix_ms
    New-Observation -Id sample_seconds -Source Sampling -Value @(1,2,3) -Unit s
    New-Observation -Id cpu_percent -Source Sampling -Status unsupported -Unit percent
)
Assert-Check ((Get-Coverage $clockRows) -eq 'blocked') 'a clock alone measures no performance'
$missing = New-Observation -Id available_mib -Source Sampling -Value @(1,$null,3) -Unit MiB
Assert-Check ((Get-Coverage @($clockRows[0],$clockRows[1],$missing)) -eq 'partial') 'a missing interval limits coverage'
$culture = [Threading.Thread]::CurrentThread.CurrentCulture
try {
    [Threading.Thread]::CurrentThread.CurrentCulture = [cultureinfo]'de-DE'
    $localized = $sample | & "$scripts/Read-Report.ps1" | ConvertFrom-Json
    Assert-Check ($localized.findings[0].id -eq 'low_space' -and $localized.observations[0].value -eq 0.75) 'decimal-comma culture'
} finally {
    [Threading.Thread]::CurrentThread.CurrentCulture = $culture
}
foreach ($invalid in @(@{Mode='Fix'}, @{Window='Unknown'}, @{Seconds=2}, @{Seconds=61}, @{Repair=$true})) {
    $rejected = $false
    try { & "$scripts/Collect.ps1" @invalid | Out-Null }
    catch [System.Management.Automation.ParameterBindingException] { $rejected = $true }
    Assert-Check $rejected "reject invalid collector arguments $($invalid.Keys)"
}
& { . "$PSScriptRoot/Telemetry.ps1" }
& "$PSScriptRoot/QuickStart.ps1"
& "$PSScriptRoot/QuickFlow.ps1"
& "$PSScriptRoot/SessionFix.ps1"
& "$PSScriptRoot/Containment.ps1"
if ($Smoke) {
    $storage = & "$scripts/Collect.ps1" -Mode Storage | & "$scripts/Read-Report.ps1" | ConvertFrom-Json
    Assert-Check ($storage.schemaVersion -eq 4) 'report version'
    $space = $storage.observations | Where-Object id -eq free_gib
    $volume = [IO.DriveInfo]::new([Environment]::SystemDirectory.Substring(0,2))
    Assert-Check ($space.status -eq 'observed' -and [math]::Abs($space.value - $volume.TotalFreeSpace/1GB) -lt 1) 'compare current space'
    Assert-Check ($storage.observations.id -contains 'disk_health' -or
        $storage.observations.id -contains 'disk_mapping' -or $storage.observations.id -contains 'storage') 'physical storage is accounted for'
    $raw = & "$scripts/Collect.ps1" -Mode Survey -Seconds 3
    Assert-Check ($raw -notmatch '"name":(?!null)') 'anonymous before offline filtering'
    $survey = $raw | & "$scripts/Read-Report.ps1" | ConvertFrom-Json
    Assert-Check ($survey.observations.id -contains 'hardware.cpu_package_c' -or $survey.observations.id -contains 'hardware') 'thermal coverage or worker gap'
    Assert-Check ($survey.observations.id -contains 'reliability.crash_groups' -or $survey.observations.id -contains 'reliability') 'crash coverage or worker gap'
    Assert-Check (($survey.observations.id -contains 'process.leaders' -and $survey.observations.id -contains 'gpu_3d_percent') -or $survey.observations.id -contains 'load') 'timed coverage or worker gap'
    Assert-Check (($survey.observations.id -contains 'application.leaders' -and $survey.observations.id -contains 'application.unclassified') -or $survey.observations.id -contains 'load') 'app coverage or worker gap'
    Assert-Check ($survey.observations.id -contains 'reliability.hang_groups' -or $survey.observations.id -contains 'reliability') 'hang coverage or worker gap'
    Assert-Check ($survey.observations.id -contains 'startup.latest_main_path_ms' -or $survey.observations.id -contains 'startup') 'boot phase or worker gap'
    Assert-Check ($survey.changes.Count -eq 0 -and $survey.run.durationSeconds -lt 30) 'bounded read-only survey'
    $failed = @($survey.observations | Where-Object { $_.source -eq 'Worker' -and $_.status -eq 'failed' })
    Assert-Check (!$failed.Count) "no failed workers: $($failed.id)"
    Assert-Check ($survey.observations.id -contains 'sample_seconds' -or $survey.findings.impact -contains 'urgent') 'timed sample or safety stop'
    Write-Output "Survey: $($survey.run.durationSeconds) seconds, $($survey.observations.Count) observations, $($survey.run.status)"
    foreach ($gap in $survey.observations | Where-Object { $_.source -eq 'Worker' -or $_.status -in 'failed','timed_out' }) {
        Write-Output "Survey gap $($gap.id) $($gap.status)"
    }
}
& "$PSScriptRoot/Inventory.ps1" -Smoke:$Smoke
Write-Output "Passed $script:checks checks ($($PSVersionTable.PSVersion))"
