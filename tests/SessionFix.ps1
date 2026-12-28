# The public entry sees fake native calls only. Never copy Windows.ps1 into this fixture.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$source = Join-Path $root 'skills/quick-start-optimize/scripts'
$scratch = Join-Path ([IO.Path]::GetTempPath()) ("Quick Start settings " + [guid]::NewGuid().ToString('N'))
$command = Join-Path $scratch 'SessionFix.ps1'
$provider = Join-Path $scratch 'Windows.ps1'
$script:checks=0
function Check($ok, $reason) {
    if (!$ok) { throw "Session action failed - $reason" }
    $script:checks++
}
function Denied([scriptblock]$operation,$reason) {
    $before = $sim.writes
    $caught = $false
    try { & $operation | Out-Null }
    catch { $caught = $_.Exception.Message -notmatch 'CANARY' }
    Check ($caught -and $sim.writes -eq $before) $reason
}
try {
    [void][IO.Directory]::CreateDirectory($scratch)
    Copy-Item -LiteralPath "$source/SessionFix.ps1" -Destination $command
    Set-Content -LiteralPath $provider -Encoding Ascii -Value @'
function Get-ActivePreference($Setting) {
    if ($sim.denied) { throw 'CANARY' }
    $sim.current
}
function Get-SavedPreference($Setting) { $sim.saved }
function Set-ActivePreference($Setting,$Value) {
    $sim.writes++
    if ($sim.fault) {throw 'CANARY'}
    if (!$sim.ignore) { $sim.current=$Value }
}
'@
    foreach ($setting in 'MenuDelay','WindowMotion') {
        $original = if ($setting -eq 'MenuDelay') {400} else {1}
        $target = if ($setting -eq 'MenuDelay') {200} else {0}
        $sim = @{current=$original;saved=$original;writes=0}
        $offer = & $command -Setting $setting
        Check ($offer.original -eq $original -and $offer.target -eq $target -and !$sim.writes -and $offer.eligible) 'preview only'
        Denied { & $command -Setting $setting -Operation Apply -Original $original } 'no authorization'
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved:$false } 'false approval'
        Denied { & $command -Setting $setting -Operation Apply -Approved } 'missing before value'
        Denied { & $command -Setting $setting -Operation Apply -Original 123 -Approved } 'wrong expected value'
        Denied { & $command -Setting $setting -Operation Undo -Original $original -Approved } 'no matching change'
        Denied { & $command -Setting Unknown -Operation Apply -Original $original -Approved } 'unsupported setting'
        Denied { & $command -Setting $setting -Operation Inspect -Approved } 'no preapproval'
        $sim.current=55
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'drift in active value'
        $sim.current=$original
        $sim.saved=55
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'drift in saved value'
        $sim.saved=$original
        $apply = & $command -Setting $setting -Operation Apply -Original $original -Approved
        Check ($sim.current -eq $target -and $sim.writes -eq 1 -and $apply.verified -and $apply.after -eq $target) 'one verified change'
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'stale replay'
        Denied { & $command -Setting $setting -Operation Undo -Original $original } 'undo also needs authority'
        $sim.current=33
        Denied { & $command -Setting $setting -Operation Undo -Original $original -Approved } 'outside drift before undo'
        $sim.current=$target
        $sim.saved=22
        Denied { & $command -Setting $setting -Operation Undo -Original $original -Approved } 'saved preference changed before undo'
        $sim.saved=$original
        $undo = & $command -Setting $setting -Operation Undo -Original $original -Approved
        Check ($sim.current -eq $original -and $sim.writes -eq 2 -and $undo.verified -and $undo.after -eq $original) 'verified undo'
        $sim.denied=$true
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'read failure'
        $sim.denied=$false
        foreach ($errorMode in 'ignore','fault') {
            $sim[$errorMode]=$true
            $failure=$false
            try { & $command -Setting $setting -Operation Apply -Original $original -Approved | Out-Null }
            catch { $failure=$_.Exception.Message -match 'unverified' -and $_.Exception.Message -notmatch 'CANARY' }
            Check $failure "never claim success after $errorMode"
            $sim[$errorMode]=$false
        }
        $sim.saved=$target
        $sim.current=$target
        Check (!(& $command -Setting $setting).eligible) 'no change needed'
        Denied { & $command -Setting $setting -Operation Apply -Original $target -Approved } 'no redundant write'
    }
} finally {
    foreach ($item in $command,$provider) {
        if (Test-Path -LiteralPath $item) { Remove-Item -LiteralPath $item }
    }
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch }
}
Write-Output "Session actions passed $script:checks simulated checks ($($PSVersionTable.PSVersion))."
