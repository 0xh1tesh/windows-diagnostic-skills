# A guided run may prepare an offer. No scripted run can approve it.
function Show-QuickOffer($Plan, $Report) {
    if (!$Plan.access -or $Plan.access -notin @('Guided','Full') -or $Report.run.status -eq 'blocked' -or
        @($Report.findings | Where-Object impact -eq urgent).Count) { return }

    switch ($Plan.choice.id) {
        Menus {
            $setting='MenuDelay'
            $id='desktop.menu_delay_ms'
            $tradeoff='Submenus can open accidentally when the pointer crosses them.'
            $test='Try the same cascading submenu. Check for unwanted openings.'
        }
        Motion {
            $setting='WindowMotion'
            $id='desktop.animations'
            $tradeoff='You lose a visual cue when minimizing and restoring windows.'
            $test='Minimize and restore the same window. Check that the transition feels comfortable.'
        }
        default { return }
    }
    $observed = $Report.observations | Where-Object id -eq $id
    if ($observed.status -ne 'observed') { 'No proposal. The saved preference was unavailable.'; return }
    $command = Join-Path $PSScriptRoot 'SessionFix.ps1'
    try { $offer = & $command -Setting $setting -Operation Inspect }
    catch { 'No proposal. Could not check the active and saved preferences.'; return }
    if ($offer.original -ne [int]$observed.value) {
        'No proposal. The active and saved settings differ or changed during collection.'
        return
    }
    if ($offer.active -eq $offer.target -and $offer.original -ne $offer.active) {
        "No proposal. The proposed setting ($($offer.target)) is already active for this session while the saved preference remains $($offer.original). Ownership is unknown. Leave it as is."
        return
    }
    if ($offer.original -ne $offer.active) {
        'No proposal. The active and saved settings differ or changed during collection.'
        return
    }
    if (!$offer.eligible) { 'Already at or beyond the proposed setting. Leave it as is.'; return }
    $original = $offer.original
    $description = if ($setting -eq 'MenuDelay') { "shorten submenu hover delay from $original ms to 200 ms" }
                   else { 'turn minimize and restore animation from on (1) to off (0)' }
    "Proposal: $description for this Windows session only. [$setting]"
    "Trade-off: $tradeoff Saved preferences stay unchanged. Some apps may ignore this setting."
    "Verify: $test"
    "Undo: restore $original with ./pc-undo after approval. No action taken."
}
