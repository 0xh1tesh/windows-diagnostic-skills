function Test-AppLabel($Label) {
    $Label -is [string] -and $Label -cmatch '\A[A-Za-z0-9][A-Za-z0-9_. +()-]{0,63}\z'
}

# The public record shape is identical for built-in providers and isolated workers.
function New-Observation {
    param(
        [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9_.]{0,63}$')][string]$Id,
        [Parameter(Mandatory)][string]$Source,
        [object]$Value,
        [string]$Unit = 'state',
        [ValidateSet('observed','unsupported','denied','timed_out','failed','skipped')]
        [string]$Status = 'observed'
    )
    if ($Status -eq 'observed' -and $null -eq $Value) { $Status = 'unsupported' }
    if ($Status -ne 'observed') { $Value = $null }
    [pscustomobject][ordered]@{
        id = $Id
        source = $Source
        status = $Status
        atUtc = [datetime]::UtcNow.ToString('o')
        unit = $Unit
        value = $Value
    }
}

function Get-ProbeStatus($Failure) {
    if ($Failure.Exception -is [UnauthorizedAccessException] -or
        $Failure.CategoryInfo.Category -in 'PermissionDenied','SecurityError' -or
        $Failure.Exception.StatusCode -eq 'AccessDenied' -or
        $Failure.Exception.HResult -eq -2147024891) { return 'denied' }
    if ($Failure.Exception -is [TimeoutException]) { return 'timed_out' }
    if ($Failure.Exception.StatusCode -in 'InvalidClass','InvalidNamespace','NotSupported' -or
        $Failure.CategoryInfo.Category -eq 'ObjectNotFound') { return 'unsupported' }
    return 'failed'
}
