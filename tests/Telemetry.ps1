# Called in an isolated scope by Run.ps1. No Windows providers in these cases.
. "$scripts/Inventory.ps1"
function Get-InventoryEvents($Log,$EventProvider,$EventId,$Since,$Limit,$Level) {
    if ($EventProvider -ne 'Application Error') { return }
    foreach ($label in 'Canary.exe','canary.EXE','Canary.exe','Other.exe','C:\Private\Path.exe','', 'bad|name.exe') {
        $event = [pscustomobject]@{ TimeCreated=$Since.AddDays(7).AddSeconds(-42); label=$label }
        $event | Add-Member ScriptMethod ToXml {
            '<Event xmlns="urn:events"><EventData><Data Name="AppName">' + $this.label +
                '</Data><Data Name="AppPath">C:\Private\Canary.exe</Data></EventData></Event>'
        }
        $event
    }
    [pscustomobject]@{ TimeCreated=(Get-Date).AddSeconds(-60) }
}
function Get-InventoryCimRows($Class,$Property,$Filter,$Namespace,$Limit) {
    switch ($Class) {
        'Win32_OperatingSystem' { [pscustomobject]@{LastBootUpTime=(Get-Date).AddHours(-2)} }
        'Win32_Battery' { [pscustomobject]@{ EstimatedChargeRemaining=65 } }
        'BatteryStaticData' { [pscustomobject]@{ InstanceName='secret'; DesignedCapacity=50000 } }
        'BatteryFullChargedCapacity' { [pscustomobject]@{ InstanceName=$batteryId; FullChargedCapacity=42500 } }
        'BatteryCycleCount' { [pscustomobject]@{ InstanceName='secret'; CycleCount=213 } }
        'Sensor' {
            if ($Namespace -like '*Libre*') { throw [UnauthorizedAccessException]::new() }
            [pscustomobject]@{ Name='CPU Package'; Value=51.5; SensorType='Temperature' }
            [pscustomobject]@{ Name='GPU Core'; Value=64; SensorType='Temperature' }
            [pscustomobject]@{ Name='CPU Package'; Value=255; SensorType='Temperature' }
            [pscustomobject]@{ Name='GPU Core'; Value=91; SensorType='Load' }
        }
        'Win32_PerfFormattedData_Counters_ProcessorInformation' {
            [pscustomobject]@{ PercentPerformanceLimit=85; ProcessorFrequency=2880 }
        }
    }
}
$anonymous = @(Get-ReliabilityEvidence)
$groups = ($anonymous | Where-Object id -eq reliability.crash_groups).value
Assert-Check ($groups.Count -eq 2 -and $groups[0].crashes -eq 3 -and $groups[0].lastAgeSeconds -eq 42) 'case-insensitive crash grouping and age'
Assert-Check (($anonymous | ConvertTo-Json -Depth 6) -notmatch 'canary|private|exe') 'crash names private by default'
Assert-Check (($anonymous | Where-Object id -eq reliability.crashes_unattributed).value -eq 4) 'malformed and unnamed events preserve totals'
$named = @(Get-ReliabilityEvidence -IncludeAppNames)
Assert-Observations $named -Groups Reliability -Complete -IncludeAppNames
Assert-Check (($named | Where-Object id -eq reliability.crash_groups).value[0].name -eq 'canary.exe') 'allowed executable basename'
Assert-Check (($named | ConvertTo-Json -Depth 6) -notmatch 'Private|bad\|') 'never disclose a path'
$findings = @(Get-Findings $named)
Assert-Check ($findings.Count -eq 1 -and $findings[0].id -eq 'recurring_crash') 'prefer repeated app evidence'
$totals = @{}
$before = @{tasks=@{}}
$after = @{tasks=@{}}
foreach ($k in 1..8) {
    $before.tasks["$k/0"] = @{ PercentProcessorTime=0; Timestamp_Sys100NS=100 }
    $after.tasks["$k/0"] = @{ IDProcess=($k+500000); Name="Demo$k#2"; PercentProcessorTime=(10*$k); Timestamp_Sys100NS=200; WorkingSetPrivate=((10-$k)*1MB) }
}
$after.tasks['7/0'].IDProcess = $PID
$after.tasks['8/0'].IDProcess = 888888
$after.tasks['6/0'].Name = 'C:\Private'
$after.tasks['5/0'].Name = 'Demo5#1'
$after.tasks['3/1'] = @{ IDProcess=500003; WorkingSetPrivate=20GB }
foreach ($pass in 1..2) { $null = Measure-Frame $before $after 2 -Totals $totals -ParentId 888888 }
$leaders = @(Get-ProcessLeaders $totals)
Assert-Check ($leaders.Count -eq 6 -and $leaders[0].avgCpuPercent -eq 30 -and $leaders[0].samples -eq 2) 'top CPU and RAM union excludes sampler, collector and reused PID'
Assert-Check (($leaders | ConvertTo-Json) -notmatch 'Demo|Private"|50000|888888') 'no process names or IDs by default'
$leaders = @(Get-ProcessLeaders $totals -IncludeAppNames)
Assert-Check ($null -eq $leaders[0].name -and $leaders[1].name -ceq 'Demo5') 'drop unsafe names and strip instance suffixes'
Assert-Check (($leaders | Measure-Object peakPrivateMiB -Maximum).Maximum -eq 9) 'use private working set for RAM'
$gpuOld = @{}
$gpuNew = @{}
foreach ($instance in 'pid_1_luid_0x0_0x1_phys_0_eng_0_engtype_3D','pid_2_luid_0x0_0x1_phys_0_eng_0_engtype_3D','pid_3_luid_0x0_0x1_phys_0_eng_1_engtype_3D') {
    $gpuOld[$instance]=@{ UtilizationPercentage=10; Timestamp_Sys100NS=100 }
    $gpuNew[$instance]=@{ UtilizationPercentage=40; Timestamp_Sys100NS=200 }
}
Assert-Check ((Get-GpuDelta $gpuOld $gpuNew) -eq 60) 'sum processes on the same GPU engine only'
Assert-Check ($null -eq (Get-GpuDelta @{} $gpuNew)) 'unmatched GPU instances are unknown'
$batteryId = 'secret'
$hw = @{}
$hardware = @(Get-HardwareEvidence)
Assert-Observations $hardware -Groups Hardware -Complete
foreach ($row in $hardware) { $hw[$row.id]=$row.value }
Assert-Check ($hw.'hardware.battery_charge_percent' -eq 65 -and $hw.'hardware.full_to_design_percent' -eq 85 -and $hw.'hardware.battery_cycles' -eq 213) 'charge, capacity ratio and cycles'
Assert-Check ($hw.'hardware.cpu_package_c' -eq 51.5 -and $hw.'hardware.gpu_core_c' -eq 64) 'fallback sensor, label, type and value limits'
Assert-Check ($hw.'hardware.cpu_limit_percent' -eq 85 -and $hw.'hardware.cpu_frequency_mhz' -eq 2880) 'performance limit and clock'
Assert-Check (($hardware | ConvertTo-Json) -notmatch 'secret') 'battery instance remains private'
$batteryId = 'another'
Assert-Check (($null -eq (Get-HardwareEvidence | Where-Object id -eq hardware.full_to_design_percent).value)) 'no ratio for mismatched batteries'
$report = $sample | ConvertFrom-Json
$report.schemaVersion=2
$report.run.startedUtc=[datetime]::UtcNow.AddSeconds(-5).ToString('o')
$report.observations = @($named) + @(
    New-Observation -Id sample_start -Source Stopwatch -Value ([datetimeoffset]::UtcNow.ToUnixTimeMilliseconds()) -Unit unix_ms
    New-Observation -Id sample_seconds -Source Sampling -Value @(1,2) -Unit s
    New-Observation -Id process.leaders -Source Sampling -Unit processes -Value $leaders
)
$report.findings=$findings
$json = $report | ConvertTo-Json -Depth 8 -Compress
Assert-Check (($json | & "$scripts/Read-Report.ps1") -notmatch 'canary|Demo5') 'offline reader independently redacts'
Assert-Check (($json | & "$scripts/Read-Report.ps1" -IncludeAppNames) -match 'Demo5') 'reader opt-in'
Assert-Rejected ($json.Replace('Demo5','a/b')) 'path in leader table'
Assert-Rejected ($json.Replace('"samples":2','"samples":9')) 'impossible process coverage'
Assert-Rejected ($json.Replace('"crashes":3','"crashes":10')) 'impossible crash count'
Assert-Rejected ($json.Replace('"name":"Demo5"','"name":"Demo5","pid":42')) 'extra table fields'
Assert-Rejected ($json.Replace('"schemaVersion":2','"schemaVersion":1')) 'new metrics in a legacy report'

# The browser workers have different RAM peaks. Their sum never exceeds 130 MiB.
$apps = @{}
$instances = @{}
$left = @{tasks=@{}}
$right = @{tasks=@{}}
foreach ($i in 1..10) {
    $key = "$i/1000"
    $left.tasks[$key] = @{PercentProcessorTime=0; Timestamp_Sys100NS=10000}
    $right.tasks[$key] = @{IDProcess=(600000+$i); Name="Editor$i"; PercentProcessorTime=1300; Timestamp_Sys100NS=20000; WorkingSetPrivate=110MB}
}
$right.tasks['1/1000'].Name = 'Browser'
$right.tasks['2/1000'].Name = 'BROWSER#4'
$right.tasks['3/1000'].Name = 'C:\Private'
$right.tasks['4/1000'].IDProcess = $PID
$right.tasks['5/1000'].IDProcess = 888888
$right.tasks['6/1000'].Name = 'BrowserHelper'
$right.tasks['7/1000'].Name = 'Browser#1'
$right.tasks['7/1000'].WorkingSetPrivate = 10MB
$right.tasks['7/1000'].PercentProcessorTime = 0
$right.tasks['8/1000'].Name = 'Browser#2'
$left.tasks.Remove('8/1000')
foreach ($pass in 1..2) {
    $right.tasks['1/1000'].WorkingSetPrivate = @(0,90MB,20MB)[$pass]
    $right.tasks['2/1000'].WorkingSetPrivate = @(0,30MB,95MB)[$pass]
    $right.tasks['1/1000'].PercentProcessorTime = @(0,1004,504)[$pass]
    $right.tasks['2/1000'].PercentProcessorTime = 1004
    $point = Measure-Frame $left $right 1 -Totals $instances -AppTotals $apps -ParentId 888888
}
$appRows = @(Get-ProcessLeaders $apps -Applications -IncludeAppNames)
Assert-Check ($appRows.Count -eq 4 -and $appRows[0].name -eq 'Browser') 'group all named workers before ranking and keep helpers distinct'
Assert-Check ($appRows[0].samples -eq 2 -and $appRows[0].peakProcesses -eq 3) 'one app sample per pass with concurrent worker count'
Assert-Check ($appRows[0].peakPrivateMiB -eq 130) 'sum concurrent RAM before finding the peak'
Assert-Check ($appRows[0].avgCpuPercent -eq 17.6 -and $appRows[0].peakCpuPercent -eq 20.1) 'aggregate CPU shares before rounding'
Assert-Check ($point.'application.unclassified' -eq 1) 'count unsafe names without disclosing them'
Assert-Check (!@(Get-ProcessLeaders $apps -Applications | Where-Object { $null -ne $_.name }).Count) 'anonymous app ranking'
Assert-Check (@(Get-ProcessLeaders $instances -IncludeAppNames | Where-Object name -eq Browser).Count -eq 0) 'app wins even when all workers fall outside individual leaders'
$right.tasks.Remove('2/1000')
$right.tasks.Remove('7/1000')
$right.tasks['1/1000'].WorkingSetPrivate = 25MB
$null = Measure-Frame $left $right 1 -Totals $instances -AppTotals $apps -ParentId 888888
$shrunk = Get-ProcessLeaders $apps -Applications -IncludeAppNames | Where-Object name -eq Browser
Assert-Check ($shrunk.samples -eq 3 -and $shrunk.peakProcesses -eq 3 -and $shrunk.peakPrivateMiB -eq 130 -and $shrunk.avgCpuPercent -eq 13.4) 'retire exited workers without losing past peaks'
$many = @{}
foreach ($i in 1..12) { $many[$i]=@{Name="App$i";Samples=1;Peak=$i;Sum=$i;Ram=((13-$i)*1MB);PeakProcesses=1} }
$top = @(Get-ProcessLeaders $many -Applications -IncludeAppNames)
Assert-Check ($top.Count -eq 10 -and $top[0].name -eq 'App12' -and $top[5].name -eq 'App1') 'five groups per resource across the whole window'
$report.schemaVersion=3
$report.observations += @(
    New-Observation -Id application.leaders -Source Sampling -Unit applications -Value $appRows
    New-Observation -Id application.unclassified -Source Sampling -Unit count -Value @(1,1)
)
$appJson = $report | ConvertTo-Json -Depth 8 -Compress
Assert-Check (($appJson | & "$scripts/Read-Report.ps1") -notmatch 'Browser|Editor|Canary|Demo5') 'redact all three tables independently'
Assert-Check (($appJson | & "$scripts/Read-Report.ps1" -IncludeAppNames) -match 'Browser') 'explicit app import'
Assert-Rejected ($appJson.Replace('"peakProcesses":3','"peakProcesses":0')) 'empty app group'
Assert-Rejected ($appJson.Replace('"peakProcesses":3','"peakProcesses":1.5')) 'fractional process count'
Assert-Rejected ($appJson.Replace('"schemaVersion":3','"schemaVersion":2')) 'reject new table in schema 2'
Assert-Rejected ($appJson.Replace('BrowserHelper','browser')) 'reject duplicate named app'
Assert-Rejected ($appJson.Replace('BrowserHelper','bad/path')) 'reject path in app name'
Assert-Rejected ($appJson.Replace('"peakProcesses":3','"peakProcesses":3,"pid":1')) 'reject extra app fields'
Assert-Rejected ($appJson.Replace('"samples":2,"avgCpuPercent":17.6','"samples":4,"avgCpuPercent":17.6')) 'reject impossible app coverage'
$empty = @(Get-CrashAttribution @() (Get-Date))
Assert-Check ($empty[0].value -is [array] -and $empty[0].value.Count -eq 0 -and $empty[1].value -eq 0) 'no events keeps an empty table'
$solo = @(Get-CrashAttribution @((Get-InventoryEvents Application 'Application Error' 1000 (Get-Date).AddDays(-7))[0]) (Get-Date))
Assert-Check ($solo[0].value -is [array] -and $solo[0].value.Count -eq 1) 'single entry remains a table'
Assert-Check (@(Get-ProcessLeaders @{}).Count -eq 0) 'no matched processes'
Assert-Check (@(Get-ProcessLeaders @{a=$totals['1/0']}).Count -eq 1) 'deduplicate CPU and RAM leader'
foreach ($key in $gpuNew.Keys) { $gpuNew[$key].UtilizationPercentage = 0 }
Assert-Check ($null -eq (Get-GpuDelta $gpuOld $gpuNew)) 'GPU counter reset'
& {
    function Get-InventoryCimRows($Class,$Property,$Filter,$Namespace,$Limit) {
        if ($Class -eq 'Sensor') { throw [UnauthorizedAccessException]::new() }
        if ($Class -eq 'BatteryStaticData') { [pscustomobject]@{InstanceName='one'; DesignedCapacity=0} }
        if ($Class -eq 'BatteryFullChargedCapacity') { [pscustomobject]@{InstanceName='one'; FullChargedCapacity=47000} }
    }
    $gaps = @(Get-HardwareEvidence)
    Assert-Check (!@($gaps | Where-Object status -eq observed).Count) 'absent sensors and zero capacity are unknown'
    Assert-Check (($gaps | Where-Object id -eq hardware.gpu_core_c).status -eq 'denied') 'denied temperature survives provider fallback'
}
