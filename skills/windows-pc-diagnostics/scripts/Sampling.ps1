# Raw Windows counters use 100ns processor ticks, not an English display name.
function Get-CpuDelta($Before, $After, $Elapsed, $Processors) {
    if ($null -eq $Before -or $null -eq $After -or $Elapsed -le 0 -or
        $Processors -le 0 -or $After -lt $Before) { return }
    $used = 100.0 * ($After - $Before) / $Elapsed / $Processors
    [math]::Min(100.0, $used)
}

function Get-LatencyDelta($Before, $After) {
    if (!$Before -or !$After -or $After.Transfers -le $Before.Transfers -or
        $After.Ticks -lt $Before.Ticks -or $After.Frequency -le 0 -or
        $Before.Frequency -ne $After.Frequency) { return }
    [math]::Round(1000.0 * ($After.Ticks - $Before.Ticks) /
        $After.Frequency / ($After.Transfers - $Before.Transfers), 2)
}

function Get-GpuDelta($Before, $After) {
    if (!$Before -or !$After) { return }
    $busy = @{}
    foreach ($instance in $After.Keys) {
        $old = $Before[$instance]
        $new = $After[$instance]
        if (!$old -or $null -eq $new.UtilizationPercentage -or $null -eq $old.UtilizationPercentage -or
            $new.UtilizationPercentage -lt $old.UtilizationPercentage -or $old.Timestamp_Sys100NS -le 0 -or
            $new.Timestamp_Sys100NS -le $old.Timestamp_Sys100NS) { continue }
        # The raw percentage is busy time in 100ns ticks, per process and engine.
        $key = $instance -replace '^pid_\d+_', ''
        $busy[$key] += 100.0 * ($new.UtilizationPercentage - $old.UtilizationPercentage) /
            ($new.Timestamp_Sys100NS - $old.Timestamp_Sys100NS)
    }
    if ($busy.Count) {
        $peak = ($busy.Values | Measure-Object -Maximum).Maximum
        [math]::Round([math]::Min(100.0, $peak), 1)
    }
}

function Get-CounterFrame([switch]$MemoryOnly, $Gaps) {
    $frame = @{}
    $cim = @{OperationTimeoutSec=2; ErrorAction='Stop'}
    try {
        $frame.memory = Get-CimInstance @cim -ClassName Win32_PerfRawData_PerfOS_Memory -Property AvailableMBytes,CommittedBytes,CommitLimit,PageReadsPersec,Timestamp_Sys100NS
    } catch { $Gaps.memory = Get-ProbeStatus $_ }
    if ($MemoryOnly) { return $frame }

    try {
        $frame.processors = @{}
        $processors = Get-CimInstance @cim -ClassName Win32_PerfRawData_PerfOS_Processor -Property Name,PercentProcessorTime,Timestamp_Sys100NS
        foreach ($cpu in $processors) {
            if ($null -ne $cpu.PercentProcessorTime -and $cpu.Timestamp_Sys100NS -gt 0) {
                $frame.processors[$cpu.Name] = $cpu
            }
        }
    } catch { $Gaps.cpu = Get-ProbeStatus $_ }
    try {
        $drive = [Environment]::SystemDirectory.Substring(0,2)
        $disk = Get-CimInstance @cim -ClassName Win32_PerfRawData_PerfDisk_LogicalDisk -Filter "Name='$drive'" -Property AvgDisksecPerTransfer,AvgDisksecPerTransfer_Base,Frequency_PerfTime,CurrentDiskQueueLength
        if ($disk -and $null -ne $disk.AvgDisksecPerTransfer -and $null -ne $disk.AvgDisksecPerTransfer_Base) {
            $frame.disk = @{
                Ticks = $disk.AvgDisksecPerTransfer
                Transfers = $disk.AvgDisksecPerTransfer_Base
                Frequency = $disk.Frequency_PerfTime
                Queue = $disk.CurrentDiskQueueLength
            }
        }
    } catch { $Gaps.disk = Get-ProbeStatus $_ }
    try {
        # Names stay inside the worker unless explicitly requested for output.
        $fields = 'IDProcess','ElapsedTime','PercentProcessorTime','Timestamp_Sys100NS','PrivateBytes','WorkingSetPrivate','Name'
        $processes = Get-CimInstance @cim -ClassName Win32_PerfRawData_PerfProc_Process -Filter 'IDProcess > 0' -Property $fields
        $frame.tasks = @{}
        foreach ($task in $processes) {
            if ($task.ElapsedTime -gt 0 -and $task.Timestamp_Sys100NS -gt 0) {
                # Raw ElapsedTime is the process start tick. Reject PID reuse.
                $key = '{0}:{1}' -f $task.IDProcess, $task.ElapsedTime
                $frame.tasks[$key] = $task
            }
        }
    } catch { $Gaps.processes = Get-ProbeStatus $_ }
    if (!$Gaps.gpu) {
        try {
            $frame.gpu = @{}
            $engines = Get-CimInstance @cim -ClassName Win32_PerfRawData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE '%engtype_3D'" -Property Name,UtilizationPercentage,Timestamp_Sys100NS
            foreach ($engine in $engines) {
                if ($engine.Name -match '^pid_\d+_luid_[0-9a-fx]+_[0-9a-fx]+_phys_\d+_eng_\d+_engtype_3D$') {
                    $frame.gpu[$engine.Name] = $engine
                }
            }
        } catch { $Gaps.gpu = Get-ProbeStatus $_ }
    }
    $frame
}

function Measure-Frame($Before, $After, [int]$Processors, [switch]$MemoryOnly, $Totals, [int]$ParentId, $AppTotals) {
    $point = @{}
    $mem = $After.memory
    $point.available_mib = $mem.AvailableMBytes
    if ($mem.CommitLimit -gt 0 -and $null -ne $mem.CommittedBytes) {
        $point.commit_percent = [math]::Round(100.0 * $mem.CommittedBytes / $mem.CommitLimit,1)
        $point.commit_mib = [math]::Round($mem.CommittedBytes / 1MB)
        $point.limit_mib = [math]::Round($mem.CommitLimit / 1MB)
    }
    $old = $Before.memory
    if ($old -and $mem -and $null -ne $old.PageReadsPersec -and $mem.PageReadsPersec -ge $old.PageReadsPersec -and
        $mem.Timestamp_Sys100NS -gt $old.Timestamp_Sys100NS) {
        $point.page_reads_sec = [math]::Round(1e7 * ($mem.PageReadsPersec - $old.PageReadsPersec) /
            ($mem.Timestamp_Sys100NS - $old.Timestamp_Sys100NS), 1)
    }
    if ($MemoryOnly) { return $point }

    $point.disk_latency_ms = Get-LatencyDelta $Before.disk $After.disk
    $point.disk_queue = $After.disk.Queue
    $point.gpu_3d_percent = Get-GpuDelta $Before.gpu $After.gpu
    foreach ($name in $After.processors.Keys) {
        if (!$Before.processors) { break }
        $prev = $Before.processors[$name]
        $cpu = $After.processors[$name]
        if (!$prev -or $cpu.Timestamp_Sys100NS -le $prev.Timestamp_Sys100NS) { continue }
        # PERF_100NSEC_TIMER_INV records idle time on processor instances.
        $idle = Get-CpuDelta $prev.PercentProcessorTime $cpu.PercentProcessorTime ($cpu.Timestamp_Sys100NS - $prev.Timestamp_Sys100NS) 1
        if ($null -eq $idle) { continue }
        $busy = [math]::Round(100.0 - $idle, 1)
        if ($name -eq '_Total') { $point.cpu_percent = $busy }
        elseif ($busy -gt $point.busy_core_percent) { $point.busy_core_percent = $busy }
    }

    $apps = @{}
    $unclassified = 0
    foreach ($key in $After.tasks.Keys) {
        $task = $After.tasks[$key]
        if ($null -ne $task.PrivateBytes -and $task.PrivateBytes -gt $point.max_private_bytes) {
            $point.max_private_bytes = $task.PrivateBytes
        }
        if (!$Before.tasks -or !$Before.tasks[$key]) { continue }
        $prev = $Before.tasks[$key]
        $elapsed = [double]$task.Timestamp_Sys100NS - [double]$prev.Timestamp_Sys100NS
        $share = Get-CpuDelta $prev.PercentProcessorTime $task.PercentProcessorTime $elapsed $Processors
        if ($null -eq $share) { continue }
        if ($task.IDProcess -eq $PID) { $point.sampler_cpu_percent = [math]::Round($share,1); continue }
        if ($task.IDProcess -eq $ParentId) { continue }
        if ($share -gt $point.max_process_percent) { $point.max_process_percent = [math]::Round($share,1) }
        if ($null -eq $Totals -or $null -eq $task.WorkingSetPrivate -or $task.WorkingSetPrivate -lt 0) { continue }
        if (!$Totals.ContainsKey($key)) {
            $label = $task.Name -replace '#\d+$',''
            if (!(Test-AppLabel $label)) { $label = $null }
            $Totals[$key] = @{Name=$label; Samples=0; Sum=0.0; Peak=0.0; Ram=0L}
        }
        $entry = $Totals[$key]
        $entry.Samples++
        $entry.Sum += $share
        if ($share -gt $entry.Peak) { $entry.Peak = $share }
        if ($task.WorkingSetPrivate -gt $entry.Ram) { $entry.Ram = $task.WorkingSetPrivate }

        if ($null -eq $AppTotals) { continue }
        $label = $entry.Name
        if (!$label) { $unclassified++; continue }
        if (!$apps.ContainsKey($label)) { $apps[$label] = @{Cpu=0.0; Ram=0L; Workers=0} }
        $current = $apps[$label]
        $current.Cpu += $share
        $current.Ram += $task.WorkingSetPrivate
        $current.Workers++
    }
    # Take peaks of simultaneous totals. Individual process peaks need not coincide.
    if ($apps.Count -or $unclassified) { $point.'application.unclassified' = $unclassified }
    foreach ($label in $apps.Keys) {
        $current = $apps[$label]
        if (!$AppTotals.ContainsKey($label)) {
            $AppTotals[$label] = @{Name=$label; Samples=0; Sum=0.0; Peak=0.0; Ram=0L; PeakProcesses=0}
        }
        $entry = $AppTotals[$label]
        $cpuShare = [math]::Min(100.0, $current.Cpu)
        $entry.Samples++
        $entry.Sum += $cpuShare
        if ($cpuShare -gt $entry.Peak) { $entry.Peak = $cpuShare }
        if ($current.Ram -gt $entry.Ram) { $entry.Ram = $current.Ram }
        if ($current.Workers -gt $entry.PeakProcesses) { $entry.PeakProcesses = $current.Workers }
    }
    $point
}

function Get-ProcessLeaders($Totals, [switch]$IncludeAppNames, [switch]$Applications) {
    $limit = if ($Applications) { 5 } else { 3 }
    $candidates = foreach ($entry in $Totals.Values) {
        if (!$entry.Samples) { continue }
        $label = $null
        if ($IncludeAppNames -and (Test-AppLabel $entry.Name)) { $label = $entry.Name }
        $item = [ordered]@{
            name=$label; samples=$entry.Samples
            avgCpuPercent=[math]::Round([math]::Min([double]$entry.Peak, $entry.Sum / $entry.Samples), 1)
            peakCpuPercent=[math]::Round($entry.Peak, 1)
            peakPrivateMiB=[math]::Round($entry.Ram / 1MB, 1)
        }
        if ($Applications) { $item.peakProcesses = $entry.PeakProcesses }
        [pscustomobject]$item
    }
    $cpu = @($candidates | Where-Object { $_.avgCpuPercent -gt 0 } |
        Sort-Object avgCpuPercent,samples,peakPrivateMiB -Descending | Select-Object -First $limit)
    $ram = @($candidates | Sort-Object peakPrivateMiB,avgCpuPercent -Descending | Select-Object -First $limit)
    $cpu
    foreach ($entry in $ram) { if ($entry -notin $cpu) { $entry } }
}

function Get-LoadEvidence {
    param([int]$Seconds, [switch]$MemoryOnly, [int]$ParentId, [switch]$IncludeAppNames)
    $units = [ordered]@{
        sample_seconds='s'; available_mib='MiB'; commit_percent='percent'
        commit_mib='MiB'; limit_mib='MiB'; page_reads_sec='reads/s'
    }
    if (!$MemoryOnly) {
        $units += [ordered]@{
            cpu_percent='percent'; busy_core_percent='percent'; disk_latency_ms='ms'
            disk_queue='count'; max_process_percent='percent'; sampler_cpu_percent='percent'
            max_private_bytes='bytes'; gpu_3d_percent='percent'
            'application.unclassified'='count'
        }
    }
    $series = @{}
    foreach ($name in $units.Keys) { $series[$name] = [Collections.Generic.List[object]]::new() }
    $gaps = @{}
    $totals = @{}
    $appTotals = @{}
    $previous = Get-CounterFrame -MemoryOnly:$MemoryOnly -Gaps $gaps
    $logical = [Environment]::ProcessorCount
    New-Observation -Id sample_start -Source Stopwatch -Value ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) -Unit unix_ms
    $clock = [Diagnostics.Stopwatch]::StartNew()
    for ($step = 1; $step -le $Seconds; $step++) {
        if ($ParentId -gt 0 -and !(Get-Process -Id $ParentId -ErrorAction SilentlyContinue)) { return }
        $wait = $step * 1000 - $clock.ElapsedMilliseconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
        $frame = Get-CounterFrame -MemoryOnly:$MemoryOnly -Gaps $gaps
        $elapsed = $clock.Elapsed.TotalSeconds
        $point = Measure-Frame $previous $frame $logical -MemoryOnly:$MemoryOnly -Totals $totals -ParentId $ParentId -AppTotals $appTotals
        $point.sample_seconds = [math]::Round($elapsed,3)
        foreach ($name in $units.Keys) { $series[$name].Add($point[$name]) }
        $previous = $frame
        # Skip missed ticks, rather than counting bursts as seconds of sustained load.
        $step = [math]::Max($step, [int][math]::Floor($clock.Elapsed.TotalSeconds))
    }

    foreach ($name in $units.Keys) {
        $data = $series[$name].ToArray()
        if ($data.Count -and ($data -ne $null).Count -gt 0) {
            New-Observation -Id $name -Source Sampling -Value $data -Unit $units[$name]
        } else {
            New-Observation -Id $name -Source Sampling -Status unsupported -Unit $units[$name]
        }
    }
    if (!$MemoryOnly) {
        $leaders = @(Get-ProcessLeaders $totals -IncludeAppNames:$IncludeAppNames)
        if ($leaders.Count) {
            New-Observation -Id process.leaders -Source Sampling -Value $leaders -Unit processes
        } else {
            New-Observation -Id process.leaders -Source Sampling -Status unsupported -Unit processes
        }
        $applications = @(Get-ProcessLeaders $appTotals -Applications -IncludeAppNames:$IncludeAppNames)
        if ($applications.Count) {
            New-Observation -Id application.leaders -Source Sampling -Value $applications -Unit applications
        } else {
            New-Observation -Id application.leaders -Source Sampling -Status unsupported -Unit applications
        }
    }
    foreach ($provider in $gaps.Keys) {
        New-Observation -Id "gap.$provider" -Source Sampling -Status $gaps[$provider]
    }
}
