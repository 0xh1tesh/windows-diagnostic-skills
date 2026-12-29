# The public entry sees fake native calls only. Never copy Windows.ps1 into this fixture.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$source = Join-Path $root 'skills/quick-start-optimize/scripts'
$scratch = Join-Path ([IO.Path]::GetTempPath()) ("Quick Start settings " + [guid]::NewGuid().ToString('N'))
$command = Join-Path $scratch 'SessionFix.ps1'
$provider = Join-Path $scratch 'Windows.ps1'
$offerScript = Join-Path $scratch 'Offer.ps1'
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
    Copy-Item -LiteralPath "$source/Offer.ps1" -Destination $offerScript
    . $offerScript
    Set-Content -LiteralPath $provider -Encoding Ascii -Value @'
function Get-ActivePreference($Setting) {
    $sim.reads++
    if ($sim.denied) { throw 'CANARY' }
    if ($sim.postDenied -and $sim.writes) { throw 'CANARY' }
    $sim.current
}
function Get-SavedPreference($Setting) { $sim.saved }
function Set-ActivePreference($Setting,$Value) {
    $sim.writes++
    if ($sim.fault) {throw 'CANARY'}
    if (!$sim.ignore) { $sim.current=$Value }
    if ($sim.postDrift) { $sim.saved=99 }
}
'@
    foreach ($setting in 'MenuDelay','WindowMotion') {
        $original = if ($setting -eq 'MenuDelay') {400} else {1}
        $target = if ($setting -eq 'MenuDelay') {200} else {0}
        $sim = @{current=$original;saved=$original;writes=0;reads=0}
        $offer = & $command -Setting $setting
        Check ($offer.original -eq $original -and $offer.target -eq $target -and !$sim.writes -and $offer.eligible) 'preview only'
        Denied { & $command -Setting $setting -Operation Apply -Original $original } 'no authorization'
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved:$false } 'false approval'
        Denied { & $command -Setting $setting -Operation Apply -Approved } 'missing before value'
        Denied { & $command -Setting $setting -Operation Apply -Original 123 -Approved } 'wrong expected value'
        Denied { & $command -Setting $setting -Operation Apply -Original ($original + 0.2) -Approved } 'fractional proposal must not silently round'
        Denied { & $command -Setting $setting -Operation Apply -Original $true -Approved } 'boolean is not a receipt value'
        Denied { & $command -Setting $setting -Operation Undo -Original $original -Approved } 'no matching change'
        Denied { & $command -Setting Unknown -Operation Apply -Original $original -Approved } 'unsupported setting'
        Denied { & $command -Setting $setting -Operation Inspect -Approved } 'no preapproval'
        $sim.current=55
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'drift in active value'
        $sim.current=$original
        $sim.saved=55
        Denied { & $command -Setting $setting -Operation Apply -Original $original -Approved } 'drift in saved value'
        $sim.saved=$original
        $apply = & $command -Setting $setting -Operation Apply -Original "$original" -Approved
        Check ($sim.current -eq $target -and $sim.writes -eq 1 -and $apply.verified -and $apply.after -eq $target) 'one verified change'
        Check ($apply.before -eq $original -and $apply.original -is [int] -and $apply.saved -eq $original -and
            $apply.scope -eq 'current_session' -and $apply.verifiedUtc -match 'T\d\d:\d\d:\d\d.*Z$') 'verified receipt for this session'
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
        Check ($undo.before -eq $target -and $undo.operation -eq 'Undo' -and $undo.saved -eq $original -and
            $undo.verifiedUtc -match 'Z$') 'undo has its own receipt'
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

        foreach ($operation in 'Apply','Undo') {
            foreach ($fault in 'postDenied','postDrift') {
                $before = if ($operation -eq 'Apply') {$original} else {$target}
                $requested = if ($operation -eq 'Apply') {$target} else {$original}
                $sim = @{current=$before;saved=$original;writes=0;reads=0}
                $sim[$fault]=$true
                $failure = ''
                try { & $command -Setting $setting -Operation $operation -Original $original -Approved | Out-Null }
                catch { $failure=$_.Exception.Message }
                Check ($sim.writes -eq 1 -and $sim.current -eq $requested -and $failure -match 'unverified' -and
                    $failure -match $setting -and $failure -match $operation -and $failure -notmatch 'CANARY' -and
                    $failure -match 'Inspect' -and $failure -match 'do not retry') "uncertain $operation after $fault retains context and stops"
            }
        }

        $focus = if ($setting -eq 'MenuDelay') {'Menus'} else {'Motion'}
        $id = if ($setting -eq 'MenuDelay') {'desktop.menu_delay_ms'} else {'desktop.animations'}
        $report = @{run=@{status='partial'};observations=@(@{id=$id;status='observed';value=$original});findings=@()}
        $sim = @{current=$original;saved=$original;writes=0;reads=0}
        foreach ($access in 'Review','None',$null) {
            $plan = @{choice=@{id=$focus};access=$access}
            $text = Show-QuickOffer $plan $report | Out-String
            Check (!$text -and !$sim.reads -and !$sim.writes) 'no proposal or inspection outside Guided or Full'
        }
        $plan.access='Guided'
        $sim.current=$target
        $text = Show-QuickOffer $plan $report | Out-String
        Check ($text -match 'already active' -and $text -notmatch 'Proposal:' -and !$sim.writes) 'explain existing session change without claiming ownership'
        $sim.current=$original
        $text = Show-QuickOffer $plan $report | Out-String
        Check ($text -match '\./pc-undo' -and $text -match 'approval' -and !$sim.writes) 'offer names the rollback command and approval'
    }
} finally {
    foreach ($item in $command,$provider,$offerScript) {
        if (Test-Path -LiteralPath $item) { Remove-Item -LiteralPath $item }
    }
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch }
}
Write-Output "Session actions passed $script:checks simulated checks ($($PSVersionTable.PSVersion))."
