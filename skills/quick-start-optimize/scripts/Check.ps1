#Requires -Version 5.1
# Internal, noninteractive adapter. The agent handles dialogue and approval in chat.
[CmdletBinding()]
param(
    [switch]$Options,
    [string]$Focus,
    [ValidateSet('Review','Guided','Full')][string]$Access='Guided',
    [switch]$Workload,
    [switch]$IncludeAppNames,
    [switch]$Run
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Guide.ps1"
. "$PSScriptRoot/Result.ps1"
if ($Options) {
    if ($PSBoundParameters.Count -ne 1) { throw 'Use -Options on its own.' }
    foreach ($choice in Get-QuickChoices) { "$($choice.id) | $($choice.goal) | $($choice.label) | $($choice.mode)" }
    return
}
if (!$Focus) { throw 'Choose a focus in chat before running the check.' }
$plan = Get-QuickPlan -Focus $Focus -Access $Access -Workload:$Workload -IncludeAppNames:$IncludeAppNames
if (!$Run) {
    'Preview only. Nothing collected.'
    Format-QuickPlan $plan
    return
}
if (![Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne 'Win32NT') {
    throw 'Collection requires a local 64-bit Windows PowerShell 5.1 or PowerShell 7 session on the intended PC.'
}
$core = Join-Path $PSScriptRoot '../../windows-pc-diagnostics/scripts'
if (!(Test-Path -LiteralPath "$core/Collect.ps1") -or !(Test-Path -LiteralPath "$core/Read-Report.ps1")) {
    throw 'Install the matching windows-pc-diagnostics folder beside quick-start-optimize. No check ran.'
}
$parameters = @{Mode=$plan.mode; Window=$plan.window; IncludeAppNames=$plan.names}
if ($plan.seconds) { $parameters.Seconds = $plan.seconds }
try {
    $report = & "$core/Collect.ps1" @parameters | & "$core/Read-Report.ps1" -IncludeAppNames:$plan.names | ConvertFrom-Json
    if (!$report -or $report.run.mode -ne $plan.mode -or $report.run.window -ne $plan.window -or
        $report.run.requestedSeconds -ne $plan.seconds -or $report.schemaVersion -ne 4) { throw 'Unexpected response' }
} catch {
    throw 'No valid matching report. Stop here and check the installed pair and Windows script policy. Worker exit may be unconfirmed.'
}
. "$core/Findings.ps1"
Format-QuickResult $plan $report
. "$PSScriptRoot/Offer.ps1"
Show-QuickOffer $plan $report
