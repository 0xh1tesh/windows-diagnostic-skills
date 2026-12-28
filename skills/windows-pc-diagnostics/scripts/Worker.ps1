# Internal entry point. Only fixed groups run, even if called directly.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Volume','Storage','Maintenance','Startup','Reliability','Device','Graphics','Power','Desktop','Load','Memory','Hardware')]
    [string]$Group,
    [ValidateRange(3,60)][int]$Seconds = 10,
    [int]$ParentId = 0,
    [switch]$IncludeAppNames
)
$ErrorActionPreference = 'Stop'
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot/Evidence.ps1"

try {
    $rows = @(if ($Group -in 'Load','Memory') {
        . "$PSScriptRoot/Sampling.ps1"
        Get-LoadEvidence -Seconds $Seconds -MemoryOnly:($Group -eq 'Memory') -ParentId $ParentId -IncludeAppNames:$IncludeAppNames
    } elseif ($Group -in 'Volume','Storage','Maintenance') {
        . "$PSScriptRoot/Probes.ps1"
        switch ($Group) {
            'Volume'      { Get-VolumeEvidence }
            'Storage'     { Get-StorageEvidence }
            'Maintenance' { Get-MaintenanceEvidence }
        }
    } else {
        . "$PSScriptRoot/Inventory.ps1"
        switch ($Group) {
            'Startup'     { Get-StartupEvidence }
            'Reliability' { Get-ReliabilityEvidence -IncludeAppNames:$IncludeAppNames }
            'Hardware'    { Get-HardwareEvidence }
            'Device'      { Get-DeviceEvidence }
            'Graphics'    { Get-GraphicsEvidence }
            'Power'       { Get-PowerEvidence }
            'Desktop'     { Get-DesktopEvidence }
        }
    })
    if ($rows.Count -eq 0) { throw 'No observations' }
    ConvertTo-Json -InputObject $rows -Depth 5 -Compress
} catch {
    $gap = New-Observation -Id $Group.ToLowerInvariant() -Source Worker -Status (Get-ProbeStatus $_)
    ConvertTo-Json -InputObject @($gap) -Compress
}
