# Only measured data may support a finding. Rules are ordered by impact and then confidence.
function New-Finding {
    param(
        [string]$Id, [string]$Impact, [string]$Confidence, [string[]]$Evidence,
        [string]$Summary, [string]$Limit, [string]$Next, [string]$Measure
    )
    [pscustomobject][ordered]@{
        id = $Id
        impact = $Impact
        confidence = $Confidence
        evidence = $Evidence
        summary = $Summary
        limitation = $Limit
        nextTest = $Next
        measure = $Measure
    }
}

function Test-RepeatedSignal($Values, [string[]]$Fields, [scriptblock]$Match, $Times, $Rule) {
    $length = $Values[$Fields[0]].Count
    if ($length -lt 3) { return $false }
    foreach ($field in $Fields) {
        if ($Values[$field].Count -ne $length) { return $false }
    }
    $hits = 0
    for ($i = 0; $i -lt $length; $i++) {
        $complete = $true
        foreach ($field in $Fields) {
            if ($null -eq $Values[$field][$i]) { $complete = $false }
        }
        if ($complete -and (& $Match $i)) {
            $hits++
            if ($null -ne $Times -and $Values.sample_seconds.Count -eq $length) {
                if (!$Times.ContainsKey($Rule)) { $Times[$Rule] = @() }
                $Times[$Rule] += $Values.sample_seconds[$i]
            }
        }
    }
    return ($hits -ge 3 -and 2 * $hits -ge $length)
}

function Get-Findings {
    param([object[]]$Observations, [hashtable]$SignalTimes)
    $values = @{}
    foreach ($row in $Observations) {
        if ($row.status -eq 'observed') { $values[$row.id] = $row.value }
    }

    $mediaWarnings = @('reliability.disk_bad_blocks','reliability.ntfs_errors' | Where-Object { $values[$_] -gt 0 })
    if ($values.disk_health -in 'warning','unhealthy') {
        New-Finding drive_warning urgent high disk_health `
            'Windows reports a system disk health warning.' `
            'The precise failure mode is unknown.' `
            'Protect important data before further load. Review the device health with the manufacturer.' `
            'Health status and independent hardware diagnostics'
    }
    if ($mediaWarnings.Count) {
        New-Finding disk_events urgent high $mediaWarnings `
            'Windows logged a bad block or a file system warning.' `
            'The log may refer to another volume. It cannot establish that the OS disk is failing.' `
            'Protect important files before further testing. Identify the affected volume in the System log.' `
            'Device health and recurrence of relevant storage events'
    }
    if ($null -ne $values.free_gib -and $null -ne $values.free_percent -and
        ($values.free_gib -lt 2 -or ($values.free_gib -lt 15 -and $values.free_percent -lt 5))) {
        New-Finding low_space high high @('free_gib','free_percent') `
            'System volume has little space available.' `
            'Free space alone cannot explain every slowdown.' `
            'Check storage categories and the space required by the affected task. Review personal files before any cleanup.' `
            'Free GiB and success of the affected operation'
    }
    if ($values.'reliability.whea_errors' -ge 2) {
        New-Finding hardware_events high medium 'reliability.whea_errors' `
            'Windows recorded multiple hardware events in seven days.' `
            'The count can include corrected errors. It does not identify a failed component.' `
            'Check event severity and timing against failures before tuning.' 'Recurrence near incidents'
    }
    if ($values.'reliability.unexpected_restarts' -ge 2) {
        New-Finding unexpected_restarts high medium 'reliability.unexpected_restarts' `
            'Repeated unclean shutdowns appeared in the last week.' `
            'Event 41 alone cannot distinguish a power loss, crash or forced restart.' `
            'Compare shutdown times with user observations and existing crash records.' 'Unexpected shutdown frequency'
    }
    if ($values.'reliability.disk_io_warnings' -ge 2) {
        New-Finding io_events high medium 'reliability.disk_io_warnings' `
            'Windows logged multiple disk I/O events.' 'A removed external disk can also generate events.' `
            'Review the affected device and timing before drawing conclusions about the system drive.' 'I/O event recurrence'
    }
    $memoryFields = 'available_mib','commit_percent','page_reads_sec'
    if (Test-RepeatedSignal $values $memoryFields -Times $SignalTimes -Rule memory_pressure -Match {
        param($n)
        $values.available_mib[$n] -lt 512 -and $values.commit_percent[$n] -ge 90 -and $values.page_reads_sec[$n] -ge 10
    }) {
        New-Finding memory_pressure high medium $memoryFields `
            'Low available memory, high commit and page reads coincided.' `
            'File-backed reads can contribute. This does not identify the responsible app.' `
            'Compare the same task with one fewer unneeded workload after saving work.' `
            'Pause duration and simultaneous memory pressure'
    }
    $diskFields = 'disk_latency_ms','disk_queue'
    if (Test-RepeatedSignal $values $diskFields -Times $SignalTimes -Rule disk_stalls -Match {
        param($n)
        $values.disk_latency_ms[$n] -ge 50 -and $values.disk_queue[$n] -ge 2
    }) {
        New-Finding disk_stalls high medium $diskFields `
            'Slow system-volume transfers coincided with queued I/O.' `
            'A busy volume can be healthy.' `
            'Compare the same task after background transfers finish.' `
            'Task duration and system-volume latency'
    }
    $observerLoad = Test-RepeatedSignal $values sampler_cpu_percent -Times $SignalTimes -Rule observer_load -Match { param($n) $values.sampler_cpu_percent[$n] -ge 5 }
    if ($observerLoad) {
        New-Finding observer_load medium high sampler_cpu_percent `
            'Sampling itself used substantial CPU.' `
            'This may distort other measurements.' `
            'Repeat with a lighter scope and compare against Task Manager.' `
            'Collector CPU share'
    }
    if ($values.'reliability.display_resets' -ge 2) {
        New-Finding display_resets medium medium 'reliability.display_resets' `
            'The display driver reset several times in seven days.' 'This cannot identify a faulty GPU.' `
            'Match the resets to visible black screens or freezes and review recent driver changes.' 'Resets during normal use'
    }
    $appEvents = @('reliability.app_crashes','reliability.app_hangs' | Where-Object { $values[$_] -ge 3 })
    $repeatedCrash = $values.'reliability.crash_groups'.Count -and $values.'reliability.crash_groups'[0].crashes -ge 3
    if ($repeatedCrash) {
        New-Finding recurring_crash medium medium @('reliability.app_crashes','reliability.crash_groups') `
            'One executable name appears in at least three crash events in seven days.' `
            'Programs can share a filename. The crash record alone cannot identify the root cause.' `
            'Compare the most recent crash time with the symptom and check the app version.' 'Repeat crashes during the same task'
    }
    if ($values.'reliability.hang_groups'.Count -and $values.'reliability.hang_groups'[0].hangs -ge 3) {
        New-Finding recurring_hang medium medium @('reliability.app_hangs','reliability.hang_groups') `
            'One executable name appears in at least three hang events in seven days.' `
            'A hang means the app stopped responding. A shared filename cannot identify the cause.' `
            'Match the latest hang to the task and check whether the app recovered.' 'Repeat hangs during the same task'
    } elseif (!$repeatedCrash -and $appEvents.Count) {
        New-Finding app_instability medium medium $appEvents `
            'Repeated application failures appeared in the last week.' 'Counts can span unrelated apps.' `
            'Check Reliability Monitor for a recurring app and match the incident time.' 'Failures per affected app'
    }
    if ($values.'startup.boot_samples' -ge 3 -and $values.'startup.median_boot_ms' -ge 90000) {
        New-Finding slow_boot medium medium @('startup.boot_samples','startup.median_boot_ms') `
            'Median Windows boot duration reached 90 seconds or more.' 'This includes post-boot work.' `
            'Separate pre-sign-in delay from startup costs in Task Manager. Keep required services enabled.' 'Median boot and sign-in delay'
    }
    if ($values.'reliability.firmware_throttle_events' -ge 2) {
        New-Finding firmware_limit medium medium 'reliability.firmware_throttle_events' `
            'Firmware repeatedly limited processor speed.' 'This can reflect power or thermal limits.' `
            'Check the power source and temperature evidence at the time of the slowdown.' 'Clock behavior during the workload'
    }
    if (!$observerLoad -and (Test-RepeatedSignal $values cpu_percent -Times $SignalTimes -Rule cpu_busy -Match { param($n) $values.cpu_percent[$n] -ge 90 })) {
        New-Finding cpu_busy medium medium cpu_percent `
            'Total CPU use repeatedly exceeded or reached 90%.' `
            'Useful work can legitimately occupy all processors.' `
            'Compare CPU use and task time during a normal and a slow run.' `
            'CPU use and elapsed time'
    } elseif (!$observerLoad -and (Test-RepeatedSignal $values busy_core_percent -Times $SignalTimes -Rule busy_core -Match { param($n) $values.busy_core_percent[$n] -ge 95 })) {
        New-Finding busy_core medium low busy_core_percent `
            'At least one logical processor was frequently busy.' `
            'The busiest processor may change between samples.' `
            'Check whether the same task stalls when total CPU use is low.' `
            'Per-processor utilization during the pause'
    }
    if (Test-RepeatedSignal $values gpu_3d_percent -Times $SignalTimes -Rule gpu_3d_busy -Match { param($n) $values.gpu_3d_percent[$n] -ge 95 }) {
        New-Finding gpu_3d_busy medium low gpu_3d_percent `
            'A 3D engine reached at least 95% utilization repeatedly.' `
            'High use can be expected. This sample cannot identify the game or measure frame times.' `
            'Compare frame times and 3D use in the same scene when smooth and when slow.' 'Frame time spikes during high 3D use'
    }
    if ($values.'device.problem_count' -gt 0 -and $values.'device.problem_code' -ne 22) {
        New-Finding device_review medium low 'device.problem_count' `
            'At least one present device reported a problem code.' 'A device may have been disabled intentionally.' `
            'Check the device status in Device Manager and whether it relates to the symptom.' 'Relevant device problem codes'
    }
    if ($values.maintenance -eq 'needed') {
        New-Finding maintenance_review low medium maintenance `
            'Windows indicates maintenance is needed.' `
            'This does not identify the cause of a stall.' `
            'Review the Optimize Drives schedule and last result for this volume.' `
            'Reported maintenance status'
    }
}
