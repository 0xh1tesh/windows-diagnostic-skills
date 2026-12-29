function Get-InventoryErrorStatus {
    param($ErrorRecord)

    $exception = $ErrorRecord.Exception.GetBaseException()
    if ($exception -is [System.UnauthorizedAccessException] -or
        $exception.HResult -eq -2147024891 -or
        $ErrorRecord.CategoryInfo.Category -in @('PermissionDenied', 'SecurityError') -or
        ($exception -is [Microsoft.Management.Infrastructure.CimException] -and $exception.NativeErrorCode -eq 'AccessDenied')) {
        return 'denied'
    }
    if ($exception -is [System.Management.Automation.CommandNotFoundException] -or
        $ErrorRecord.FullyQualifiedErrorId -match '^(NoMatchingLogsFound|NoMatchingProvidersFound),' -or
        ($exception -is [Microsoft.Management.Infrastructure.CimException] -and
            $exception.NativeErrorCode -in @('InvalidClass', 'InvalidNamespace', 'NotSupported'))) {
        return 'unsupported'
    }
    return 'failed'
}

function Invoke-InventoryQuery {
    param([string]$Provider, [string[]]$ObservationIds, [scriptblock]$Read)

    try {
        $observations = & $Read
        $observations
    } catch {
        $status = Get-InventoryErrorStatus $_
        foreach ($id in $ObservationIds) {
            New-Observation -Id $id -Source $Provider -Status $status
        }
    }
}

function Get-InventoryCimRows {
    param([string]$Class, [string[]]$Property, [string]$Filter,
        [string]$Namespace = 'root/cimv2', [int]$Limit = 1024)

    $query = @{
        ClassName = $Class
        Namespace = $Namespace
        Property = $Property
        OperationTimeoutSec = 3
        ErrorAction = 'Stop'
    }
    if ($Filter) { $query.Filter = $Filter }
    $rows = @(Get-CimInstance @query | Select-Object -First ($Limit + 1))
    if ($rows.Count -gt $Limit) {
        throw [System.InvalidOperationException]::new('Inventory row limit exceeded.')
    }
    $rows
}

function Get-InventoryEvents {
    param([string]$Log, [string]$EventProvider, [int[]]$EventId, [datetime]$Since, [int]$Limit, [int[]]$Level)

    $filter = @{ LogName = $Log; ProviderName = $EventProvider; Id = $EventId; StartTime = $Since }
    if ($Level) { $filter.Level = $Level }
    try {
        Get-WinEvent -FilterHashtable $filter -MaxEvents $Limit -ErrorAction Stop
    } catch {
        if ($_.FullyQualifiedErrorId -notmatch '^NoMatchingEventsFound,') { throw }
    }
}

function Get-StartupEvidence {
    Invoke-InventoryQuery 'Startup CIM' 'startup.registered_commands' {
        # Registration can outlive a disabled startup entry.
        $commands = @(Get-InventoryCimRows Win32_StartupCommand User)
        New-Observation -Id 'startup.registered_commands' -Source 'Startup CIM' -Value $commands.Count -Unit 'count'
    }

    $serviceIds = 'startup.services_running', 'startup.services_auto_stopped', 'startup.spooler_running'
    Invoke-InventoryQuery 'Service CIM' $serviceIds {
        $services = @(Get-InventoryCimRows Win32_Service Name, State, StartMode)
        if ($services.Count -eq 0) {
            foreach ($id in $serviceIds) { New-Observation -Id $id -Source 'Service CIM' -Status 'unsupported' }
            return
        }
        $running = @($services | Where-Object State -eq 'Running')
        $autoStopped = @($services | Where-Object { $_.StartMode -eq 'Auto' -and $_.State -eq 'Stopped' })
        $spooler = @($services | Where-Object Name -eq 'Spooler')
        New-Observation -Id 'startup.services_running' -Source 'Service CIM' -Value $running.Count -Unit 'count'
        New-Observation -Id 'startup.services_auto_stopped' -Source 'Service CIM' -Value $autoStopped.Count -Unit 'count'
        if ($spooler.Count -eq 1) {
            New-Observation -Id 'startup.spooler_running' -Source 'Service CIM' -Value ($spooler[0].State -eq 'Running') -Unit 'bool'
        } else {
            New-Observation -Id 'startup.spooler_running' -Source 'Service CIM' -Status 'unsupported'
        }
    }

    Invoke-InventoryQuery 'System CIM' 'startup.hypervisor_present' {
        $system = Get-InventoryCimRows Win32_ComputerSystem HypervisorPresent -Limit 1
        if ($null -ne $system -and $system.HypervisorPresent -is [bool]) {
            New-Observation -Id 'startup.hypervisor_present' -Source 'System CIM' -Value $system.HypervisorPresent -Unit 'bool'
        } else {
            New-Observation -Id 'startup.hypervisor_present' -Source 'System CIM' -Status 'unsupported'
        }
    }

    $bootIds = 'startup.boot_samples', 'startup.latest_boot_ms', 'startup.median_boot_ms',
        'startup.latest_main_path_ms', 'startup.latest_post_boot_ms'
    Invoke-InventoryQuery 'Boot event log' $bootIds {
        $provider = 'Microsoft-Windows-Diagnostics-Performance'
        $channel = "$provider/Operational"
        $log = Get-WinEvent -ListLog $channel -ErrorAction Stop
        if (-not $log.IsEnabled) {
            foreach ($id in $bootIds) { New-Observation -Id $id -Source 'Boot event log' -Status 'unsupported' }
            return
        }
        $bootTimes = @()
        $latestPhases = $null
        foreach ($event in (Get-InventoryEvents $channel $provider 100 (Get-Date).AddDays(-30) 8)) {
            # Read the named duration fields. Formatted messages can contain paths and be localized.
            try {
                $xml = [xml]::new()
                $xml.XmlResolver = $null
                $xml.LoadXml($event.ToXml())
            } finally {
                if ($event -is [System.IDisposable]) { $event.Dispose() }
            }
            $value = $xml.SelectSingleNode('/*[local-name()="Event"]/*[local-name()="EventData"]/*[local-name()="Data" and @Name="BootTime"]')
            $milliseconds = 0
            if ($null -ne $value -and [int]::TryParse($value.InnerText, [ref]$milliseconds) -and $milliseconds -gt 0) {
                $bootTimes += $milliseconds
                if ($null -eq $latestPhases) {
                    $latestPhases = [ordered]@{}
                    foreach ($phase in @(
                        @{ Id = 'startup.latest_main_path_ms'; Name = 'MainPathBootTime' }
                        @{ Id = 'startup.latest_post_boot_ms'; Name = 'BootPostBootTime' }
                    )) {
                        $node = $xml.SelectSingleNode("/*[local-name()='Event']/*[local-name()='EventData']/*[local-name()='Data' and @Name='$($phase.Name)']")
                        $phaseMs = 0
                        if ($null -ne $node -and
                            [int]::TryParse($node.InnerText, [System.Globalization.NumberStyles]::None, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$phaseMs) -and
                            $phaseMs -gt 0 -and $phaseMs -le $milliseconds) {
                            $latestPhases[$phase.Id] = $phaseMs
                        } else {
                            $latestPhases[$phase.Id] = $null
                        }
                    }
                }
            }
        }
        New-Observation -Id 'startup.boot_samples' -Source 'Boot event log' -Value $bootTimes.Count -Unit 'count'
        if ($bootTimes.Count -eq 0) {
            foreach ($id in 'startup.latest_boot_ms', 'startup.median_boot_ms', 'startup.latest_main_path_ms', 'startup.latest_post_boot_ms') {
                New-Observation -Id $id -Source 'Boot event log' -Status 'unsupported'
            }
            return
        }
        $sorted = @($bootTimes | Sort-Object)
        $lower = [int][math]::Floor(($sorted.Count - 1) / 2)
        $upper = [int][math]::Floor($sorted.Count / 2)
        $median = ([double]$sorted[$lower] + $sorted[$upper]) / 2
        New-Observation -Id 'startup.latest_boot_ms' -Source 'Boot event log' -Value $bootTimes[0] -Unit 'ms'
        New-Observation -Id 'startup.median_boot_ms' -Source 'Boot event log' -Value $median -Unit 'ms'
        foreach ($id in $latestPhases.Keys) {
            if ($null -ne $latestPhases[$id]) {
                New-Observation -Id $id -Source 'Boot event log' -Value $latestPhases[$id] -Unit 'ms'
            } else {
                New-Observation -Id $id -Source 'Boot event log' -Status 'unsupported'
            }
        }
    }
}

function Get-AppAttribution {
    param(
        $Events,
        $Now,
        [string]$GroupId,
        [string]$UnattributedId,
        [string]$CountProperty,
        [string]$DataXPath,
        [switch]$IncludeAppNames
    )

    $groups = @{}
    $unknown = 0
    foreach ($event in $Events) {
        $unknown++
        try {
            # Read only the structured executable field. Never parse messages or paths.
            $xml = [xml]::new()
            $xml.XmlResolver = $null
            $xml.LoadXml($event.ToXml())
            $field = $xml.SelectSingleNode($DataXPath)
            if (!$field -or !(Test-AppLabel $field.InnerText) -or $field.InnerText -notmatch '\.exe\z') { continue }
            $label = $field.InnerText
            $age = $null
            if ($event.PSObject.Properties['TimeCreated'] -and $event.TimeCreated -is [datetime]) {
                $age = [long][math]::Max(0, [math]::Floor(($Now.ToUniversalTime() - $event.TimeCreated.ToUniversalTime()).TotalSeconds))
            }
            if (!$groups.ContainsKey($label)) {
                $entry = [ordered]@{ name = $null }
                $entry[$CountProperty] = 0
                $entry.lastAgeSeconds = $null
                if ($IncludeAppNames) { $entry.name = $label }
                $groups[$label] = [pscustomobject]$entry
            }
            $item = $groups[$label]
            $item.$CountProperty++
            if ($null -ne $age -and ($null -eq $item.lastAgeSeconds -or $age -lt $item.lastAgeSeconds)) {
                $item.lastAgeSeconds = $age
            }
            $unknown--
        } catch { continue }
    }
    $top = @($groups.Values | Sort-Object @{Expression=$CountProperty;Descending=$true},lastAgeSeconds | Select-Object -First 5)
    New-Observation -Id $GroupId -Source 'Windows event log' -Value $top -Unit apps
    New-Observation -Id $UnattributedId -Source 'Windows event log' -Value $unknown -Unit count
}

function Get-CrashAttribution($Events, $Now, [switch]$IncludeAppNames) {
    Get-AppAttribution -Events $Events -Now $Now `
        -GroupId 'reliability.crash_groups' `
        -UnattributedId 'reliability.crashes_unattributed' `
        -CountProperty 'crashes' `
        -DataXPath "/*[local-name()='Event']/*[local-name()='EventData']/*[local-name()='Data'][@Name='AppName' or @Name='ApplicationName']" `
        -IncludeAppNames:$IncludeAppNames
}

function Get-ReliabilityEvidence {
    param([switch]$IncludeAppNames)
    $eventSignals = @(
        @{ Id = 'reliability.app_crashes'; Log = 'Application'; EventProvider = 'Application Error'; Code = 1000 }
        @{ Id = 'reliability.app_hangs'; Log = 'Application'; EventProvider = 'Application Hang'; Code = 1002 }
        @{ Id = 'reliability.display_resets'; Log = 'System'; EventProvider = 'Display'; Code = 4101 }
        @{ Id = 'reliability.whea_errors'; Log = 'System'; EventProvider = 'Microsoft-Windows-WHEA-Logger'; Code = @(1, 17, 18, 19, 20, 46, 47) }
        @{ Id = 'reliability.unexpected_restarts'; Log = 'System'; EventProvider = 'Microsoft-Windows-Kernel-Power'; Code = 41 }
        @{ Id = 'reliability.firmware_throttle_events'; Log = 'System'; EventProvider = 'Microsoft-Windows-Kernel-Processor-Power'; Code = 37 }
        @{ Id = 'reliability.disk_bad_blocks'; Log = 'System'; EventProvider = 'disk'; Code = 7 }
        @{ Id = 'reliability.disk_io_warnings'; Log = 'System'; EventProvider = 'disk'; Code = @(11, 15, 51, 153, 157) }
        @{ Id = 'reliability.ntfs_errors'; Log = 'System'; EventProvider = 'Microsoft-Windows-Ntfs'; Code = @(55, 98); Level = @(1, 2, 3) }
    )
    $now = Get-Date
    $since = $now.AddDays(-7)
    foreach ($signal in $eventSignals) {
        $ids = @($signal.Id)
        if ($signal.Id -eq 'reliability.app_crashes') { $ids += 'reliability.crash_groups','reliability.crashes_unattributed' }
        if ($signal.Id -eq 'reliability.app_hangs') { $ids += 'reliability.hang_groups','reliability.hangs_unattributed' }
        Invoke-InventoryQuery 'Windows event log' $ids {
            # Counts at the cap are lower bounds.
            $events = @(Get-InventoryEvents $signal.Log $signal.EventProvider $signal.Code $since 128 -Level $signal['Level'])
            $latest = $null
            try {
                if ($events.Count -gt 0) { $latest = $events[0].TimeCreated }
                if ($signal.Id -eq 'reliability.app_crashes') {
                    Get-CrashAttribution $events $now -IncludeAppNames:$IncludeAppNames
                } elseif ($signal.Id -eq 'reliability.app_hangs') {
                    Get-AppAttribution -Events $events -Now $now `
                        -GroupId 'reliability.hang_groups' `
                        -UnattributedId 'reliability.hangs_unattributed' `
                        -CountProperty 'hangs' `
                        -DataXPath "/*[local-name()='Event']/*[local-name()='EventData']/*[local-name()='Data'][@Name='AppName']" `
                        -IncludeAppNames:$IncludeAppNames
                }
            } finally {
                foreach ($event in $events) {
                    if ($event -is [System.IDisposable]) { $event.Dispose() }
                }
            }
            New-Observation -Id $signal.Id -Source 'Windows event log' -Value $events.Count -Unit 'count'
            if ($events.Count -gt 0) {
                $ageId = $signal.Id + '_last_age_seconds'
                if ($latest -is [datetime]) {
                    $age = [long][math]::Max(0, [math]::Floor(($now.ToUniversalTime() - $latest.ToUniversalTime()).TotalSeconds))
                    New-Observation -Id $ageId -Source 'Windows event log' -Value $age -Unit 'seconds'
                } else {
                    New-Observation -Id $ageId -Source 'Windows event log' -Status 'unsupported'
                }
            }
        }
    }

    Invoke-InventoryQuery 'OS CIM' 'reliability.uptime_seconds' {
        $os = Get-InventoryCimRows Win32_OperatingSystem LastBootUpTime -Limit 1
        $now = [datetime]::UtcNow
        if ($null -ne $os -and $os.LastBootUpTime -is [datetime] -and $os.LastBootUpTime.ToUniversalTime() -le $now) {
            $seconds = [long][math]::Floor(($now - $os.LastBootUpTime.ToUniversalTime()).TotalSeconds)
            New-Observation -Id 'reliability.uptime_seconds' -Source 'OS CIM' -Value $seconds -Unit 'seconds'
        } else {
            New-Observation -Id 'reliability.uptime_seconds' -Source 'OS CIM' -Status 'unsupported'
        }
    }
}

function Get-DeviceEvidence {
    Invoke-InventoryQuery 'Device CIM' ('device.problem_count', 'device.problem_code') {
        $problems = @(Get-InventoryCimRows Win32_PnPEntity ConfigManagerErrorCode -Filter 'Present = TRUE AND ConfigManagerErrorCode > 0')
        $codes = @($problems | Select-Object -ExpandProperty ConfigManagerErrorCode -Unique)
        New-Observation -Id 'device.problem_count' -Source 'Device CIM' -Value $problems.Count -Unit 'count'
        if ($codes.Count -eq 1 -and $codes[0] -is [uint32]) {
            New-Observation -Id 'device.problem_code' -Source 'Device CIM' -Value $codes[0] -Unit 'code'
        } else {
            New-Observation -Id 'device.problem_code' -Source 'Device CIM' -Status 'skipped'
        }
    }

    Invoke-InventoryQuery 'Processor CIM' ('device.cpu_packages', 'device.cpu_cores', 'device.cpu_logical_processors') {
        $cpus = @(Get-InventoryCimRows Win32_Processor NumberOfCores, NumberOfLogicalProcessors -Limit 256)
        if ($cpus.Count) {
            New-Observation -Id 'device.cpu_packages' -Source 'Processor CIM' -Value $cpus.Count -Unit 'count'
        } else {
            New-Observation -Id 'device.cpu_packages' -Source 'Processor CIM' -Status 'unsupported'
        }
        $properties = [ordered]@{ 'device.cpu_cores' = 'NumberOfCores'; 'device.cpu_logical_processors' = 'NumberOfLogicalProcessors' }
        foreach ($id in $properties.Keys) {
            $values = @($cpus | ForEach-Object { $_.($properties[$id]) } | Where-Object { $_ -gt 0 })
            if ($values.Count -gt 0 -and $values.Count -eq $cpus.Count) {
                New-Observation -Id $id -Source 'Processor CIM' -Value ([long]($values | Measure-Object -Sum).Sum) -Unit 'count'
            } else {
                New-Observation -Id $id -Source 'Processor CIM' -Status 'unsupported'
            }
        }
    }

    $ramIds = 'device.ram_modules', 'device.ram_capacity_bytes', 'device.ram_configured_min', 'device.ram_configured_max'
    Invoke-InventoryQuery 'Memory CIM' $ramIds {
        $modules = @(Get-InventoryCimRows Win32_PhysicalMemory Capacity, ConfiguredClockSpeed -Limit 256)
        if ($modules.Count -eq 0) {
            foreach ($id in $ramIds) { New-Observation -Id $id -Source 'Memory CIM' -Status 'unsupported' }
            return
        }
        New-Observation -Id 'device.ram_modules' -Source 'Memory CIM' -Value $modules.Count -Unit 'count'
        $capacity = @($modules | Where-Object Capacity -gt 0)
        if ($capacity.Count -eq $modules.Count) {
            New-Observation -Id 'device.ram_capacity_bytes' -Source 'Memory CIM' -Value ([long]($capacity | Measure-Object Capacity -Sum).Sum) -Unit 'bytes'
        } else {
            New-Observation -Id 'device.ram_capacity_bytes' -Source 'Memory CIM' -Status 'unsupported'
        }
        $configured = @($modules | Where-Object ConfiguredClockSpeed -gt 0)
        if ($configured.Count -eq $modules.Count) {
            $speed = $configured | Measure-Object ConfiguredClockSpeed -Minimum -Maximum
            New-Observation -Id 'device.ram_configured_min' -Source 'Memory CIM' -Value ([int]$speed.Minimum) -Unit 'mt_s'
            New-Observation -Id 'device.ram_configured_max' -Source 'Memory CIM' -Value ([int]$speed.Maximum) -Unit 'mt_s'
        } else {
            New-Observation -Id 'device.ram_configured_min' -Source 'Memory CIM' -Status 'unsupported'
            New-Observation -Id 'device.ram_configured_max' -Source 'Memory CIM' -Status 'unsupported'
        }
    }
}

function Get-InventoryPreference {
    param([string]$Id, [string]$Path, [string]$Name, [string]$Unit = 'bool',
        [int]$TrueValue = 1, [int]$FalseValue = 0)

    Invoke-InventoryQuery 'Registry setting' $Id {
        try {
            $value = Get-ItemPropertyValue -LiteralPath $Path -Name $Name -ErrorAction Stop
        } catch {
            if ($_.CategoryInfo.Category -ne 'ObjectNotFound' -and
                $_.FullyQualifiedErrorId -notmatch '^Argument,Microsoft\.PowerShell\.Commands\.GetItemPropertyValueCommand$') { throw }
            $value = $null
        }
        if ($value -is [array] -or [string]$value -cnotmatch '\A[0-9]{1,5}\z') {
            New-Observation -Id $Id -Source 'Registry setting' -Status 'unsupported'
            return
        }
        $number = [int]$value
        if ($Unit -eq 'ms') {
            New-Observation -Id $Id -Source 'Registry setting' -Value $number -Unit 'ms'
        } elseif ($number -in @($FalseValue, $TrueValue)) {
            New-Observation -Id $Id -Source 'Registry setting' -Value ($number -eq $TrueValue) -Unit 'bool'
        } else {
            New-Observation -Id $Id -Source 'Registry setting' -Status 'unsupported'
        }
    }
}

function Get-GraphicsEvidence {
    $gameBar = 'HKCU:\Software\Microsoft\GameBar'
    Get-InventoryPreference 'graphics.game_mode_preference' $gameBar 'AutoGameModeEnabled'
    Get-InventoryPreference 'graphics.controller_shortcut' $gameBar 'UseNexusForGameBarEnabled'
    Get-InventoryPreference 'graphics.capture_preference' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled'
    Get-InventoryPreference 'graphics.hags_preference' 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' -TrueValue 2 -FalseValue 1

    Invoke-InventoryQuery 'Display CIM' ('graphics.adapters', 'graphics.current_refresh_hz') {
        $adapters = @(Get-InventoryCimRows Win32_VideoController CurrentRefreshRate -Limit 64)
        New-Observation -Id 'graphics.adapters' -Source 'Display CIM' -Value $adapters.Count -Unit 'count'
        $rates = @($adapters | Where-Object CurrentRefreshRate -gt 1 | Select-Object -ExpandProperty CurrentRefreshRate -Unique)
        if ($rates.Count -eq 1) {
            New-Observation -Id 'graphics.current_refresh_hz' -Source 'Display CIM' -Value $rates[0] -Unit 'hz'
        } else {
            New-Observation -Id 'graphics.current_refresh_hz' -Source 'Display CIM' -Status 'unsupported'
        }
    }

    $engineTypes = [ordered]@{ '3d' = '3D'; 'copy' = 'Copy'; 'video_decode' = 'VideoDecode'; 'video_encode' = 'VideoEncode' }
    $engineIds = @(foreach ($type in $engineTypes.Keys) { "graphics.engines_$type"; "graphics.peak_${type}_percent" })
    Invoke-InventoryQuery 'GPU engine CIM' $engineIds {
        $engines = @(Get-InventoryCimRows Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine Name, UtilizationPercentage -Limit 4096)
        foreach ($type in $engineTypes.Keys) {
            $countId = "graphics.engines_$type"
            $peakId = "graphics.peak_${type}_percent"
            $instances = @($engines | Where-Object { $_.Name -like "*_engtype_$($engineTypes[$type])" })
            if ($engines.Count -gt 0) {
                New-Observation -Id $countId -Source 'GPU engine CIM' -Value $instances.Count -Unit 'count'
            } else {
                New-Observation -Id $countId -Source 'GPU engine CIM' -Status 'unsupported'
            }
            if ($instances.Count -gt 0 -and @($instances | Where-Object { $null -eq $_.UtilizationPercentage -or $_.UtilizationPercentage -gt 100 }).Count -eq 0) {
                $peak = ($instances | Measure-Object UtilizationPercentage -Maximum).Maximum
                New-Observation -Id $peakId -Source 'GPU engine CIM' -Value ([int]$peak) -Unit 'percent'
            } else {
                New-Observation -Id $peakId -Source 'GPU engine CIM' -Status 'unsupported'
            }
        }
    }

    $memoryProperties = [ordered]@{ 'graphics.dedicated_usage_bytes' = 'DedicatedUsage'; 'graphics.shared_usage_bytes' = 'SharedUsage' }
    Invoke-InventoryQuery 'GPU memory CIM' @($memoryProperties.Keys) {
        $memory = @(Get-InventoryCimRows Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory DedicatedUsage, SharedUsage -Filter "Name <> '_Total'" -Limit 64)
        foreach ($id in $memoryProperties.Keys) {
            $field = $memoryProperties[$id]
            if ($memory.Count -gt 0 -and @($memory | Where-Object { $null -eq $_.$field }).Count -eq 0) {
                New-Observation -Id $id -Source 'GPU memory CIM' -Value ([long]($memory | Measure-Object $field -Sum).Sum) -Unit 'bytes'
            } else {
                New-Observation -Id $id -Source 'GPU memory CIM' -Status 'unsupported'
            }
        }
    }
}

function Get-HardwareEvidence {
    Invoke-InventoryQuery 'Battery CIM' 'hardware.battery_charge_percent' {
        $batteries = @(Get-InventoryCimRows Win32_Battery EstimatedChargeRemaining -Limit 16)
        $charge = $null
        if ($batteries.Count -eq 1 -and $null -ne $batteries[0].EstimatedChargeRemaining -and
            $batteries[0].EstimatedChargeRemaining -le 100) { $charge = $batteries[0].EstimatedChargeRemaining }
        New-Observation -Id hardware.battery_charge_percent -Source 'Battery CIM' -Unit percent -Value $charge
    }
    Invoke-InventoryQuery 'Battery WMI' 'hardware.full_to_design_percent' {
        $design = @(Get-InventoryCimRows BatteryStaticData InstanceName,DesignedCapacity -Namespace root/wmi -Limit 16)
        $full = @(Get-InventoryCimRows BatteryFullChargedCapacity InstanceName,FullChargedCapacity -Namespace root/wmi -Limit 16)
        $ratio = $null
        if ($design.Count -eq 1 -and $full.Count -eq 1 -and $design[0].InstanceName -and
            $design[0].InstanceName -eq $full[0].InstanceName -and
            $design[0].DesignedCapacity -gt 0 -and $design[0].DesignedCapacity -lt [uint32]::MaxValue -and
            $full[0].FullChargedCapacity -gt 0 -and $full[0].FullChargedCapacity -lt [uint32]::MaxValue) {
            $pct = 100.0 * $full[0].FullChargedCapacity / $design[0].DesignedCapacity
            if ($pct -le 150) { $ratio = [math]::Round($pct,1) }
        }
        New-Observation -Id hardware.full_to_design_percent -Source 'Battery WMI' -Unit ratio_percent -Value $ratio
    }
    Invoke-InventoryQuery 'Battery WMI' 'hardware.battery_cycles' {
        $cycles = @(Get-InventoryCimRows BatteryCycleCount CycleCount -Namespace root/wmi -Limit 16)
        $value = $null
        if ($cycles.Count -eq 1 -and $cycles[0].CycleCount -gt 0 -and $cycles[0].CycleCount -lt [uint32]::MaxValue) {
            $value = $cycles[0].CycleCount
        }
        New-Observation -Id hardware.battery_cycles -Source 'Battery WMI' -Unit count -Value $value
    }
    Invoke-InventoryQuery 'CPU performance CIM' ('hardware.cpu_limit_percent','hardware.cpu_frequency_mhz') {
        $cpu = @(Get-InventoryCimRows Win32_PerfFormattedData_Counters_ProcessorInformation PercentPerformanceLimit,ProcessorFrequency -Filter "Name='_Total'" -Limit 1)
        $limit = $null
        $frequency = $null
        if ($cpu.Count) {
            if ($cpu[0].PercentPerformanceLimit -gt 0 -and $cpu[0].PercentPerformanceLimit -le 100) { $limit = $cpu[0].PercentPerformanceLimit }
            if ($cpu[0].ProcessorFrequency -gt 0) { $frequency = $cpu[0].ProcessorFrequency }
        }
        New-Observation -Id hardware.cpu_limit_percent -Source 'CPU performance CIM' -Unit percent -Value $limit
        New-Observation -Id hardware.cpu_frequency_mhz -Source 'CPU performance CIM' -Unit mhz -Value $frequency
    }

    # Only use existing local sensor providers. ACPI zones have separate semantics.
    $sensors = @{ 'CPU Package'='hardware.cpu_package_c'; 'GPU Core'='hardware.gpu_core_c' }
    $values = @{}
    $status = 'unsupported'
    foreach ($ns in 'root/LibreHardwareMonitor','root/OpenHardwareMonitor') {
        try {
            $rows = @(Get-InventoryCimRows Sensor Name,SensorType,Value -Filter "SensorType='Temperature'" -Namespace $ns -Limit 256)
            foreach ($row in $rows) {
                if ($row.SensorType -ne 'Temperature' -or $row.Name -notin $sensors.Keys -or
                    !($row.Value -gt 0 -and $row.Value -le 130)) { continue }
                if ($row.Value -gt $values[$row.Name]) { $values[$row.Name] = [math]::Round([double]$row.Value,1) }
            }
            if ($values.Count -eq $sensors.Count) { break }
        } catch {
            $failure = Get-InventoryErrorStatus $_
            if ($failure -eq 'denied' -or $status -eq 'unsupported') { $status = $failure }
        }
    }
    foreach ($label in $sensors.Keys) {
        if ($values.ContainsKey($label)) {
            New-Observation -Id $sensors[$label] -Source 'Temperature sensor' -Unit celsius -Value $values[$label]
        } else {
            New-Observation -Id $sensors[$label] -Source 'Temperature sensor' -Unit celsius -Status $status
        }
    }
}

function Read-InventoryPowerLine {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    [System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus
}

function Read-InventoryPowerPlan {
    $output = & (Join-Path ([Environment]::SystemDirectory) 'powercfg.exe') /getactivescheme 2>$null
    if ($LASTEXITCODE -ne 0) { throw [InvalidOperationException]::new('Power plan query failed.') }
    $output -join ' '
}

function Get-PowerEvidence {
    Invoke-InventoryQuery 'Windows power status' 'power.source' {
        $powerLine = Read-InventoryPowerLine
        if ($powerLine -eq 'Online') {
            New-Observation -Id 'power.source' -Source 'Windows power status' -Value 'ac' -Unit 'enum'
        } elseif ($powerLine -eq 'Offline') {
            New-Observation -Id 'power.source' -Source 'Windows power status' -Value 'battery' -Unit 'enum'
        } else {
            New-Observation -Id 'power.source' -Source 'Windows power status' -Status 'unsupported'
        }
    }

    Invoke-InventoryQuery 'Power plan' 'power.plan' {
        $output = Read-InventoryPowerPlan
        if ($output -notmatch '\A[^\r\n]*?[:\uFF1A]\s*([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})(?:\s|$)') {
            New-Observation -Id 'power.plan' -Source 'Power plan' -Status 'failed'
            return
        }
        $plan = switch ($Matches[1]) {
            '381b4222-f694-41f0-9685-ff5bb260df2e' { 'balanced' }
            '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' { 'high_performance' }
            'a1841308-3541-4fab-bc81-f71556f20b4a' { 'power_saver' }
            'e9a42b02-d5df-448d-aa00-03f14749eb61' { 'ultimate_performance' }
            default { 'other' }
        }
        New-Observation -Id 'power.plan' -Source 'Power plan' -Value $plan -Unit 'enum'
    }
    # Active plan GUIDs do not encode the power mode overlay.
    New-Observation -Id 'power.mode' -Source 'Power mode' -Status 'unsupported'

    Invoke-InventoryQuery 'ACPI thermal CIM' 'power.acpi_zone_max_c' {
        $zones = @(Get-InventoryCimRows MSAcpi_ThermalZoneTemperature CurrentTemperature -Namespace 'root/wmi' -Limit 64)
        $temperatures = @(foreach ($zone in $zones) {
            $celsius = $zone.CurrentTemperature / 10 - 273.15
            if ($celsius -ge -40 -and $celsius -le 150) { $celsius }
        })
        if ($temperatures.Count -gt 0) {
            $maximum = ($temperatures | Measure-Object -Maximum).Maximum
            New-Observation -Id 'power.acpi_zone_max_c' -Source 'ACPI thermal CIM' -Value ([math]::Round($maximum, 1)) -Unit 'celsius'
        } else {
            New-Observation -Id 'power.acpi_zone_max_c' -Source 'ACPI thermal CIM' -Status 'unsupported'
        }
    }
}

function Get-DesktopEvidence {
    Get-InventoryPreference 'desktop.animations' 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate'
    Get-InventoryPreference 'desktop.transparency' 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency'
    Get-InventoryPreference 'desktop.menu_delay_ms' 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' -Unit 'ms'
    Get-InventoryPreference 'desktop.hover_delay_ms' 'HKCU:\Control Panel\Mouse' 'MouseHoverTime' -Unit 'ms'
}
