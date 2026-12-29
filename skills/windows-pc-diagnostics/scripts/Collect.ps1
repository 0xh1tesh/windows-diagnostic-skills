#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Survey','Storage','Memory','Startup','Load','Reliability','Gaming','Desktop','Hardware')]
    [string]$Mode = 'Survey',
    [ValidateRange(3,60)][int]$Seconds = 10,
    [ValidateSet('Baseline','Workload')][string]$Window = 'Baseline',
    [switch]$IncludeAppNames
)

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne 'Win32NT' -or [Environment]::OSVersion.Version.Major -lt 10) {
    throw 'Local collection requires Windows 10 or 11. Use a report from the intended computer.'
}
. "$PSScriptRoot/Evidence.ps1"
. "$PSScriptRoot/Contract.ps1"
. "$PSScriptRoot/Runner.ps1"
. "$PSScriptRoot/Findings.ps1"

$started = [datetime]::UtcNow
$clock = [Diagnostics.Stopwatch]::StartNew()
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$elevated = [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$identity.Dispose()
$scope = @(Get-ModeGroups $Mode)
$groups = @($scope | Where-Object { $_ -notin 'Load','Memory' })
$batchSize = 5
$observations = @(
    # Keep inventory work out of the timed workload sample.
    for ($index = 0; $index -lt $groups.Count; $index += $batchSize) {
        $last = [math]::Min($groups.Count - 1, $index + $batchSize - 1)
        Invoke-ProbeBatch -Groups $groups[$index..$last] -Seconds $Seconds -BudgetMs 6500 -IncludeAppNames:$IncludeAppNames
    }
)
$sample = $scope -contains 'Load' -or $scope -contains 'Memory'
if ($sample) {
    $group = if ($Mode -eq 'Memory') { 'Memory' } else { 'Load' }
    $warnings = @($observations | Where-Object {
        ($_.id -eq 'disk_health' -and $_.value -in 'warning','unhealthy') -or
        ($_.id -in 'reliability.disk_bad_blocks','reliability.ntfs_errors' -and $_.value -gt 0)
    })
    if ($warnings.Count) {
        $observations += New-Observation -Id load -Source Worker -Status skipped
    } else {
        # Reserve a bounded allowance for cold CIM providers, the first frame and worker startup.
        $observations += @(Invoke-ProbeBatch -Groups $group -Seconds $Seconds -BudgetMs ($Seconds * 1000 + 7500) -IncludeAppNames:$IncludeAppNames)
    }
}
$requested = if ($sample) { $Seconds } else { 0 }
$status = Get-Coverage $observations $requested
$report = [ordered]@{
    schemaVersion = 4
    run = [ordered]@{
        startedUtc = $started.ToString('o')
        target = 'local_windows'
        osBuild = [Environment]::OSVersion.Version.Build
        powerShell = $PSVersionTable.PSVersion.ToString()
        elevated = $elevated
        mode = $Mode
        window = $Window
        requestedSeconds = $requested
        durationSeconds = [math]::Round($clock.Elapsed.TotalSeconds, 2)
        status = $status
    }
    observations = $observations
    findings = @(Get-Findings -Observations $observations)
    changes = @()
}
ConvertTo-Json -InputObject $report -Depth 8 -Compress
