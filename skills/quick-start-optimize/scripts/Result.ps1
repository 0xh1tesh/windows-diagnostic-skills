# Render a validated report. Keep the selected question ahead of unrelated findings.
function Format-QuickMetric($Row) {
    $captions = @{
        cpu_percent='CPU'; busy_core_percent='Busiest logical processor'; sampler_cpu_percent='Sampler CPU'
        available_mib='Available memory'; commit_percent='Commit'; page_reads_sec='Page reads'
        disk_latency_ms='System drive latency'; gpu_3d_percent='Busiest 3D engine'
        free_gib='Free space'; free_percent='Free'; size_gib='Windows volume size'
        disk_health='Mapped drive health'; disk_media='Media'; optimization_age_days='Last visible optimization'
        'reliability.app_crashes'='Crashes in 7 days'; 'reliability.app_hangs'='Hangs in 7 days'
        'reliability.whea_errors'='Hardware events in 7 days'; 'reliability.display_resets'='Display resets in 7 days'
        'reliability.display_resets_last_age_seconds'='Time since last reset'
        'reliability.firmware_throttle_events'='Firmware limits in 7 days'
        'reliability.unexpected_restarts'='Unexpected restarts in 7 days'; 'reliability.disk_io_warnings'='Disk warnings in 7 days'
        'power.source'='Power source'; 'device.problem_count'='Device problems'
        'hardware.cpu_package_c'='CPU package'; 'hardware.gpu_core_c'='GPU core'
        'hardware.cpu_limit_percent'='Current CPU performance ceiling'
        'hardware.battery_charge_percent'='Battery charge'; 'hardware.full_to_design_percent'='Full capacity vs design'
        'hardware.battery_cycles'='Battery cycles'; 'desktop.menu_delay_ms'='Saved submenu delay'
        'desktop.animations'='Saved minimize animation'; 'graphics.current_refresh_hz'='Display refresh'
        'startup.latest_main_path_ms'='Main path'; 'startup.latest_post_boot_ms'='Post-boot'
        'startup.boot_samples'='Visible boots'; 'startup.latest_boot_ms'='Latest boot'
        'startup.median_boot_ms'='Median boot'; 'startup.registered_commands'='Startup registrations'
    }
    $units = @{percent='%'; ratio_percent='%'; MiB=' MiB'; GiB=' GiB'; ms=' ms'; 'reads/s'=' reads/s'
        seconds=' s'; days=' days'; celsius=' C'; hz=' Hz'}
    $value = $Row.value
    $unit = $units[$Row.unit]
    if ($value -is [array]) {
        $stats = $value | Where-Object { $null -ne $_ } | Measure-Object -Average -Maximum -Minimum
        $value = if ($Row.id -eq 'available_mib') { "minimum $($stats.Minimum)$unit" }
                 else { "average $([math]::Round($stats.Average,1))$unit, peak $($stats.Maximum)$unit" }
        if ($stats.Count -lt $Row.value.Count) { $value += " ($($stats.Count)/$($Row.value.Count) valid)" }
    } elseif ($Row.id -like 'startup.*_ms') { $value = "$([math]::Round($value / 1000, 2)) s" }
    elseif ($Row.unit -eq 'bool') { $value = if ($value) { 'on' } else { 'off' } }
    else { $value = "$value$unit" }
    "  $($captions[$Row.id]): $value [$($Row.id)]"
}

function Format-QuickGroups($Plan, $Rows) {
    $focus = $Plan.choice.id
    $leaders = $Rows['application.leaders'].value
    if ($leaders) {
        # Use the table index as a run-local alias in both rankings, never as a persistent identifier.
        $items = for ($i = 0; $i -lt $leaders.Count; $i++) {
            $item = $leaders[$i]
            $name = if ($Plan.names -and $item.name) { "[$($item.name)]" } else { "Group $($i + 1)" }
            [pscustomobject]@{label=$name; cpu=$item.avgCpuPercent; ram=$item.peakPrivateMiB
                workers=$item.peakProcesses; samples=$item.samples}
        }
        $rankings = if ($focus -eq 'Ram') { 'RAM' } elseif ($focus -eq 'Cpu') { 'CPU' } else { 'CPU','RAM' }
        foreach ($metric in $rankings) {
            "  $metric ranking [application.leaders]"
            $top = if ($metric -eq 'CPU') {
                $items | Where-Object cpu -gt 0 | Sort-Object cpu,samples,ram -Descending | Select-Object -First 5
            } else {
                $items | Sort-Object ram,cpu -Descending | Select-Object -First 5
            }
            if (!$top) { '  No nonzero average in the measured groups.' }
            foreach ($item in $top) {
                $value = if ($metric -eq 'CPU') { "$($item.cpu)% mean CPU" } else { "$($item.ram) MiB peak private RAM" }
                $count = if ($item.workers -eq 1) { 'one process' } else { "up to $($item.workers) processes" }
                "  $($item.label) - $value, $count, $($item.samples) matched samples"
            }
        }
        '  Grouped by executable name. Shared hosts can mix workloads. Group numbers apply to this run only.'
        $missed = ($Rows['application.unclassified'].value | Measure-Object -Maximum).Maximum
        if ($missed -gt 0) { "  Up to $missed processes per interval could not be grouped." }
    }
    foreach ($field in 'crashes','hangs') {
        if ($focus -notin 'Overview','Failures',$field) { continue }
        $table = if ($field -eq 'crashes') { 'reliability.crash_groups' } else { 'reliability.hang_groups' }
        $total = $Rows["reliability.app_$field"].value
        if ($total -le 0) { continue }
        if ($Rows[$table].status -ne 'observed') { "  No attribution available for $field."; continue }
        $missing = $Rows["reliability.${field}_unattributed"].value
        $other = $total - $missing
        $rank = 0
        foreach ($item in $Rows[$table].value) {
            $rank++
            $other -= $item.$field
            $name = if ($Plan.names -and $item.name) { "[$($item.name)]" } else { "$field group $rank" }
            $age = if ($null -eq $item.lastAgeSeconds) { 'latest time unknown' }
                   elseif ($item.lastAgeSeconds -ge 86400) { "latest about $([math]::Round($item.lastAgeSeconds / 86400,1)) days ago" }
                   elseif ($item.lastAgeSeconds -ge 3600) { "latest about $([math]::Round($item.lastAgeSeconds / 3600,1)) hours ago" }
                   else { "latest about $([math]::Round($item.lastAgeSeconds / 60)) min ago" }
            "  $name - $($item.$field) of $total $field, $age [$table]"
        }
        "  Unattributed $field = $missing. Outside the top five = $other."
        if ($total -eq 128) { '  Event cap reached. The total is a lower bound.' }
    }
}

function Format-QuickTimeline($Report, $Choice) {
    $times = @{}
    $null = Get-Findings $Report.observations -SignalTimes $times
    foreach ($key in 'memory_pressure','disk_stalls','observer_load','cpu_busy','busy_core','gpu_3d_busy') {
        if (!$times[$key] -or ($key -notin $Choice.rules -and '*' -notin $Choice.rules -and $key -ne 'observer_load')) { continue }
        if ($key -in 'cpu_busy','busy_core' -and 'observer_load' -in $Report.findings.id) { continue }
        $points = @($times[$key] | Select-Object -First 6)
        $label = if ($key -in $Report.findings.id) { $key } else { "brief or secondary signal ($($key.Replace('_',' ')))" }
        $more = if ($times[$key].Count -gt 6) { " (first 6 of $($times[$key].Count))" } else { '' }
        "  $label at sample offsets in seconds: $($points -join ', ')$more. Check against the reported symptom."
    }
}

function Format-QuickResult($Plan, $Report, [ValidateSet('Unknown','Seen','Missed')]$Experience='Unknown') {
    $choice = $Plan.choice
    $rows = @{}
    foreach ($row in $Report.observations) { $rows[$row.id] = $row }
    $urgent = @($Report.findings | Where-Object impact -eq urgent)
    $selected = @($Report.findings | Where-Object { $_.id -in $choice.rules -or '*' -in $choice.rules })
    $gaps = @()
    $facts = @()
    foreach ($key in $choice.metrics) {
        $row = $rows[$key]
        if ($row.status -eq 'observed') {
            if ($row.unit -notin 'applications','apps') { $facts += Format-QuickMetric $row }
        } elseif ($key -notlike '*_last_age_seconds') {
            $reason = if ($row) { $row.status } else { 'unavailable' }
            $gaps += "$key $reason"
        }
    }
    $missingKey = $gaps.Count -gt 0
    foreach ($row in $Report.observations) {
        if ($row.source -eq 'Worker' -or $row.id -like 'gap.*') { $gaps += "$($row.id) $($row.status)" }
    }
    $timing = if ($Plan.seconds) {
        "$($Report.run.window), $(@($rows.sample_seconds.value | Where-Object { $null -ne $_ }).Count)/$($Report.run.requestedSeconds) samples"
    } else { 'snapshot and history' }
    "$($choice.label) | $($Report.run.mode) | $timing | coverage $($Report.run.status)"
    if ($urgent.Count) {
        foreach ($finding in $urgent) {
            "URGENT: $($finding.summary) $($finding.limitation)"
            foreach ($key in $finding.evidence) { "  $key = $($rows[$key].value)" }
        }
        'Protect important files first. Stop workload tests and confirm the affected drive. No changes made.'
        return
    }
    if ($Report.run.status -eq 'blocked') {
        "Inconclusive. No usable measurements. $($gaps -join ', ')."
        'No changes made. No automatic retry or elevation.'
        return
    }

    $primary = $selected | Select-Object -First 1
    $commit = $rows.commit_percent.value
    $highCommit = $commit.Count -ge 3 -and @($commit -ge 90).Count -ge [math]::Max(3,[math]::Ceiling($commit.Count / 2))
    if ($Experience -eq 'Missed') { 'The symptom did not occur during this check. Its cause is unknown.' }
    elseif ($Experience -eq 'Seen') { 'You observed the symptom. Window-wide readings alone cannot establish its cause.' }
    if ($primary) {
        "$($primary.summary) $($primary.limitation) [$($primary.evidence -join ', ')]"
    } elseif ($highCommit) {
        'Little commit headroom during this sample. Commit includes virtual memory. Physical RAM can still be available. [commit_percent]'
    } elseif ($missingKey) {
        'Some relevant checks are missing. The unanswered part is inconclusive.'
    } elseif ($choice.id -in 'Apps','Cpu','Ram') {
        'App ranking for this window. A high rank alone does not show a bottleneck.'
    } elseif ($choice.id -in 'Menus','Motion','Battery','Heat','SignIn') {
        'These readings describe current settings or conditions. They cannot predict the benefit of a change.'
    } else {
        'No matching warning in this check. Intermittent problems can still be missed.'
    }
    $facts
    if ($Plan.names -or $choice.id -in 'Apps','Cpu','Ram','Crashes','Hangs','Failures','Overview') { Format-QuickGroups $Plan $rows }
    if ($Report.run.window -eq 'Workload' -and $rows.sample_seconds.value) { Format-QuickTimeline $Report $choice }
    if ($gaps.Count) { "Gaps: $($gaps -join ', ')." }
    if ($rows.sample_seconds.value -and $rows.sample_seconds.value.Count -lt $Report.run.requestedSeconds) {
        'Some sampling intervals were missed.'
    }
    $other = @($Report.findings | Where-Object {
        $_.id -ne $primary.id -and ($_.impact -eq 'high' -or $_.id -eq 'observer_load' -or $_.id -in $selected.id)
    } | Select-Object -First 2)
    foreach ($item in $other) { "Also: $($item.summary) [$($item.evidence -join ', ')]" }
    if ($Plan.access -eq 'Review') { 'Review only. No settings changed by the diagnostic check.'; return }
    if ($Experience -eq 'Missed') { 'Next: wait for a normal occurrence and sample that task for 30 seconds if safe.' }
    elseif ($primary) { "Next: $($primary.nextTest)" }
    elseif ($highCommit) { 'Next: save work. Compare commit and responsiveness with one fewer nonessential workload before launching more.' }
    else { "Next: $($choice.next)" }
    "Success: $($choice.measure)"
    'No settings changed by the diagnostic check.'
    if ($Plan.access -eq 'Full') { 'Full access is a host choice. No permissions granted here. Restrict access again when done.' }
}
