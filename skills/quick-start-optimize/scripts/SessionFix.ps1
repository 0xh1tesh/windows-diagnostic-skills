#Requires -Version 5.1
# Separate action entry point. Caller verifies the human's decision and target.
[CmdletBinding()]
param(
    [ValidateSet('MenuDelay','WindowMotion')][string]$Setting,
    [ValidateSet('Inspect','Apply','Undo')][string]$Operation='Inspect',
    [ValidateRange(1,65535)][int]$Original,
    [switch]$Approved
)
$ErrorActionPreference = 'Stop'
if (!$Setting -or ![Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne 'Win32NT') {
    throw 'Choose a supported setting in 64-bit Windows PowerShell or PowerShell 7.'
}
if ($Operation -eq 'Inspect') {
    if ($PSBoundParameters.ContainsKey('Approved') -or $PSBoundParameters.ContainsKey('Original')) {
        throw 'Inspect first, without approval or an original value.'
    }
} elseif (!$Approved -or !$PSBoundParameters.ContainsKey('Original')) {
    throw 'This exact action requires approval and the original value.'
}
try {
    . "$PSScriptRoot/Windows.ps1"
    $savedValue = Get-SavedPreference $Setting
    $activeValue = Get-ActivePreference $Setting
} catch {
    throw 'Unable to read this preference. No change attempted.'
}
$targetValue = if ($Setting -eq 'MenuDelay') { 200 } else { 0 }
$valid = if ($Setting -eq 'MenuDelay') { $savedValue -gt 200 -and $savedValue -le 65535 } else { $savedValue -eq 1 }
if ($Operation -eq 'Inspect') {
    [pscustomobject]@{
        setting=$Setting; original=$savedValue; active=$activeValue; target=$targetValue
        eligible=($valid -and $activeValue -eq $savedValue)
    }
    return
}
$expected = if ($Operation -eq 'Apply') { $Original } else { $targetValue }
$desired = if ($Operation -eq 'Apply') { $targetValue } else { $Original }
if (!$valid -or $savedValue -ne $Original -or $activeValue -ne $expected) {
    throw 'The current or saved setting does not match the proposal. Nothing written. Inspect again.'
}
try {
    Set-ActivePreference $Setting $desired
    $afterValue = Get-ActivePreference $Setting
    if ($afterValue -ne $desired -or (Get-SavedPreference $Setting) -ne $Original) { throw 'Readback mismatch' }
} catch {
    throw 'Change unverified. Inspect active and saved values before any retry or undo.'
}
[pscustomobject]@{
    setting=$Setting; operation=$Operation; original=$Original; before=$activeValue
    after=$afterValue; verified=$true; scope='current_session'
}
