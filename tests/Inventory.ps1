[CmdletBinding()]
param([switch]$Smoke)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path (Split-Path $PSScriptRoot) 'skills/windows-pc-diagnostics/scripts/Inventory.ps1')

function New-Observation {
    param([string]$Id, [string]$Source, $Value, [string]$Unit, [string]$Status = 'observed')
    [pscustomobject]@{ Id = $Id; Source = $Source; Value = $Value; Unit = $Unit; Status = $Status }
}

function Assert-InventoryRecord {
    param($Observation, [string]$Status, $Value, [string]$Unit)
    if ($null -eq $Observation -or $Observation.Status -ne $Status -or
        ($Status -eq 'observed' -and ($Observation.Value -cne $Value -or $Observation.Unit -cne $Unit))) {
        throw "Unexpected observation: $($Observation | ConvertTo-Json -Compress)"
    }
}

function Read-InventoryRecords {
    param([switch]$IncludePower)

    $records = @{}
    $rows = @(Get-StartupEvidence; Get-ReliabilityEvidence; Get-DeviceEvidence; Get-GraphicsEvidence; Get-DesktopEvidence)
    if ($IncludePower) { $rows += @(Get-PowerEvidence) }
    foreach ($row in $rows) {
        if ($row.Id -cnotmatch '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$' -or $records.ContainsKey($row.Id)) {
            throw 'Invalid or duplicate observation ID.'
        }
        if (($row | ConvertTo-Json -Depth 6 -Compress) -match 'CANARY|PrivatePath' -or
            $row.Source -cnotmatch '^[A-Za-z ]+$') {
            throw 'Provider data leaked into the output.'
        }
        if ($row.Status -eq 'observed') {
            $valid = switch ($row.Unit) {
                'apps' { $row.Value -is [array] -and !@($row.Value | Where-Object { $null -ne $_.name }).Count }
                'enum' { $row.Value -cin @('ac', 'battery', 'balanced', 'high_performance', 'power_saver', 'ultimate_performance', 'other') }
                'bool' { $row.Value -is [bool] }
                { $_ -in @('count', 'ms', 'seconds', 'code', 'bytes', 'mt_s', 'hz', 'percent', 'celsius') } {
                    $row.Value -is [ValueType] -and $row.Value -isnot [bool] -and
                    -not [double]::IsNaN($row.Value) -and -not [double]::IsInfinity($row.Value)
                }
                default { $false }
            }
            if (-not $valid) { throw "Invalid scalar: $($row.Id)" }
        } elseif ($row.Status -notin @('unsupported', 'denied', 'failed', 'skipped') -or $null -ne $row.Value) {
            throw "Invalid unavailable observation: $($row.Id)"
        }
        $records[$row.Id] = $row
    }
    $records
}

& {
    function Get-CimInstance {
        [CmdletBinding()]
        param($ClassName, $Namespace, $Property, $OperationTimeoutSec, $Filter)
        if ($OperationTimeoutSec -ne 3 -or $Namespace -notin @('root/cimv2', 'root/wmi')) {
            throw 'Unbounded or unexpected CIM query.'
        }
        switch ($ClassName) {
            'Win32_StartupCommand' {
                [pscustomobject]@{ Command = 'C:\PrivatePath\CANARY'; User = 'CANARY' }
            }
            'Win32_Service' {
                [pscustomobject]@{ Name = 'Spooler'; State = 'Running'; StartMode = 'Auto' }
                [pscustomobject]@{ Name = 'CANARY'; State = 'Stopped'; StartMode = 'Auto' }
                [pscustomobject]@{ Name = 'CANARY'; State = 'Stopped'; StartMode = 'Manual' }
            }
            'Win32_ComputerSystem' { [pscustomobject]@{ HypervisorPresent = $true } }
            'Win32_OperatingSystem' { [pscustomobject]@{ LastBootUpTime = (Get-Date).AddMinutes(-10) } }
            'Win32_PnPEntity' {
                if ($Filter -cne 'Present = TRUE AND ConfigManagerErrorCode > 0') { throw 'Unexpected device filter.' }
                [pscustomobject]@{ ConfigManagerErrorCode = [uint32]43; Name = 'CANARY'; DeviceID = 'CANARY' }
            }
            'Win32_Processor' {
                [pscustomobject]@{ NumberOfCores = 4; NumberOfLogicalProcessors = 8 }
                [pscustomobject]@{ NumberOfCores = 4; NumberOfLogicalProcessors = 8 }
            }
            'Win32_PhysicalMemory' {
                [pscustomobject]@{ Capacity = 8GB; ConfiguredClockSpeed = 3200; SerialNumber = 'CANARY' }
                [pscustomobject]@{ Capacity = 8GB; ConfiguredClockSpeed = 3000; SerialNumber = 'CANARY' }
            }
            'Win32_VideoController' {
                [pscustomobject]@{ Name = 'CANARY'; CurrentRefreshRate = 120 }
                [pscustomobject]@{ Name = 'CANARY'; CurrentRefreshRate = 0 }
            }
            'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine' {
                [pscustomobject]@{ Name = 'CANARY_engtype_3D'; UtilizationPercentage = 12 }
                [pscustomobject]@{ Name = 'CANARY_engtype_3D'; UtilizationPercentage = 88 }
                [pscustomobject]@{ Name = 'CANARY_engtype_Copy'; UtilizationPercentage = 0 }
            }
            'Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory' {
                [pscustomobject]@{ DedicatedUsage = 2GB; SharedUsage = 1GB }
                [pscustomobject]@{ DedicatedUsage = 0; SharedUsage = 1GB }
            }
            'MSAcpi_ThermalZoneTemperature' {
                [pscustomobject]@{ CurrentTemperature = 0 }
                [pscustomobject]@{ CurrentTemperature = 3232 }
            }
            default { throw 'Unexpected CIM provider.' }
        }
    }

    function Get-WinEvent {
        [CmdletBinding()]
        param($ListLog, $FilterHashtable, $MaxEvents)
        if ($ListLog -eq 'Microsoft-Windows-Diagnostics-Performance/Operational') {
            [pscustomobject]@{ IsEnabled = $true }
            return
        }
        if ($FilterHashtable.ProviderName -eq 'Microsoft-Windows-Diagnostics-Performance') {
            if ($FilterHashtable.Id -ne 100 -or $MaxEvents -ne 8 -or
                $FilterHashtable.StartTime -lt (Get-Date).AddDays(-31)) { throw 'Unexpected boot query.' }
            foreach ($duration in @('13000', '9500', 'CANARY')) {
                $event = [pscustomobject]@{ Payload = "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>$duration</Data><Data Name='User'>CANARY</Data></EventData></Event>" }
                $event | Add-Member -MemberType ScriptMethod -Name ToXml -Value { $this.Payload }
                $event
            }
            return
        }
        if ($MaxEvents -ne 128 -or $FilterHashtable.StartTime -lt (Get-Date).AddDays(-8)) { throw 'Unbounded event query.' }
        $eventTime = $FilterHashtable.StartTime.AddDays(7).AddSeconds(-30)
        switch ($FilterHashtable.ProviderName) {
            'Application Error' {
                if ($FilterHashtable.LogName -ne 'Application' -or $FilterHashtable.Id -ne 1000) { throw 'Unexpected crash query.' }
                [pscustomobject]@{ TimeCreated = $eventTime; Message = 'CANARY' }
            }
            'Display' {
                if ($FilterHashtable.LogName -ne 'System' -or $FilterHashtable.Id -ne 4101) { throw 'Unexpected display reset query.' }
                1..128 | ForEach-Object { [pscustomobject]@{ TimeCreated = $eventTime; Message = 'CANARY' } }
            }
            'disk' {
                if (7 -in $FilterHashtable.Id) { [pscustomobject]@{ TimeCreated = $eventTime; Message = 'CANARY' } }
            }
            'Microsoft-Windows-Ntfs' {
                # ID 98 can report a healthy volume at informational level.
                $records = @(
                    [pscustomobject]@{ Id = 98; Level = 4; TimeCreated = $eventTime.AddSeconds(10); Message = 'CANARY' }
                    [pscustomobject]@{ Id = 55; Level = 2; TimeCreated = $eventTime; Message = 'CANARY' }
                )
                $records | Where-Object {
                    $_.Id -in $FilterHashtable.Id -and
                    (-not $FilterHashtable.ContainsKey('Level') -or $_.Level -in $FilterHashtable.Level)
                }
            }
            'Microsoft-Windows-WHEA-Logger' {
                throw [Exception]::new('CANARY', [UnauthorizedAccessException]::new('CANARY'))
            }
            default {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [Exception]::new('CANARY'), 'NoMatchingEventsFound,Microsoft.PowerShell.Commands.GetWinEventCommand',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound, $null)
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
        }
    }

    function Get-ItemPropertyValue {
        [CmdletBinding()]
        param($LiteralPath, $Name)
        switch ($Name) {
            'AutoGameModeEnabled' { 1 }
            'UseNexusForGameBarEnabled' { 0 }
            'AppCaptureEnabled' { 1 }
            'HwSchMode' { throw [UnauthorizedAccessException]::new('CANARY') }
            'MinAnimate' { '1' }
            'EnableTransparency' { throw [InvalidOperationException]::new('CANARY') }
            'MenuShowDelay' { 'C:\PrivatePath\CANARY' }
            'MouseHoverTime' { '400' }
            default { throw 'Unexpected preference.' }
        }
    }

    function Read-InventoryPowerLine { 'Offline' }
    function Read-InventoryPowerPlan { 'CANARY: 381b4222-f694-41f0-9685-ff5bb260df2e (CANARY)' }

    $rows = Read-InventoryRecords -IncludePower
    Assert-InventoryRecord $rows['startup.registered_commands'] observed 1 count
    Assert-InventoryRecord $rows['startup.services_auto_stopped'] observed 1 count
    Assert-InventoryRecord $rows['startup.spooler_running'] observed $true bool
    Assert-InventoryRecord $rows['startup.boot_samples'] observed 2 count
    Assert-InventoryRecord $rows['startup.latest_boot_ms'] observed 13000 ms
    Assert-InventoryRecord $rows['startup.median_boot_ms'] observed 11250 ms
    Assert-InventoryRecord $rows['startup.latest_main_path_ms'] unsupported
    Assert-InventoryRecord $rows['startup.latest_post_boot_ms'] unsupported
    Assert-InventoryRecord $rows['reliability.app_crashes'] observed 1 count
    Assert-InventoryRecord $rows['reliability.crashes_unattributed'] observed 1 count
    Assert-InventoryRecord $rows['reliability.app_hangs'] observed 0 count
    Assert-InventoryRecord $rows['reliability.hangs_unattributed'] observed 0 count
    if ($rows['reliability.hang_groups'].Status -ne 'observed' -or $rows['reliability.hang_groups'].Unit -cne 'apps' -or
        $rows['reliability.hang_groups'].Value -isnot [array] -or $rows['reliability.hang_groups'].Value.Count -ne 0) {
        throw 'Expected empty hang groups.'
    }
    Assert-InventoryRecord $rows['reliability.display_resets'] observed 128 count
    Assert-InventoryRecord $rows['reliability.display_resets_last_age_seconds'] observed 30 seconds
    Assert-InventoryRecord $rows['reliability.disk_bad_blocks'] observed 1 count
    Assert-InventoryRecord $rows['reliability.disk_io_warnings'] observed 0 count
    Assert-InventoryRecord $rows['reliability.ntfs_errors'] observed 1 count
    Assert-InventoryRecord $rows['reliability.ntfs_errors_last_age_seconds'] observed 30 seconds
    Assert-InventoryRecord $rows['reliability.whea_errors'] denied
    if ($rows.ContainsKey('reliability.app_hangs_last_age_seconds')) { throw 'A zero count has no event age.' }
    Assert-InventoryRecord $rows['device.problem_code'] observed 43 code
    Assert-InventoryRecord $rows['device.cpu_logical_processors'] observed 16 count
    Assert-InventoryRecord $rows['device.ram_capacity_bytes'] observed 16GB bytes
    Assert-InventoryRecord $rows['device.ram_configured_min'] observed 3000 mt_s
    Assert-InventoryRecord $rows['device.ram_configured_max'] observed 3200 mt_s
    Assert-InventoryRecord $rows['graphics.adapters'] observed 2 count
    Assert-InventoryRecord $rows['graphics.current_refresh_hz'] observed 120 hz
    Assert-InventoryRecord $rows['graphics.peak_3d_percent'] observed 88 percent
    Assert-InventoryRecord $rows['graphics.peak_copy_percent'] observed 0 percent
    Assert-InventoryRecord $rows['graphics.peak_video_decode_percent'] unsupported
    Assert-InventoryRecord $rows['graphics.dedicated_usage_bytes'] observed 2GB bytes
    Assert-InventoryRecord $rows['graphics.shared_usage_bytes'] observed 2GB bytes
    Assert-InventoryRecord $rows['graphics.game_mode_preference'] observed $true bool
    Assert-InventoryRecord $rows['graphics.capture_preference'] observed $true bool
    Assert-InventoryRecord $rows['graphics.controller_shortcut'] observed $false bool
    Assert-InventoryRecord $rows['graphics.hags_preference'] denied
    Assert-InventoryRecord $rows['desktop.animations'] observed $true bool
    Assert-InventoryRecord $rows['desktop.transparency'] failed
    Assert-InventoryRecord $rows['desktop.menu_delay_ms'] unsupported
    Assert-InventoryRecord $rows['desktop.hover_delay_ms'] observed 400 ms

    Assert-InventoryRecord $rows['power.source'] observed battery enum
    Assert-InventoryRecord $rows['power.plan'] observed balanced enum
    Assert-InventoryRecord $rows['power.acpi_zone_max_c'] observed 50.1 celsius
    Assert-InventoryRecord $rows['power.mode'] unsupported
}

& {
    function Test-AppLabel {
        param($Value)
        $Value -is [string] -and $Value -cmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,63}\z' -and $Value -notmatch '\.\.'
    }

    function New-MockEvent {
        param([string]$Xml, $TimeCreated)
        $event = [pscustomobject]@{ Payload = $Xml; TimeCreated = $TimeCreated }
        $event | Add-Member -MemberType ScriptMethod -Name ToXml -Value { $this.Payload }
        $event
    }

    function Get-CimInstance {
        [CmdletBinding()]
        param($ClassName, $Namespace, $Property, $OperationTimeoutSec, $Filter)
        if ($ClassName -eq 'Win32_OperatingSystem') {
            [pscustomobject]@{ LastBootUpTime = (Get-Date).AddMinutes(-10) }
            return
        }
        throw 'Unexpected CIM provider.'
    }

    $hangMode = 'data'
    function Get-WinEvent {
        [CmdletBinding()]
        param($FilterHashtable, $MaxEvents)
        if ($MaxEvents -ne 128 -or $FilterHashtable.StartTime -lt (Get-Date).AddDays(-8)) { throw 'Unbounded event query.' }
        $base = Get-Date
        switch ($FilterHashtable.ProviderName) {
            'Application Error' {
                if ($FilterHashtable.LogName -ne 'Application' -or $FilterHashtable.Id -ne 1000) { throw 'Unexpected crash query.' }
                @(
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>crash_a.exe</Data><Data Name='Message'>CANARY PrivatePath</Data></EventData></Event>" $base.AddSeconds(-40))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='ApplicationName'>crash_a.exe</Data></EventData></Event>" $base.AddSeconds(-10))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>C:\PrivatePath\CANARY.exe</Data></EventData></Event>" $base.AddSeconds(-20))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='Other'>CANARY</Data></EventData></Event>" $base.AddSeconds(-25))
                )
            }
            'Application Hang' {
                if ($FilterHashtable.LogName -ne 'Application' -or $FilterHashtable.Id -ne 1002) { throw 'Unexpected hang query.' }
                if ($hangMode -eq 'denied') {
                    throw [Exception]::new('CANARY', [UnauthorizedAccessException]::new('CANARY'))
                }
                @(
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang4.exe</Data><Data Name='Message'>CANARY PrivatePath</Data></EventData></Event>" $base.AddSeconds(-10))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang1.exe</Data></EventData></Event>" $base.AddSeconds(-50))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang1.exe</Data></EventData></Event>" $base.AddSeconds(-15))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang1.exe</Data></EventData></Event>" $base.AddSeconds(-30))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang2.exe</Data></EventData></Event>" $base.AddSeconds(-40))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang2.exe</Data></EventData></Event>" $base.AddSeconds(-60))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang3.exe</Data></EventData></Event>" $base.AddSeconds(-20))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang3.exe</Data></EventData></Event>" $base.AddSeconds(-55))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang5.exe</Data></EventData></Event>" $base.AddSeconds(-20))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang6.exe</Data></EventData></Event>" $base.AddSeconds(-30))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>hang7.exe</Data></EventData></Event>" $base.AddSeconds(-40))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>C:\PrivatePath\CANARY.exe</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>../CANARY.exe</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>CANARY_noext</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='ApplicationName'>wrongfield.exe</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>bad name.exe</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'></Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='Other'>CANARY</Data></EventData></Event>" $base.AddSeconds(-12))
                    (New-MockEvent "<Event" $base.AddSeconds(-12))
                )
            }
            default {
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    [Exception]::new('CANARY'), 'NoMatchingEventsFound,Microsoft.PowerShell.Commands.GetWinEventCommand',
                    [System.Management.Automation.ErrorCategory]::ObjectNotFound, $null)
                $PSCmdlet.ThrowTerminatingError($errorRecord)
            }
        }
    }

    function Read-ReliabilityMap {
        param([switch]$IncludeAppNames)
        $map = @{}
        foreach ($row in @(Get-ReliabilityEvidence -IncludeAppNames:$IncludeAppNames)) {
            if ($map.ContainsKey($row.Id)) { throw "Duplicate observation ID: $($row.Id)" }
            $map[$row.Id] = $row
        }
        $map
    }

    $anon = Read-ReliabilityMap
    if (($anon.Values | ConvertTo-Json -Depth 6 -Compress) -match 'CANARY|PrivatePath|hang[0-9]\.exe|crash_a\.exe|wrongfield\.exe') {
        throw 'App names or event data leaked in default anonymous mode.'
    }
    Assert-InventoryRecord $anon['reliability.app_crashes'] observed 4 count
    Assert-InventoryRecord $anon['reliability.crashes_unattributed'] observed 2 count
    Assert-InventoryRecord $anon['reliability.app_hangs'] observed 19 count
    Assert-InventoryRecord $anon['reliability.hangs_unattributed'] observed 8 count
    if ($anon['reliability.app_hangs_last_age_seconds'].Status -ne 'observed' -or
        $anon['reliability.app_hangs_last_age_seconds'].Unit -cne 'seconds' -or
        $anon['reliability.app_hangs_last_age_seconds'].Value -lt 9 -or
        $anon['reliability.app_hangs_last_age_seconds'].Value -gt 20) {
        throw 'Unexpected hang last age.'
    }

    $anonCrashGroups = $anon['reliability.crash_groups']
    if ($anonCrashGroups.Status -ne 'observed' -or $anonCrashGroups.Unit -cne 'apps' -or
        $anonCrashGroups.Value.Count -ne 1 -or $null -ne $anonCrashGroups.Value[0].name -or
        $anonCrashGroups.Value[0].crashes -ne 2 -or
        $anonCrashGroups.Value[0].lastAgeSeconds -lt 9 -or $anonCrashGroups.Value[0].lastAgeSeconds -gt 20) {
        throw 'Unexpected anonymous crash groups.'
    }
    if ((@($anonCrashGroups.Value[0].PSObject.Properties | ForEach-Object { $_.Name }) -join ',') -cne 'name,crashes,lastAgeSeconds') {
        throw 'Unexpected crash group schema.'
    }

    $anonHangGroups = $anon['reliability.hang_groups']
    if ($anonHangGroups.Status -ne 'observed' -or $anonHangGroups.Unit -cne 'apps' -or $anonHangGroups.Value.Count -ne 5) {
        throw 'Expected top-5 capped hang groups.'
    }
    foreach ($item in $anonHangGroups.Value) {
        if ($null -ne $item.name -or
            (@($item.PSObject.Properties | ForEach-Object { $_.Name }) -join ',') -cne 'name,hangs,lastAgeSeconds') {
            throw 'Unexpected anonymous hang group entry.'
        }
    }
    if ((@($anonHangGroups.Value | ForEach-Object { $_.hangs }) -join ',') -cne '3,2,2,1,1' -or
        $anonHangGroups.Value[1].lastAgeSeconds -ge $anonHangGroups.Value[2].lastAgeSeconds -or
        $anonHangGroups.Value[3].lastAgeSeconds -ge $anonHangGroups.Value[4].lastAgeSeconds) {
        throw 'Unexpected hang group ordering.'
    }

    $named = Read-ReliabilityMap -IncludeAppNames
    if (($named.Values | ConvertTo-Json -Depth 6 -Compress) -match 'CANARY|PrivatePath|wrongfield\.exe') {
        throw 'Malformed or raw event data leaked with -IncludeAppNames.'
    }
    if ($named['reliability.crash_groups'].Value[0].name -cne 'crash_a.exe') {
        throw 'Expected opted-in crash app name.'
    }
    if ((@($named['reliability.hang_groups'].Value | ForEach-Object { $_.name }) -join ',') -cne 'hang1.exe,hang3.exe,hang2.exe,hang4.exe,hang5.exe') {
        throw 'Unexpected opted-in hang group names or order.'
    }

    $hangMode = 'denied'
    $denied = Read-ReliabilityMap
    Assert-InventoryRecord $denied['reliability.app_hangs'] denied
    Assert-InventoryRecord $denied['reliability.hang_groups'] denied
    Assert-InventoryRecord $denied['reliability.hangs_unattributed'] denied

    $fixedNow = [datetime]'2026-12-29T00:00:00Z'
    $direct = @(Get-CrashAttribution @(
        (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='AppName'>nulltime.exe</Data></EventData></Event>" $null)
        (New-MockEvent "<Event xmlns='urn:mock'><EventData><Data Name='ApplicationName'>timed.exe</Data></EventData></Event>" $fixedNow.AddSeconds(-25))
    ) $fixedNow -IncludeAppNames)
    if ($direct[0].Value.Count -ne 2 -or
        $direct[0].Value[0].name -cne 'nulltime.exe' -or $null -ne $direct[0].Value[0].lastAgeSeconds -or
        $direct[0].Value[1].name -cne 'timed.exe' -or $direct[0].Value[1].lastAgeSeconds -ne 25 -or
        $direct[1].Value -ne 0) {
        throw 'Unexpected direct Get-CrashAttribution result.'
    }
}

& {
    function New-BootEvent {
        param([string]$Xml)
        $event = [pscustomobject]@{ Payload = $Xml }
        $event | Add-Member -MemberType ScriptMethod -Name ToXml -Value { $this.Payload }
        $event
    }

    function Get-CimInstance {
        [CmdletBinding()]
        param($ClassName, $Namespace, $Property, $OperationTimeoutSec, $Filter)
        switch ($ClassName) {
            'Win32_StartupCommand' { [pscustomobject]@{ User = 'CANARY' } }
            'Win32_Service' { [pscustomobject]@{ Name = 'Spooler'; State = 'Running'; StartMode = 'Auto' } }
            'Win32_ComputerSystem' { [pscustomobject]@{ HypervisorPresent = $false } }
            default { throw 'Unexpected CIM provider.' }
        }
    }

    $bootEnabled = $true
    $bootPayloads = @()
    function Get-WinEvent {
        [CmdletBinding()]
        param($ListLog, $FilterHashtable, $MaxEvents)
        if ($ListLog -eq 'Microsoft-Windows-Diagnostics-Performance/Operational') {
            [pscustomobject]@{ IsEnabled = $bootEnabled }
            return
        }
        if ($FilterHashtable.ProviderName -eq 'Microsoft-Windows-Diagnostics-Performance' -and
            $FilterHashtable.Id -eq 100 -and $MaxEvents -eq 8) {
            foreach ($xml in $bootPayloads) { New-BootEvent $xml }
            return
        }
        throw 'Unexpected boot event query.'
    }

    function Read-StartupMap {
        $map = @{}
        foreach ($row in @(Get-StartupEvidence)) {
            if ($map.ContainsKey($row.Id)) { throw "Duplicate observation ID: $($row.Id)" }
            if (($row | ConvertTo-Json -Depth 6 -Compress) -match 'CANARY|PrivatePath') {
                throw 'Boot event data leaked into output.'
            }
            $map[$row.Id] = $row
        }
        $map
    }

    # Skip invalid latest Event 100 and extract phases from the same latest valid Event 100.
    $bootPayloads = @(
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>CANARY</Data><Data Name='MainPathBootTime'>1111</Data><Data Name='BootPostBootTime'>2222</Data></EventData></Event>"
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>13000</Data><Data Name='MainPathBootTime'>8000</Data><Data Name='BootPostBootTime'>5000</Data></EventData></Event>"
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>9500</Data><Data Name='MainPathBootTime'>6000</Data><Data Name='BootPostBootTime'>3500</Data></EventData></Event>"
    )
    $s = Read-StartupMap
    Assert-InventoryRecord $s['startup.boot_samples'] observed 2 count
    Assert-InventoryRecord $s['startup.latest_boot_ms'] observed 13000 ms
    Assert-InventoryRecord $s['startup.median_boot_ms'] observed 11250 ms
    Assert-InventoryRecord $s['startup.latest_main_path_ms'] observed 8000 ms
    Assert-InventoryRecord $s['startup.latest_post_boot_ms'] observed 5000 ms
    if ($s['startup.latest_main_path_ms'].Source -cne 'Boot event log' -or
        $s['startup.latest_post_boot_ms'].Source -cne 'Boot event log') {
        throw 'Unexpected boot phase source.'
    }

    # Do not borrow a missing phase from an older valid Event 100.
    $bootPayloads = @(
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>13000</Data><Data Name='MainPathBootTime'>8000</Data></EventData></Event>"
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>9500</Data><Data Name='MainPathBootTime'>6000</Data><Data Name='BootPostBootTime'>3500</Data></EventData></Event>"
    )
    $s = Read-StartupMap
    Assert-InventoryRecord $s['startup.latest_boot_ms'] observed 13000 ms
    Assert-InventoryRecord $s['startup.latest_main_path_ms'] observed 8000 ms
    Assert-InventoryRecord $s['startup.latest_post_boot_ms'] unsupported

    # Oversized, overflow, zero, negative, non-numeric, and whitespace phases are unsupported.
    foreach ($pair in @(
        @('13001', '9999999999'),
        @('0', '-10'),
        @('CANARY', '  ')
    )) {
        $bootPayloads = @(
            "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>13000</Data><Data Name='MainPathBootTime'>$($pair[0])</Data><Data Name='BootPostBootTime'>$($pair[1])</Data></EventData></Event>"
        )
        $s = Read-StartupMap
        Assert-InventoryRecord $s['startup.latest_boot_ms'] observed 13000 ms
        Assert-InventoryRecord $s['startup.latest_main_path_ms'] unsupported
        Assert-InventoryRecord $s['startup.latest_post_boot_ms'] unsupported
    }

    # No valid Event 100 leaves all durations unsupported.
    $bootPayloads = @(
        "<Event xmlns='urn:mock'><EventData><Data Name='BootTime'>0</Data><Data Name='MainPathBootTime'>5000</Data><Data Name='BootPostBootTime'>3000</Data></EventData></Event>"
    )
    $s = Read-StartupMap
    Assert-InventoryRecord $s['startup.boot_samples'] observed 0 count
    Assert-InventoryRecord $s['startup.latest_boot_ms'] unsupported
    Assert-InventoryRecord $s['startup.median_boot_ms'] unsupported
    Assert-InventoryRecord $s['startup.latest_main_path_ms'] unsupported
    Assert-InventoryRecord $s['startup.latest_post_boot_ms'] unsupported

    # Disabled boot log leaves all five boot observations unsupported.
    $bootEnabled = $false
    $s = Read-StartupMap
    foreach ($id in 'startup.boot_samples', 'startup.latest_boot_ms', 'startup.median_boot_ms',
        'startup.latest_main_path_ms', 'startup.latest_post_boot_ms') {
        Assert-InventoryRecord $s[$id] unsupported
    }
}

Write-Output "Inventory mock assertions passed ($($PSVersionTable.PSVersion))."
if ($Smoke) {
    $records = Read-InventoryRecords -IncludePower
    if (@($records.Values | Where-Object Status -eq 'observed').Count -eq 0) {
        throw 'Live inventory returned no observed values.'
    }
    Write-Output "Live inventory returned $($records.Count) observations and status records."
}
