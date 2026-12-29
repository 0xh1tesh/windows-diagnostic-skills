# Offline checks. Script entry tests use an isolated package with simulated providers.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$dir = Join-Path $root 'skills/quick-start-optimize'
$core = Join-Path $root 'skills/windows-pc-diagnostics/scripts'
$script:checks = 0
function Check($ok, $message) {
    if (!$ok) { throw "Quick Start failed - $message" }
    $script:checks++
}
function Reject([scriptblock]$operation, $message) {
    $caught = $false
    try { & $operation | Out-Null } catch { $caught = $true }
    Check $caught $message
}
$entry = Join-Path $dir 'scripts/Check.ps1'
Check (!(Test-Path -LiteralPath "$root/quick-start-optimize.ps1")) 'chat only, no shell launcher'
Reject { & $entry } 'never open a terminal questionnaire'
. "$dir/scripts/Guide.ps1"
. "$dir/scripts/Result.ps1"
. "$core/Evidence.ps1"
. "$core/Findings.ps1"
. "$core/Contract.ps1"
$routes = @{
    Switching='Load'; Work='Load'; Memory='Memory'; Overview='Survey'
    Stutter='Gaming'; Fps='Gaming'; Boot='Startup'; SignIn='Startup'
    Cpu='Load'; Ram='Load'; Apps='Load'; Battery='Hardware'; Heat='Hardware'
    Crashes='Reliability'; Hangs='Reliability'; Failures='Reliability'; Display='Reliability'; Restarts='Reliability'
    Space='Storage'; Drive='Storage'; Menus='Desktop'; Motion='Desktop'
}
$all = @(Get-QuickChoices)
Check ($all.Count -eq $routes.Count) 'all choices discoverable'
$metrics = Get-MetricContract
foreach ($key in $routes.Keys) {
    $plan = Get-QuickPlan -Focus $key
    Check ($plan.mode -eq $routes[$key] -and $plan.access -eq 'Guided' -and !$plan.names) "default for $key"
    Check ($plan.choice.measure -and $plan.choice.next -and $plan.scope) "testable outcome for $key"
    $groups = @(Get-ModeGroups $plan.mode)
    if ($groups -contains 'Load') { $groups += 'Memory' }
    foreach ($metric in $plan.choice.metrics) {
        Check ($metrics[$metric].group -in $groups) "$metric is in scope for $key"
    }
    if ($groups -contains 'Memory') {
        $work = Get-QuickPlan -Focus $key -Workload
        Check ($work.seconds -eq 30 -and $work.window -eq 'Workload' -and $plan.seconds -eq 10) "timing for $key"
    } else {
        Reject { Get-QuickPlan -Focus $key -Workload } "no artificial workloads for $key"
    }
}
foreach ($access in 'Review','Guided','Full') {
    $plan = Get-QuickPlan -Focus Memory -Access $access
    Check ($plan.mode -eq 'Memory' -and !$plan.names) 'access cannot silently expand collection or identify apps'
}
Reject { Get-QuickPlan -Focus Memory -IncludeAppNames } 'no identifying option in memory-only mode'
Reject { Get-QuickPlan -Focus Space -IncludeAppNames } 'no names in storage'
Reject { & $entry -Focus 'Ram; throw 1' -Run } 'deny arbitrary command fragments'
Reject { & $entry -Access Auto -Focus Cpu } 'no blanket authorization'
Reject { & $entry -Run } 'noninteractive run needs a focus'
Reject { & $entry -Focus Cpu -Run -Approved } 'diagnostic arguments cannot preapprove changes'
$preview = (& $entry -Focus Stutter -Access Full -Workload) -join ' '
Check ($preview -match 'Gaming' -and $preview -match '30' -and $preview -match 'host' -and $preview -match 'preview') 'no collection from a plan'
Check ((& $entry -Options | Out-String) -match 'SignIn') 'noninteractive discovery'
function New-TestReport($Mode,$Rows,$Seconds=0) {
    [pscustomobject]@{
        run=[pscustomobject]@{mode=$Mode;status=(Get-Coverage $Rows $Seconds);window='Baseline';requestedSeconds=$Seconds;durationSeconds=4}
        observations=@($Rows);findings=@(Get-Findings $Rows);changes=@()
    }
}
function Read-TestResult($Focus,$Report,$Access='Guided',$Experience='Unknown',[switch]$Names) {
    $plan = Get-QuickPlan -Focus $Focus -Access $Access -IncludeAppNames:$Names
    (Format-QuickResult $plan $Report -Experience $Experience) -join ' '
}
$storage = New-TestReport Storage @(
    New-Observation -Id free_gib -Source DriveInfo -Value 0.7 -Unit GiB
    New-Observation -Id free_percent -Source DriveInfo -Value 1 -Unit percent
    New-Observation -Id disk_health -Source MSFT_Disk -Value warning
)
$urgent = Read-TestResult Space $storage
Check ($urgent -match 'Protect|back up' -and $urgent -notmatch 'cleanup|repeat the task') 'urgent evidence overrides ordinary suggestions'
$good = New-TestReport Storage @(
    New-Observation -Id free_gib -Source DriveInfo -Value 125 -Unit GiB
    New-Observation -Id free_percent -Source DriveInfo -Value 50 -Unit percent
    New-Observation -Id disk_health -Source MSFT_Disk -Value healthy
)
Check ((Read-TestResult Space $good Review) -match '125.*GiB') 'use actual values'
$boot = New-TestReport Startup @(
    New-Observation -Id startup.boot_samples -Source 'Boot event log' -Status denied
    New-Observation -Id startup.registered_commands -Source 'Startup CIM' -Value 6 -Unit count
)
$before = Read-TestResult Boot $boot
$after = Read-TestResult SignIn $boot
Check ($before -match 'denied' -and $before -match 'unknown|inconclusive' -and $before -ne $after) 'distinguish boot from sign-in and handle missing evidence'
$load = New-TestReport Load @(
    New-Observation -Id cpu_percent -Source Sampling -Value @(94,95,96) -Unit percent
    New-Observation -Id available_mib -Source Sampling -Value @(1700,1800,1900) -Unit MiB
    New-Observation -Id sample_seconds -Source Sampling -Value @(1,2,3) -Unit s
    New-Observation -Id application.leaders -Source Sampling -Unit applications -Value @(
        [pscustomobject]@{name='CPUCanary';samples=3;avgCpuPercent=60;peakCpuPercent=68;peakPrivateMiB=42;peakProcesses=3}
        [pscustomobject]@{name='RamCanary';samples=3;avgCpuPercent=10;peakCpuPercent=14;peakPrivateMiB=1000;peakProcesses=7}
    )
) 3
$cpu = Read-TestResult Cpu $load -Names
$ram = Read-TestResult Ram $load -Names
Check ($cpu.IndexOf('CPUCanary') -ge 0 -and $cpu.IndexOf('CPUCanary') -lt $cpu.IndexOf('RamCanary')) 'sort CPU by average'
Check ($ram.IndexOf('RamCanary') -ge 0 -and $ram.IndexOf('RamCanary') -lt $ram.IndexOf('CPUCanary')) 'sort RAM by peak'
Check ((Read-TestResult Ram $load Full) -notmatch 'Canary') 'full access does not grant name disclosure'
Check ((Read-TestResult Switching $load Guided Missed) -match 'missed|did not occur') 'missed freeze overrides attribution'
Check ((Read-TestResult Work $load Guided Seen) -match 'CPU') 'workload-relevant evidence'
$high = New-TestReport Memory @(
    New-Observation -Id available_mib -Source Sampling -Value @(1500,1600,1800) -Unit MiB
    New-Observation -Id commit_percent -Source Sampling -Value @(92,95,94) -Unit percent
    New-Observation -Id page_reads_sec -Source Sampling -Value @(1,0,2) -Unit 'reads/s'
    New-Observation -Id sample_seconds -Source Sampling -Value @(1,2,3) -Unit s
) 3
$text = Read-TestResult Memory $high
Check ($text -match 'commit headroom' -and $text -notmatch 'caused|memory pressure confirmed') 'explain repeated low commit headroom without attribution'
$high.observations[1].value=@(40,95,44)
Check ((Read-TestResult Memory $high) -notmatch 'commit headroom') 'isolated commit spike'
$desktop = New-TestReport Desktop @(
    New-Observation -Id desktop.menu_delay_ms -Source 'Registry setting' -Unit ms -Value 400
    New-Observation -Id cpu_percent -Source Sampling -Value @(12,15,18) -Unit percent
    New-Observation -Id graphics -Source Worker -Status timed_out
) 3
$text = Read-TestResult Menus $desktop
Check ($text -match '400 ms' -and $text -match 'graphics timed_out' -and $text -notmatch 'inconclusive') 'independent gap is not an unanswered desktop question'
$blocked = New-TestReport Load @(New-Observation -Id load -Source Worker -Status timed_out) 10
Check ((Read-TestResult Switching $blocked) -match 'timed_out|timed out') 'blocked run is actionable'
$report = New-TestReport Reliability @(
    New-Observation -Id reliability.app_crashes -Source 'Windows event log' -Value 8 -Unit count
    New-Observation -Id reliability.crash_groups -Source 'Windows event log' -Unit apps -Value @(
        [pscustomobject]@{name='CrashCanary.exe';crashes=7;lastAgeSeconds=120}
    )
    New-Observation -Id reliability.crashes_unattributed -Source 'Windows event log' -Unit count -Value 1
)
Check ((Read-TestResult Crashes $report -Names) -match 'CrashCanary.exe') 'name requested for one run'
Check ((Read-TestResult Crashes $report) -notmatch 'Canary') 'no name carryover'
Check ((Read-TestResult Crashes $report) -match '7 of 8') 'crash attribution without names'
$both = Read-TestResult Apps $load
Check ($both -match 'CPU ranking.*Group 1.*RAM ranking.*Group 2' -and $both -notmatch 'Canary') 'same anonymous groups'
Check ((Read-TestResult Apps $load -Names) -match 'CPU ranking.*CPUCanary.*RAM ranking.*RamCanary') 'separate leaders'
$incidents = New-TestReport Reliability ($report.observations + @(
    New-Observation -Id reliability.app_hangs -Source 'Windows event log' -Value 128 -Unit count
    New-Observation -Id reliability.hang_groups -Source 'Windows event log' -Unit apps -Value @(
        [pscustomobject]@{name='HangCanary.exe';hangs=120;lastAgeSeconds=75}
    )
    New-Observation -Id reliability.hangs_unattributed -Source 'Windows event log' -Unit count -Value 8
))
$text = Read-TestResult Hangs $incidents -Names
Check ($text -match 'HangCanary.*120 of 128 hangs.*lower bound' -and $text -notmatch 'CrashCanary') 'hang-only names and cap'
Check ((Read-TestResult Crashes $incidents -Names) -notmatch 'HangCanary') 'crash-only names'
Check ((Read-TestResult Failures $incidents) -notmatch 'Canary') 'anonymous incidents'
Check ((Read-TestResult Failures $incidents -Names) -match 'CrashCanary.*HangCanary') 'both incident types'
$phases = New-TestReport Startup @(
    New-Observation -Id startup.latest_main_path_ms -Source 'Boot event log' -Unit ms -Value 23000
    New-Observation -Id startup.latest_post_boot_ms -Source 'Boot event log' -Unit ms -Value 41000
)
Check ((Read-TestResult Boot $phases) -match 'Main path.*23 s.*Post-boot.*41 s') 'separate boot phases'
$pause = New-TestReport Memory @(
    New-Observation -Id available_mib -Source Sampling -Unit MiB -Value @(1024,250,290,280,800)
    New-Observation -Id commit_percent -Source Sampling -Unit percent -Value @(75,95,99,90,88)
    New-Observation -Id page_reads_sec -Source Sampling -Unit 'reads/s' -Value @(0,14,21,27,0)
    New-Observation -Id sample_seconds -Source Sampling -Unit s -Value @(1,2,3,4,5)
) 5
$pause.run.window='Workload'
Check ((Read-TestResult Memory $pause) -match 'memory_pressure.*2.*3.*4') 'show aligned signal times'
$pause.observations[1].value=@(75,95,$null,90,88)
$pause.findings = @(Get-Findings $pause.observations)
Check ((Read-TestResult Memory $pause) -match '4/5 valid' -and (Read-TestResult Memory $pause) -notmatch 'memory_pressure') 'gaps are not measurements'
Check ((Read-TestResult Memory $pause Review) -notmatch 'Next:|Success:') 'review ends at evidence'
Write-Output "Quick Start passed $script:checks checks ($($PSVersionTable.PSVersion))."
