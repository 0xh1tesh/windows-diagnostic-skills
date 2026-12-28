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
    Assert-InventoryRecord $rows['reliability.app_crashes'] observed 1 count
    Assert-InventoryRecord $rows['reliability.app_hangs'] observed 0 count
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

Write-Output "Inventory mock assertions passed ($($PSVersionTable.PSVersion))."
if ($Smoke) {
    $records = Read-InventoryRecords -IncludePower
    if (@($records.Values | Where-Object Status -eq 'observed').Count -eq 0) {
        throw 'Live inventory returned no observed values.'
    }
    Write-Output "Live inventory returned $($records.Count) observations and status records."
}
