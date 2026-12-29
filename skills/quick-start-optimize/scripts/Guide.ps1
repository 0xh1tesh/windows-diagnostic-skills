# One set of choices for the agent. No free text goes into commands.
function Get-QuickChoices {
    function Choice($Id, $Label, $Mode, $Metrics, $Rules, $Next, $Measure) {
        [pscustomobject]@{
            goal=$goal; question=$question; id=$Id; label=$Label; mode=$Mode
            metrics=$Metrics.Split(' '); rules=$Rules.Split(' '); next=$Next; measure=$Measure
        }
    }

    $goal = 'Make everyday work smoother'
    $question = 'Where do you feel the delay?'
    Choice Switching 'Switching apps or browser tabs' Load 'available_mib commit_percent page_reads_sec cpu_percent disk_latency_ms' 'memory_pressure disk_stalls cpu_busy busy_core' `
        'Compare the same app switch during normal use and during a pause.' 'Fewer pauses and less time to return to the app.'
    Choice Work 'Finishing a build, export or other heavy task' Load 'cpu_percent busy_core_percent available_mib disk_latency_ms' 'cpu_busy busy_core disk_stalls memory_pressure' `
        'Time the same project with the same power source and settings.' 'Shorter completion time beyond normal run-to-run variation.'
    Choice Memory 'Check memory pressure only' Memory 'available_mib commit_percent page_reads_sec' 'memory_pressure' `
        'Compare available RAM, commit and page reads during a smooth and a slow interval.' 'Fewer pauses during the same workload.'
    Choice Overview 'Unsure, check the whole PC' Survey 'free_gib disk_health available_mib cpu_percent reliability.app_crashes' '*' `
        'Pick one slow operation and time it during ordinary use before changing settings.' 'Less time for that same operation.'

    $goal = 'Improve gaming'
    $question = 'What breaks your flow in the game?'
    Choice Stutter 'Stutter or uneven frame pacing' Gaming 'gpu_3d_percent busy_core_percent available_mib cpu_percent disk_latency_ms reliability.display_resets power.source' 'display_resets memory_pressure disk_stalls cpu_busy busy_core gpu_3d_busy firmware_limit' `
        'Check frame times in the same scene with an existing overlay. These counters cannot measure frame pacing.' 'Fewer frame-time spikes in the same scene.'
    Choice Fps 'Low sustained frame rate' Gaming 'gpu_3d_percent cpu_percent busy_core_percent graphics.current_refresh_hz power.source' 'gpu_3d_busy cpu_busy busy_core firmware_limit' `
        'Compare actual FPS in the same scene, resolution and power state. Refresh rate is not FPS.' 'Higher repeatable FPS without worse frame pacing.'

    $goal = 'Start Windows faster'
    $question = 'When are you waiting?'
    Choice Boot 'Before sign-in' Startup 'startup.boot_samples startup.median_boot_ms startup.latest_boot_ms startup.latest_main_path_ms startup.latest_post_boot_ms disk_health' 'slow_boot io_events' `
        'Time power-on to the sign-in screen on the next normal boot. Windows boot events can include later stages.' 'Less time to reach sign-in across comparable boots.'
    Choice SignIn 'After sign-in, before I can work' Startup 'startup.registered_commands startup.boot_samples startup.latest_boot_ms startup.latest_main_path_ms startup.latest_post_boot_ms free_gib' 'slow_boot low_space io_events' `
        'Check Startup impact in Task Manager. Registrations alone do not prove startup cost.' 'Less time from sign-in to a usable desktop.'

    $goal = 'Find heavy apps'
    $question = 'Which resource matters most?'
    Choice Apps 'Top apps by CPU and private RAM' Load 'application.leaders cpu_percent available_mib commit_percent page_reads_sec sampler_cpu_percent' 'cpu_busy busy_core memory_pressure' `
        'Match the resource pressure to a task that felt slow. A top rank alone cannot establish the cause.' 'Fewer pauses doing the same work.'
    Choice Cpu 'CPU use by app' Load 'application.leaders cpu_percent busy_core_percent sampler_cpu_percent' 'cpu_busy busy_core' `
        'Compare sustained CPU while the task is slow. A brief burst can lead the ranking.' 'A more responsive task under the same load.'
    Choice Ram 'Private RAM by app' Load 'application.leaders available_mib commit_percent page_reads_sec' 'memory_pressure' `
        'Check whether rising private RAM coincides with low available memory and pauses.' 'More available RAM and fewer pauses during the same task.'

    $goal = 'Improve battery life or cooling'
    $question = 'What do you want to understand?'
    Choice Battery 'Short runtime on battery' Hardware 'hardware.full_to_design_percent hardware.battery_charge_percent hardware.battery_cycles power.source' 'firmware_limit' `
        'Compare charge lost over equal unplugged sessions at the same brightness. Capacity alone cannot predict runtime.' 'Less charge lost per hour of the same work.'
    Choice Heat 'Heat, fan noise or speed limits' Hardware 'hardware.cpu_package_c hardware.gpu_core_c hardware.cpu_limit_percent reliability.firmware_throttle_events power.source' 'firmware_limit hardware_events' `
        'Compare temperatures and clocks during normal work. An ACPI zone or a low clock alone cannot prove overheating.' 'Fewer slowdowns under comparable power and cooling conditions.'

    $goal = 'Investigate instability'
    $question = 'What happened? No need to reproduce a crash.'
    Choice Failures 'Apps closing or hanging' Reliability 'reliability.app_crashes reliability.app_hangs reliability.crash_groups reliability.hang_groups' 'recurring_crash recurring_hang app_instability' `
        'Match the last event to the task. Separate closures from temporary hangs.' 'Fewer failures over comparable use.'
    Choice Hangs 'Apps becoming unresponsive' Reliability 'reliability.app_hangs reliability.hang_groups' 'recurring_hang app_instability' `
        'Match the latest hang to the task and whether the app recovered.' 'Fewer hangs over comparable use.'
    Choice Crashes 'Apps closing unexpectedly' Reliability 'reliability.app_crashes reliability.crash_groups' 'recurring_crash app_instability' `
        'Match the latest incident to Reliability Monitor and check the affected app version. Avoid provoking a crash.' 'Fewer events during comparable use over the next week.'
    Choice Display 'Black screens or display resets' Reliability 'reliability.display_resets reliability.display_resets_last_age_seconds device.problem_count' 'display_resets device_review' `
        'Compare the reset time with the black screen and recent display driver changes.' 'No further resets during normal use.'
    Choice Restarts 'Unexpected restarts' Reliability 'reliability.unexpected_restarts reliability.whea_errors reliability.disk_io_warnings' 'unexpected_restarts hardware_events io_events' `
        'Match incident times against existing failure records. An unclean restart alone cannot identify the cause.' 'No unplanned restarts during normal use.'

    $goal = 'Check storage'
    $question = 'What worries you about the Windows drive?'
    Choice Space 'Running out of space' Storage 'free_gib free_percent size_gib' 'low_space' `
        'Compare the operation space requirement with available space. Review storage categories before removing anything.' 'Enough free space for that operation to finish.'
    Choice Drive 'Drive health or maintenance' Storage 'disk_health disk_media free_gib optimization_age_days' 'maintenance_review low_space' `
        'Confirm the physical drive mapping. Event age alone does not indicate that maintenance is due.' 'Healthy mapped drive and no recurring I/O warnings.'

    $goal = 'Change how the desktop feels'
    $question = 'Which interaction do you want to change?'
    Choice Menus 'Submenus open too slowly on hover' Desktop 'desktop.menu_delay_ms cpu_percent' 'cpu_busy memory_pressure' `
        'Check a classic cascading submenu. This delay does not control application launch speed.' 'Quicker hover opening without unwanted submenu activation.'
    Choice Motion 'Reduce minimize and restore animation' Desktop 'desktop.animations cpu_percent' 'cpu_busy memory_pressure' `
        'Compare minimizing and restoring the same window. Visual motion is a preference.' 'Less visible motion with comfortable navigation.'
}

function Get-QuickPlan {
    param([string]$Focus, [ValidateSet('Review','Guided','Full')][string]$Access='Guided',
        [switch]$Workload, [switch]$IncludeAppNames)
    $choice = Get-QuickChoices | Where-Object id -eq $Focus
    if (!$choice) { throw 'Choose one focus from -Options.' }
    $scope = @{
        Load='CPU, private RAM by app, memory pressure, 3D activity and Windows drive I/O'
        Memory='available memory, commit and page reads only'
        Gaming='graphics, power, hardware, recent faults and timed load'
        Desktop='desktop preferences, graphics and timed load'
        Survey='system drive, startup, hardware, desktop, power, graphics, recent faults and timed load'
        Storage='Windows volume space, disk health and maintenance history'
        Startup='startup registrations, services, boot history, recent faults and system drive'
        Hardware='battery, available temperatures, CPU limits, devices, graphics, power and recent faults'
        Reliability='seven days of fault counts, crash and hang groups, device status and system drive'
    }
    $timed = $choice.mode -in 'Load','Gaming','Desktop','Memory','Survey'
    $allowNames = $choice.id -in 'Apps','Cpu','Ram','Switching','Work','Failures','Hangs','Crashes','Overview','Stutter','Fps'
    if ($IncludeAppNames -and !$allowNames) { throw 'This focus does not offer app names.' }
    if ($Workload -and !$timed) { throw 'This focus uses a snapshot or existing history.' }
    [pscustomobject]@{
        choice=$choice; mode=$choice.mode; scope=$scope[$choice.mode]; access=$Access
        names=[bool]$IncludeAppNames; allowNames=$allowNames
        seconds=$(if (!$timed) {0} elseif ($Workload) {30} else {10})
        window=$(if ($Workload) {'Workload'} else {'Baseline'})
    }
}

function Format-QuickPlan($Plan) {
    "Goal: $($Plan.choice.label)"
    "Check: $($Plan.mode) - $($Plan.scope)."
    if ($Plan.seconds) { "Timing: $($Plan.window), $($Plan.seconds) seconds of sampling plus startup and checks." }
    else { 'Timing: snapshot or history, usually under 15 seconds.' }
    "Success: $($Plan.choice.measure)"
    if ($Plan.names) { 'Filtered executable names will appear in this output. The chat can receive them.' }
    else { 'App names hidden. Output can still reveal hardware, usage and timing.' }
    switch ($Plan.access) {
        Review { 'Review only. Return findings without offering actions.' }
        Guided { 'Guided: propose one relevant fix. Only a separate approval can authorize it.' }
        Full   {
            'Full access requested. Only you can grant it in your agent host. This command never changes permissions.'
            'A full agent may read private files, change data or use the network. Prefer a scoped grant.'
            'Every fix still needs approval. Return to restricted access in your host when finished.'
        }
    }
    'Read-only procedure on this PC with current permissions. Filtered output reaches chat. Say stop or use Cancel.'
}
