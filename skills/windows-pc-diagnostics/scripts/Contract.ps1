# Validate the data contract at both the local and imported report boundaries.
function Test-Number($Value) {
    ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or
        $Value -is [decimal] -or $Value -is [uint32] -or $Value -is [uint64]) -and
        ![double]::IsNaN($Value) -and ![double]::IsInfinity($Value)
}

function Test-Time($Value) {
    if ($Value -is [datetime]) { return $true }
    $parsed = [datetimeoffset]::MinValue
    $Value -is [string] -and $Value -cmatch '\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z\z' -and
        [datetimeoffset]::TryParse($Value, [ref]$parsed)
}

function Assert-Fields($Object, [string[]]$Names) {
    if ($Object -isnot [pscustomobject] -or
        @($Object.PSObject.Properties.Name).Count -ne $Names.Count) { throw 'fields' }
    foreach ($key in $Object.PSObject.Properties.Name) {
        if ($key -cnotin $Names) { throw 'field' }
    }
}

function Get-ModeGroups([string]$Mode, [int]$Version=4) {
    $modes = @{
        Survey = 'Volume','Storage','Reliability','Startup','Maintenance','Device','Power','Graphics','Desktop','Load'
        Storage = 'Volume','Storage','Maintenance'
        Startup = 'Volume','Storage','Startup','Reliability'
        Reliability = 'Volume','Storage','Reliability','Device'
        Gaming = 'Device','Power','Graphics','Reliability','Load'
        Desktop = 'Desktop','Graphics','Load'
        Load = 'Load'
        Memory = 'Memory'
    }
    if ($Version -ge 2) {
        $modes.Hardware = 'Device','Power','Graphics','Hardware','Reliability'
        if ($Mode -in 'Survey','Gaming') { $modes[$Mode] += 'Hardware' }
    }
    $modes[$Mode]
}

function Get-MetricContract([int]$Version=4) {
    $metrics = @{}
    function Add-Metrics($Group, $Source, $Unit, [string[]]$Ids) {
        foreach ($id in $Ids) { $metrics[$id] = @{ group=$Group; source=$Source; unit=$Unit } }
    }
    Add-Metrics Volume DriveInfo drive system_drive
    Add-Metrics Volume DriveInfo GiB size_gib,free_gib
    Add-Metrics Volume DriveInfo percent free_percent
    Add-Metrics Volume DriveInfo state volume
    Add-Metrics Storage MSFT_Disk state disk_health
    Add-Metrics Storage MSFT_PhysicalDisk state disk_media
    Add-Metrics Storage Storage state disk_mapping
    Add-Metrics Maintenance Storage state maintenance
    Add-Metrics Maintenance Defrag258 days optimization_age_days
    Add-Metrics Startup 'Startup CIM' count startup.registered_commands
    Add-Metrics Startup 'Service CIM' count startup.services_running,startup.services_auto_stopped
    Add-Metrics Startup 'Service CIM' bool startup.spooler_running
    Add-Metrics Startup 'System CIM' bool startup.hypervisor_present
    Add-Metrics Startup 'Boot event log' count startup.boot_samples
    Add-Metrics Startup 'Boot event log' ms startup.latest_boot_ms,startup.median_boot_ms
    Add-Metrics Reliability 'OS CIM' seconds reliability.uptime_seconds
    foreach ($event in 'app_crashes','app_hangs','display_resets','whea_errors','unexpected_restarts',
        'firmware_throttle_events','disk_bad_blocks','disk_io_warnings','ntfs_errors') {
        Add-Metrics Reliability 'Windows event log' count "reliability.$event"
        Add-Metrics Reliability 'Windows event log' seconds "reliability.$($event)_last_age_seconds"
    }
    Add-Metrics Device 'Device CIM' count device.problem_count
    Add-Metrics Device 'Device CIM' code device.problem_code
    Add-Metrics Device 'Processor CIM' count device.cpu_packages,device.cpu_cores,device.cpu_logical_processors
    Add-Metrics Device 'Memory CIM' count device.ram_modules
    Add-Metrics Device 'Memory CIM' bytes device.ram_capacity_bytes
    Add-Metrics Device 'Memory CIM' mt_s device.ram_configured_min,device.ram_configured_max
    Add-Metrics Graphics 'Registry setting' bool graphics.game_mode_preference,graphics.controller_shortcut,graphics.capture_preference,graphics.hags_preference
    Add-Metrics Desktop 'Registry setting' bool desktop.animations,desktop.transparency
    Add-Metrics Desktop 'Registry setting' ms desktop.menu_delay_ms,desktop.hover_delay_ms
    Add-Metrics Graphics 'Display CIM' count graphics.adapters
    Add-Metrics Graphics 'Display CIM' hz graphics.current_refresh_hz
    Add-Metrics Graphics 'GPU memory CIM' bytes graphics.dedicated_usage_bytes,graphics.shared_usage_bytes
    foreach ($engine in '3d','copy','video_encode','video_decode') {
        Add-Metrics Graphics 'GPU engine CIM' count "graphics.engines_$engine"
        Add-Metrics Graphics 'GPU engine CIM' percent "graphics.peak_$($engine)_percent"
    }
    Add-Metrics Power 'Windows power status' enum power.source
    Add-Metrics Power 'Power plan' enum power.plan
    Add-Metrics Power 'Power mode' state power.mode
    Add-Metrics Power 'ACPI thermal CIM' celsius power.acpi_zone_max_c
    Add-Metrics Memory Stopwatch unix_ms sample_start
    Add-Metrics Memory Sampling s sample_seconds
    Add-Metrics Memory Sampling MiB available_mib,commit_mib,limit_mib
    Add-Metrics Memory Sampling 'reads/s' page_reads_sec
    Add-Metrics Memory Sampling percent commit_percent
    Add-Metrics Load Sampling percent cpu_percent,busy_core_percent,max_process_percent,sampler_cpu_percent
    Add-Metrics Load Sampling bytes max_private_bytes
    Add-Metrics Load Sampling ms disk_latency_ms
    Add-Metrics Load Sampling count disk_queue
    Add-Metrics Memory Sampling state gap.memory
    Add-Metrics Load Sampling state gap.cpu,gap.processes,gap.disk
    if ($Version -ge 2) {
        Add-Metrics Reliability 'Windows event log' apps reliability.crash_groups
        Add-Metrics Reliability 'Windows event log' count reliability.crashes_unattributed
        Add-Metrics Load Sampling processes process.leaders
        Add-Metrics Load Sampling percent gpu_3d_percent
        Add-Metrics Load Sampling state gap.gpu
        Add-Metrics Hardware 'Battery CIM' percent hardware.battery_charge_percent
        Add-Metrics Hardware 'Battery WMI' ratio_percent hardware.full_to_design_percent
        Add-Metrics Hardware 'Battery WMI' count hardware.battery_cycles
        Add-Metrics Hardware 'CPU performance CIM' percent hardware.cpu_limit_percent
        Add-Metrics Hardware 'CPU performance CIM' mhz hardware.cpu_frequency_mhz
        Add-Metrics Hardware 'Temperature sensor' celsius hardware.cpu_package_c,hardware.gpu_core_c
    }
    if ($Version -ge 3) {
        Add-Metrics Load Sampling applications application.leaders
        Add-Metrics Load Sampling count application.unclassified
    }
    if ($Version -ge 4) {
        Add-Metrics Reliability 'Windows event log' apps reliability.hang_groups
        Add-Metrics Reliability 'Windows event log' count reliability.hangs_unattributed
        Add-Metrics Startup 'Boot event log' ms startup.latest_main_path_ms,startup.latest_post_boot_ms
    }
    $metrics
}

function Assert-AppTable($Row, [switch]$IncludeAppNames) {
    $events = $Row.unit -eq 'apps'
    $field = if ($Row.id -eq 'reliability.hang_groups') { 'hangs' } else { 'crashes' }
    $items = $Row.value
    $applications = $Row.unit -eq 'applications'
    $limit = if ($applications) { 10 } elseif ($events) { 5 } else { 6 }
    if ($items -isnot [array] -or $items.Count -gt $limit -or (!$events -and !$items.Count)) { throw 'table size' }
    $labels = @{}
    $last = 128
    foreach ($item in $items) {
        if ($events) {
            Assert-Fields $item name,$field,lastAgeSeconds
            $age = $item.lastAgeSeconds
            if (!(Test-Number $item.$field) -or $item.$field % 1 -or $item.$field -lt 1 -or $item.$field -gt $last -or
                ($null -ne $age -and (!(Test-Number $age) -or $age % 1 -or $age -lt 0))) { throw 'event group' }
            $last = $item.$field
        } else {
            if ($applications) {
                Assert-Fields $item name,samples,avgCpuPercent,peakCpuPercent,peakPrivateMiB,peakProcesses
                if (!(Test-Number $item.peakProcesses) -or $item.peakProcesses % 1 -or $item.peakProcesses -lt 1) { throw 'process count' }
            } else {
                Assert-Fields $item name,samples,avgCpuPercent,peakCpuPercent,peakPrivateMiB
            }
            foreach ($n in $item.samples,$item.avgCpuPercent,$item.peakCpuPercent,$item.peakPrivateMiB) {
                if (!(Test-Number $n) -or $n -lt 0) { throw 'process value' }
            }
            if ($item.samples % 1 -or $item.samples -lt 1 -or $item.avgCpuPercent -gt $item.peakCpuPercent -or
                $item.peakCpuPercent -gt 100) { throw 'process range' }
        }
        if ($null -ne $item.name) {
            if (!(Test-AppLabel $item.name) -or ($events -and $item.name -notmatch '\.exe\z')) { throw 'label' }
            if ($applications -or $events) {
                if ($labels.ContainsKey($item.name)) { throw 'duplicate application' }
                $labels[$item.name] = $true
            }
            # A named import cannot opt the caller into disclosure.
            if (!$IncludeAppNames) { $item.name = $null }
        }
    }
}

function Assert-Observations([object[]]$Rows, [string[]]$Groups, [switch]$Complete, [int]$Version=4, [switch]$IncludeAppNames) {
    $metrics = Get-MetricContract $Version
    $workerIds = 'volume','storage','maintenance','startup','reliability','device','graphics','power','desktop','load','memory'
    if ($Version -ge 2) { $workerIds += 'hardware' }
    # The Load worker includes the same timeline and memory counters as Memory.
    $allowed = $Groups
    if ($Groups -contains 'Load') { $allowed += 'Memory' }
    $states = @{
        disk_health = 'healthy','unhealthy','warning'
        disk_media = 'ssd','hdd','scm'
        maintenance = 'needed','recent'
        'power.source' = 'ac','battery'
        'power.plan' = 'balanced','high_performance','power_saver','ultimate_performance','other'
    }
    $series = 'sample_seconds','cpu_percent','busy_core_percent','max_process_percent','sampler_cpu_percent','gpu_3d_percent','application.unclassified',
        'max_private_bytes','commit_percent','available_mib','commit_mib','limit_mib','page_reads_sec','disk_latency_ms','disk_queue'
    $seen = @{}
    $length = 0
    if (!$Rows.Count -or $Rows.Count -gt 150) { throw 'size' }
    foreach ($row in $Rows) {
        Assert-Fields $row id,source,status,atUtc,value,unit
        $id = $row.id
        if ($id -isnot [string] -or $seen.ContainsKey($id) -or
            $row.source -isnot [string] -or !(Test-Time $row.atUtc) -or
            $row.status -isnot [string] -or $row.unit -isnot [string]) { throw 'observation' }
        $seen[$id] = $row
        $group = if ($row.source -ceq 'Worker') { $id } else { $metrics[$id].group }
        if ($Groups -and $group -notin $allowed) { throw 'scope' }
        if ($row.source -ceq 'Worker') {
            if ($id -cnotin $workerIds -or $row.status -ceq 'observed' -or $row.unit -cne 'state') { throw 'worker' }
        } elseif ($id -cnotin $metrics.Keys -or $row.source -cne $metrics[$id].source) { throw 'source' }
        if ($row.status -cne 'observed') {
            if ($row.status -cnotin 'denied','unsupported','failed','timed_out','skipped' -or $null -ne $row.value -or
                $row.unit -cnotin 'state',$metrics[$id].unit) { throw 'gap' }
            continue
        }
        if ($null -eq $row.value -or $row.unit -cne $metrics[$id].unit -or
            ($row.unit -eq 'state' -and !$states.ContainsKey($id))) { throw 'measurement' }
        if ($row.unit -in 'apps','processes','applications') {
            Assert-AppTable $row -IncludeAppNames:$IncludeAppNames
            continue
        }
        if ($id -cin $series) {
            if ($row.value -isnot [array] -or $row.value.Count -lt 1 -or $row.value.Count -gt 60 -or
                ($length -and $row.value.Count -ne $length)) { throw 'samples' }
            if (($row.value -ne $null).Count -eq 0) { throw 'empty series' }
            $length = $row.value.Count
        } elseif ($row.value -is [array]) { throw 'scalar' }
        if ($states.ContainsKey($id)) {
            if ($row.value -isnot [string] -or $row.value -cnotin $states[$id]) { throw 'state' }
        } elseif ($row.unit -eq 'drive') {
            if ($row.value -isnot [string] -or $row.value -cnotmatch '\A[A-Za-z]:\z') { throw 'drive' }
        } elseif ($row.unit -eq 'bool') {
            if ($row.value -isnot [bool]) { throw 'bool' }
        } else {
            foreach ($number in $row.value) {
                if ($null -eq $number -and $id -cin $series -and $id -ne 'sample_seconds') { continue }
                if (!(Test-Number $number) -or ($number -lt 0 -and $row.unit -ne 'celsius') -or
                    ($row.unit -in 'count','bytes','code','unix_ms','mt_s','hz','mhz' -and $number % 1 -ne 0) -or
                    ($row.unit -eq 'ratio_percent' -and ($number -gt 150 -or $number -le 0)) -or
                    ($row.source -eq 'Temperature sensor' -and ($number -le 0 -or $number -gt 130)) -or
                    ($row.unit -eq 'percent' -and $number -gt 100)) { throw 'number' }
            }
        }
    }
    foreach ($field in 'crashes','hangs') {
        $table = if ($field -eq 'crashes') { 'reliability.crash_groups' } else { 'reliability.hang_groups' }
        $total = $seen["reliability.app_$field"].value
        $listed = $seen[$table].value
        $accounted = $seen["reliability.${field}_unattributed"].value
        if ($total -gt 128) { throw 'event cap' }
        if ($null -eq $listed -and $null -eq $accounted) { continue }
        if ($null -eq $total -or $null -eq $accounted -or $null -eq $listed) { throw 'event coverage' }
        foreach ($item in $listed) { $accounted += $item.$field }
        if ($accounted -gt $total -or ($listed.Count -lt 5 -and $accounted -ne $total)) { throw 'event counts' }
    }
    foreach ($id in 'startup.latest_main_path_ms','startup.latest_post_boot_ms') {
        $phase = $seen[$id].value
        if ($null -ne $phase -and ($phase % 1 -or $phase -gt $seen.'startup.latest_boot_ms'.value)) {
            throw 'boot phase'
        }
    }
    foreach ($table in 'process.leaders','application.leaders') {
        foreach ($leader in $seen[$table].value) {
            if ($leader.samples -gt $length) { throw 'process coverage' }
        }
    }
    if ($Complete) {
        foreach ($key in $metrics.Keys) {
            if ($metrics[$key].group -notin $allowed -or $key -in 'volume','disk_mapping','maintenance' -or
                $key -like 'gap.*' -or $key -like '*_last_age_seconds') { continue }
            if (!$seen.ContainsKey($key)) { throw 'missing metric' }
        }
    }
    if ($length) {
        if ($seen.sample_seconds.status -ne 'observed' -or $seen.sample_start.status -ne 'observed') { throw 'timeline' }
        $last = 0
        foreach ($seconds in $seen.sample_seconds.value) {
            if ($seconds -le $last) { throw 'time order' }
            $last = $seconds
        }
    }
}

function Get-Coverage($Rows, [int]$RequestedSeconds = 0) {
    $measured = $false
    $missing = $false
    foreach ($row in $Rows) {
        if ($row.status -ne 'observed') { $missing = $true; continue }
        if ($row.id -eq 'sample_start') { continue }
        if ($row.id -eq 'sample_seconds') {
            if ($row.value.Count -lt $RequestedSeconds) { $missing = $true }
            continue
        }
        if ($row.value -is [array] -and $row.value -contains $null) { $missing = $true }
        $measured = $true
    }
    if (!$measured) { return 'blocked' }
    if ($missing) { return 'partial' }
    return 'complete'
}

function Assert-Report($Report, [switch]$IncludeAppNames) {
    Assert-Fields $Report schemaVersion,run,observations,findings,changes
    if (!(Test-Number $Report.schemaVersion) -or $Report.schemaVersion -notin 1,2,3,4 -or
        $Report.observations -isnot [array] -or $Report.changes -isnot [array] -or
        $Report.changes.Count -or $Report.findings -isnot [array]) { throw 'schema' }
    $run = $Report.run
    Assert-Fields $run startedUtc,target,osBuild,powerShell,elevated,mode,window,requestedSeconds,durationSeconds,status
    if (!(Test-Time $run.startedUtc) -or $run.target -isnot [string] -or $run.target -cne 'local_windows' -or
        !(Test-Number $run.osBuild) -or $run.osBuild -lt 10240 -or $run.elevated -isnot [bool] -or
        $run.powerShell -isnot [string] -or $run.powerShell -notmatch '\A\d+(\.\d+){1,3}\z' -or
        $run.mode -isnot [string] -or $run.mode -notin 'Survey','Storage','Memory','Startup','Load','Reliability','Gaming','Desktop','Hardware' -or
        ($Report.schemaVersion -eq 1 -and $run.mode -eq 'Hardware') -or
        $run.window -isnot [string] -or $run.window -notin 'Baseline','Workload' -or
        !(Test-Number $run.requestedSeconds) -or $run.requestedSeconds -lt 0 -or $run.requestedSeconds -gt 60 -or
        !(Test-Number $run.durationSeconds) -or $run.durationSeconds -lt 0) { throw 'run' }
    $groups = @(Get-ModeGroups $run.mode $Report.schemaVersion)
    $timed = $groups -contains 'Load' -or $groups -contains 'Memory'
    if (($timed -and $run.requestedSeconds -lt 3) -or (!$timed -and $run.requestedSeconds -ne 0) -or
        $run.requestedSeconds % 1 -ne 0) { throw 'duration' }
    Assert-Observations $Report.observations -Groups $groups -Complete:($run.status -ceq 'complete') -Version $Report.schemaVersion -IncludeAppNames:$IncludeAppNames
    # Allow for small wall clock adjustments while the duration uses a monotonic timer.
    $start = [datetimeoffset]$run.startedUtc
    $end = $start.AddSeconds($run.durationSeconds + 2)
    foreach ($row in $Report.observations) {
        $at = [datetimeoffset]$row.atUtc
        if ($at -lt $start.AddSeconds(-2) -or $at -gt $end) { throw 'timestamp' }
    }
    $timeline = $Report.observations | Where-Object id -eq sample_seconds
    if ($timeline.status -eq 'observed') {
        $origin = $Report.observations | Where-Object id -eq sample_start
        $first = [datetimeoffset]::FromUnixTimeMilliseconds($origin.value)
        if ($timeline.value.Count -gt $run.requestedSeconds -or $first -lt $start.AddSeconds(-2) -or
            $first.AddSeconds($timeline.value[-1]) -gt $end) { throw 'duration' }
    }
    if ($run.status -isnot [string] -or $run.status -cne (Get-Coverage $Report.observations $run.requestedSeconds)) { throw 'coverage' }
    # Ignore all supplied prose and derive the findings from local rules.
    $expected = @(Get-Findings -Observations $Report.observations)
    if ($expected.Count -ne $Report.findings.Count) { throw 'findings' }
    for ($i = 0; $i -lt $expected.Count; $i++) {
        $finding = $Report.findings[$i]
        if ($finding.id -isnot [string] -or $finding.id -cne $expected[$i].id -or
            $finding.evidence -isnot [array] -or $finding.evidence.Count -ne $expected[$i].evidence.Count) { throw 'finding' }
        for ($j = 0; $j -lt $finding.evidence.Count; $j++) {
            if ($finding.evidence[$j] -isnot [string] -or
                $finding.evidence[$j] -cne $expected[$i].evidence[$j]) { throw 'link' }
        }
    }
    $Report.findings = $expected
}
