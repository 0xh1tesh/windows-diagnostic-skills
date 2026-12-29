#Requires -Version 5.1
# Separate action entry point. Caller verifies the human's decision and target.
[CmdletBinding()]
param(
    [ValidateSet('MenuDelay','WindowMotion')][string]$Setting,
    [ValidateSet('Inspect','Apply','Undo')][string]$Operation='Inspect',
    [object]$Original,
    [switch]$Approved
)
$ErrorActionPreference = 'Stop'
if (!$Setting -or ![Environment]::Is64BitProcess -or [Environment]::OSVersion.Platform -ne 'Win32NT') {
    throw 'Choose a supported setting in 64-bit Windows PowerShell or PowerShell 7.'
}
$originalValue = 0
if ($Operation -eq 'Inspect') {
    if ($PSBoundParameters.ContainsKey('Approved') -or $PSBoundParameters.ContainsKey('Original')) {
        throw 'Inspect first, without approval or an original value.'
    }
} elseif (!$Approved -or !$PSBoundParameters.ContainsKey('Original')) {
    throw 'This exact action requires approval and the original value.'
} else {
    # Reject implicit numeric conversions (booleans and rounded fractions) before reading settings.
    if (($Original -isnot [int] -and $Original -isnot [long] -and $Original -isnot [string]) -or
        [string]$Original -cnotmatch '\A[1-9][0-9]{0,4}\z' -or [int]$Original -gt 65535) {
        throw 'The original value must be a whole integer between 1 and 65535.'
    }
    $originalValue = [int]$Original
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
$expected = if ($Operation -eq 'Apply') { $originalValue } else { $targetValue }
$desired = if ($Operation -eq 'Apply') { $targetValue } else { $originalValue }
if (!$valid -or $savedValue -ne $originalValue -or $activeValue -ne $expected) {
    throw 'The current or saved setting does not match the proposal. Nothing written. Inspect again.'
}
try {
    Set-ActivePreference $Setting $desired
    $afterValue = Get-ActivePreference $Setting
    $afterSaved = Get-SavedPreference $Setting
    if ($afterValue -ne $desired -or $afterSaved -ne $originalValue) { throw 'Readback mismatch' }
} catch {
    throw "$Operation for $Setting is unverified (original $originalValue, before $activeValue, requested $desired). Run Inspect for $Setting and do not retry blindly."
}
[pscustomobject]@{
    setting=$Setting; operation=$Operation; original=$originalValue; before=$activeValue
    after=$afterValue; saved=$afterSaved; verified=$true; scope='current_session'
    verifiedUtc=[DateTime]::UtcNow.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
}
