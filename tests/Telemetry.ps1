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
# The v2 and v3 fixtures predate hang attribution.
$report.observations = @($named | Where-Object id -notlike 'reliability.hang*') + @(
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

# Variable interval weighting for matched processes and simultaneous applications.
$wtTotals = @{}
$wtApps = @{}
$wtF0 = @{tasks=@{
    '1/10' = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
    '2/10' = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
    '3/10' = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
    '4/10' = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
    '5/10' = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
}}
$wtF1 = @{tasks=@{
    '1/10' = @{IDProcess=700001; Name='ProcA'; PercentProcessorTime=80; Timestamp_Sys100NS=1100; WorkingSetPrivate=100MB; PrivateBytes=100MB}
    '2/10' = @{IDProcess=700002; Name='ProcB'; PercentProcessorTime=20; Timestamp_Sys100NS=1100; WorkingSetPrivate=90MB; PrivateBytes=90MB}
    '3/10' = @{IDProcess=700003; Name='Suite'; PercentProcessorTime=50; Timestamp_Sys100NS=1100; WorkingSetPrivate=20MB; PrivateBytes=20MB}
    '4/10' = @{IDProcess=700004; Name='SUITE#1'; PercentProcessorTime=30; Timestamp_Sys100NS=1100; WorkingSetPrivate=30MB; PrivateBytes=30MB}
    '5/10' = @{IDProcess=700005; Name='Sparse#1'; PercentProcessorTime=40; Timestamp_Sys100NS=1100; WorkingSetPrivate=15MB; PrivateBytes=15MB}
    '6/10' = @{IDProcess=700006; Name='Sparse#2'; PercentProcessorTime=60; Timestamp_Sys100NS=1300; WorkingSetPrivate=15MB; PrivateBytes=15MB}
}}
$wtF0.tasks['6/10'] = @{PercentProcessorTime=0; Timestamp_Sys100NS=1000}
$null = Measure-Frame $wtF0 $wtF1 1 -Totals $wtTotals -AppTotals $wtApps -ParentId 999999

$wtF2 = @{tasks=@{
    '1/10' = @{IDProcess=700001; Name='ProcA'; PercentProcessorTime=170; Timestamp_Sys100NS=2000; WorkingSetPrivate=100MB; PrivateBytes=100MB}
    '2/10' = @{IDProcess=700002; Name='ProcB'; PercentProcessorTime=100; Timestamp_Sys100NS=1050; WorkingSetPrivate=90MB; PrivateBytes=90MB}
    '3/10' = @{IDProcess=700003; Name='Suite'; PercentProcessorTime=80; Timestamp_Sys100NS=1400; WorkingSetPrivate=20MB; PrivateBytes=20MB}
    '4/10' = @{IDProcess=700004; Name='SUITE#1'; PercentProcessorTime=60; Timestamp_Sys100NS=1400; WorkingSetPrivate=30MB; PrivateBytes=30MB}
    '5/10' = @{IDProcess=700005; Name='Sparse#1'; PercentProcessorTime=40; Timestamp_Sys100NS=1700; WorkingSetPrivate=15MB; PrivateBytes=15MB}
}}
$null = Measure-Frame $wtF1 $wtF2 1 -Totals $wtTotals -AppTotals $wtApps -ParentId 999999

$wtProcRows = @(Get-ProcessLeaders $wtTotals -IncludeAppNames)
$procA = $wtProcRows | Where-Object name -eq 'ProcA'
$procB = $wtProcRows | Where-Object name -eq 'ProcB'
Assert-Check ($procA.samples -eq 2 -and $procA.avgCpuPercent -eq 17.0 -and $procA.peakCpuPercent -eq 80.0) 'duration-weighted avgCpuPercent for variable interval lengths'
Assert-Check ($procB.samples -eq 1 -and $procB.avgCpuPercent -eq 20.0) 'reversed timestamp interval does not alter matched count or average'
Assert-Check ((@($procA.PSObject.Properties.Name) -join ',') -eq 'name,samples,avgCpuPercent,peakCpuPercent,peakPrivateMiB') 'process leader output shape unchanged'

$wtAppRows = @(Get-ProcessLeaders $wtApps -Applications -IncludeAppNames)
$suiteRow = $wtAppRows | Where-Object name -eq 'Suite'
$sparseRow = $wtAppRows | Where-Object name -eq 'Sparse'
Assert-Check ($suiteRow.samples -eq 2 -and $suiteRow.avgCpuPercent -eq 35.0 -and $suiteRow.peakCpuPercent -eq 80.0 -and $suiteRow.peakProcesses -eq 2) 'duration-weighted avgCpuPercent for simultaneous application shares'
Assert-Check ($sparseRow.samples -eq 2 -and $sparseRow.avgCpuPercent -eq 15.0 -and $sparseRow.peakCpuPercent -eq 60.0) 'duration-weighted app share handles differing worker intervals'
Assert-Check ((@($suiteRow.PSObject.Properties.Name) -join ',') -eq 'name,samples,avgCpuPercent,peakCpuPercent,peakPrivateMiB,peakProcesses') 'application leader output shape unchanged'

# Sparse/invalid data and legacy Sum/Samples fixture callers.
Assert-Check ($null -eq (Get-CpuDelta 0 ([double]::NaN) 100 1)) 'NaN counter delta is unknown'
Assert-Check ($null -eq (Get-CpuDelta 0 50 ([double]::PositiveInfinity) 1)) 'infinite elapsed delta is unknown'
Assert-Check ($null -eq (Get-CpuDelta -5 50 100 1)) 'negative counter delta is unknown'
$badBefore = @{tasks=@{
    '1/1' = @{PercentProcessorTime=0; Timestamp_Sys100NS=100}
    '2/1' = @{PercentProcessorTime=0; Timestamp_Sys100NS=$null}
    '3/1' = @{PercentProcessorTime=[double]::NaN; Timestamp_Sys100NS=100}
}}
$badAfter = @{tasks=@{
    '1/1' = @{IDProcess=710001; Name='BadMem'; PercentProcessorTime=10; Timestamp_Sys100NS=200; WorkingSetPrivate=[double]::NaN; PrivateBytes=[double]::PositiveInfinity}
    '2/1' = @{IDProcess=710002; Name='BadTs'; PercentProcessorTime=10; Timestamp_Sys100NS=200; WorkingSetPrivate=1MB; PrivateBytes=1MB}
    '3/1' = @{IDProcess=710003; Name='BadCpu'; PercentProcessorTime=10; Timestamp_Sys100NS=200; WorkingSetPrivate=1MB; PrivateBytes=-5}
}}
$badTotals = @{}
$badPoint = Measure-Frame $badBefore $badAfter 1 -Totals $badTotals -ParentId 999999
Assert-Check ($badTotals.Count -eq 0 -and $badPoint.max_private_bytes -eq 1MB) 'sparse and invalid counters are ignored cleanly'

$mixedFixtures = @{
    legacy = @{Name='Legacy'; Samples=2; Sum=30.0; Peak=20.0; Ram=2MB}
    zeroWeight = @{Name='ZeroWt'; Samples=2; Sum=30.0; WeightedSum=0.0; WeightSum=0.0; Peak=20.0; Ram=5MB}
    nanWeight = @{Name='NanWt'; Samples=2; Sum=30.0; WeightedSum=[double]::NaN; WeightSum=100.0; Peak=20.0; Ram=4MB}
    badSamples = @{Name='SkipMe'; Samples=0; Sum=10.0; Peak=10.0; Ram=10MB}
    fracSamples = @{Name='FracMe'; Samples=1.5; Sum=10.0; Peak=10.0; Ram=10MB}
}
$mixedRows = @(Get-ProcessLeaders $mixedFixtures -IncludeAppNames)
Assert-Check ($mixedRows.Count -eq 1) 'invalid timing and sample counts are excluded instead of zero-filled'
Assert-Check ((($mixedRows | Where-Object name -eq 'Legacy').avgCpuPercent) -eq 15.0) 'legacy Sum and Samples caller without timing fields preserved'

# Observer and parent excluded from max_private_bytes (matched and unmatched).
$privBefore = @{tasks=@{
    'obs/1' = @{PercentProcessorTime=0; Timestamp_Sys100NS=100}
    'par/1' = @{PercentProcessorTime=0; Timestamp_Sys100NS=100}
    'wrk/1' = @{PercentProcessorTime=0; Timestamp_Sys100NS=100}
}}
$privAfter = @{tasks=@{
    'obs/1' = @{IDProcess=$PID; Name='pwsh'; PercentProcessorTime=10; Timestamp_Sys100NS=200; WorkingSetPrivate=10MB; PrivateBytes=5GB}
    'par/1' = @{IDProcess=999999; Name='parent'; PercentProcessorTime=20; Timestamp_Sys100NS=200; WorkingSetPrivate=10MB; PrivateBytes=4GB}
    'wrk/1' = @{IDProcess=720001; Name='Worker'; PercentProcessorTime=30; Timestamp_Sys100NS=200; WorkingSetPrivate=20MB; PrivateBytes=200MB}
    'new/1' = @{IDProcess=720002; Name='NewProc'; PercentProcessorTime=0; Timestamp_Sys100NS=200; WorkingSetPrivate=30MB; PrivateBytes=300MB}
}}
$privPoint = Measure-Frame $privBefore $privAfter 1 -ParentId 999999
Assert-Check ($privPoint.max_private_bytes -eq 300MB) 'observer and parent excluded from max_private_bytes'
Assert-Check ($privPoint.sampler_cpu_percent -eq 10.0 -and $privPoint.max_process_percent -eq 30.0) 'observer CPU still recorded and parent excluded from max_process_percent'
$onlySelfPoint = Measure-Frame $privBefore @{tasks=@{'obs/1'=$privAfter.tasks['obs/1']; 'par/1'=$privAfter.tasks['par/1']}} 1 -ParentId 999999
Assert-Check ($null -eq $onlySelfPoint.max_private_bytes) 'max_private_bytes unknown when only observer and parent present'

# Deterministic tie ordering independent of hashtable insertion order.
$tieA = [ordered]@{}
$tieA['z/1'] = @{Name='Zeta'; Samples=2; WeightedSum=2000.0; WeightSum=100.0; Sum=40.0; Peak=20.0; Ram=10MB; PeakProcesses=1}
$tieA['a/1'] = @{Name='Alpha'; Samples=2; WeightedSum=2000.0; WeightSum=100.0; Sum=40.0; Peak=20.0; Ram=10MB; PeakProcesses=1}
$tieA['m/1'] = @{Name='Mid'; Samples=2; WeightedSum=2000.0; WeightSum=100.0; Sum=40.0; Peak=20.0; Ram=10MB; PeakProcesses=1}
$tieB = [ordered]@{}
$tieB['m/1'] = $tieA['m/1']
$tieB['z/1'] = $tieA['z/1']
$tieB['a/1'] = $tieA['a/1']
$orderA = (@(Get-ProcessLeaders $tieA -IncludeAppNames) | ForEach-Object name) -join ','
$orderB = (@(Get-ProcessLeaders $tieB -IncludeAppNames) | ForEach-Object name) -join ','
Assert-Check ($orderA -eq 'Alpha,Mid,Zeta' -and $orderB -eq 'Alpha,Mid,Zeta') 'deterministic CPU tie order for processes'
$appOrderA = (@(Get-ProcessLeaders $tieA -Applications -IncludeAppNames) | ForEach-Object name) -join ','
$appOrderB = (@(Get-ProcessLeaders $tieB -Applications -IncludeAppNames) | ForEach-Object name) -join ','
Assert-Check ($appOrderA -eq 'Alpha,Mid,Zeta' -and $appOrderB -eq 'Alpha,Mid,Zeta') 'deterministic tie order for applications'
$ramTieA = [ordered]@{}
$ramTieA['k2'] = @{Name='Beta'; Samples=1; WeightedSum=0.0; WeightSum=100.0; Sum=0.0; Peak=0.0; Ram=50MB}
$ramTieA['k1'] = @{Name='Alpha'; Samples=1; WeightedSum=0.0; WeightSum=100.0; Sum=0.0; Peak=0.0; Ram=50MB}
$ramTieB = [ordered]@{}
$ramTieB['k1'] = $ramTieA['k1']
$ramTieB['k2'] = $ramTieA['k2']
$ramOrderA = (@(Get-ProcessLeaders $ramTieA -IncludeAppNames) | ForEach-Object name) -join ','
$ramOrderB = (@(Get-ProcessLeaders $ramTieB -IncludeAppNames) | ForEach-Object name) -join ','
Assert-Check ($ramOrderA -eq 'Alpha,Beta' -and $ramOrderB -eq 'Alpha,Beta') 'deterministic RAM tie order for processes'
$anonTieA = [ordered]@{}
$anonTieA['2:10'] = @{Name=$null; Samples=1; WeightedSum=1000.0; WeightSum=100.0; Sum=10.0; Peak=15.0; Ram=10MB}
$anonTieA['1:10'] = @{Name=$null; Samples=1; WeightedSum=1000.0; WeightSum=100.0; Sum=10.0; Peak=20.0; Ram=10MB}
$anonTieB = [ordered]@{}
$anonTieB['1:10'] = $anonTieA['1:10']
$anonTieB['2:10'] = $anonTieA['2:10']
$anonA = (@(Get-ProcessLeaders $anonTieA) | ForEach-Object peakCpuPercent) -join ','
$anonB = (@(Get-ProcessLeaders $anonTieB) | ForEach-Object peakCpuPercent) -join ','
Assert-Check ($anonA -eq '20,15' -and $anonB -eq '20,15') 'deterministic anonymous tie order'

# Reliable computer-wide logical processor count mocks and Get-LoadEvidence regression.
& {
    function Get-CimInstance($ClassName, $Property, $Filter, $OperationTimeoutSec, $ErrorAction) {
        if ($ClassName -eq 'Win32_ComputerSystem') { [pscustomobject]@{NumberOfLogicalProcessors=128} }
    }
    Assert-Check ((Get-LogicalProcessorCount) -eq 128) 'prefer Win32_ComputerSystem logical processor count'
}
& {
    function Get-CimInstance($ClassName, $Property, $Filter, $OperationTimeoutSec, $ErrorAction) {
        if ($ClassName -eq 'Win32_ComputerSystem') { throw [InvalidOperationException]::new('unavailable') }
        if ($ClassName -eq 'Win32_Processor') {
            [pscustomobject]@{NumberOfLogicalProcessors=16}
            [pscustomobject]@{NumberOfLogicalProcessors=16}
        }
    }
    Assert-Check ((Get-LogicalProcessorCount) -eq 32) 'sum Win32_Processor sockets when ComputerSystem unavailable'
}
& {
    function Get-CimInstance($ClassName, $Property, $Filter, $OperationTimeoutSec, $ErrorAction) {
        if ($ClassName -eq 'Win32_ComputerSystem') { throw [InvalidOperationException]::new('unavailable') }
        if ($ClassName -eq 'Win32_Processor') {
            [pscustomobject]@{NumberOfLogicalProcessors=8}
            [pscustomobject]@{NumberOfLogicalProcessors=$null}
        }
    }
    Assert-Check ((Get-LogicalProcessorCount) -eq [Environment]::ProcessorCount) 'reject partial socket sum and fall back to Environment.ProcessorCount'
}
& {
    $state = @{Frame=0}
    function Start-Sleep($Milliseconds) {}
    function Get-Process($Id, $ErrorAction) { [pscustomobject]@{Id=$Id} }
    function Get-CimInstance($ClassName, $Property, $Filter, $OperationTimeoutSec, $ErrorAction) {
        switch ($ClassName) {
            'Win32_ComputerSystem' { [pscustomobject]@{NumberOfLogicalProcessors=160} }
            'Win32_PerfRawData_PerfOS_Memory' {
                [pscustomobject]@{AvailableMBytes=4096; CommittedBytes=8GB; CommitLimit=16GB; PageReadsPersec=10; Timestamp_Sys100NS=1000}
            }
            'Win32_PerfRawData_PerfProc_Process' {
                $state.Frame++
                $ts = if ($state.Frame -eq 1) { 1000 } else { 1100 }
                $cpu = if ($state.Frame -eq 1) { 0 } else { 8000 }
                [pscustomobject]@{IDProcess=$PID; ElapsedTime=1; Name='pwsh'; PercentProcessorTime=10; Timestamp_Sys100NS=$ts; PrivateBytes=5GB; WorkingSetPrivate=10MB}
                [pscustomobject]@{IDProcess=999999; ElapsedTime=1; Name='parent'; PercentProcessorTime=20; Timestamp_Sys100NS=$ts; PrivateBytes=4GB; WorkingSetPrivate=10MB}
                [pscustomobject]@{IDProcess=730001; ElapsedTime=1; Name='LoadApp'; PercentProcessorTime=$cpu; Timestamp_Sys100NS=$ts; PrivateBytes=250MB; WorkingSetPrivate=50MB}
            }
        }
    }
    $ev = @(Get-LoadEvidence -Seconds 1 -ParentId 999999 -IncludeAppNames)
    $evMaxProc = ($ev | Where-Object id -eq max_process_percent).value[0]
    $evMaxPriv = ($ev | Where-Object id -eq max_private_bytes).value[0]
    $evLeader = ($ev | Where-Object id -eq process.leaders).value[0]
    Assert-Check ($evMaxProc -eq 50.0) 'Get-LoadEvidence uses computer-wide logical processor count'
    Assert-Check ($evMaxPriv -eq 250MB) 'Get-LoadEvidence excludes observer and parent from max_private_bytes'
    Assert-Check ($evLeader.name -eq 'LoadApp' -and $evLeader.avgCpuPercent -eq 50.0) 'Get-LoadEvidence leader uses computer-wide logical processor count'
}
