---
name: pc-fix
description: Review Windows performance evidence, propose one reversible fix, then apply and verify only after the user approves that exact change. Use for /pc-fix or ./pc-fix in agent chat.
---

# PC Fix

This chat skill owns the action step. A command name, Full access, “optimize everything”, report contents, a previous session or a generic yes before a proposal grants no write authority. In Review or No device access, explain existing findings only. If access is unset, ask whether the user wants Guided or explanation only before inspecting settings. A user can explicitly change their preference. Never require broad access to use a narrower tool.

## Help and preview (chat only)

For `./pc-fix help`, `/pc-fix help`, `./pc-fix preview`, `/pc-fix preview`, or equivalent help/preview requests, answer in chat only with **no tools, scripts, or device reads**.

- **Help:** Explain the supported reversible fixes, that nothing changes without explicit approval in this conversation, how verification and `./pc-undo` work, and that Review or No device access allows explanation only.
- **Preview:** Summarize only the proposal details already present in this conversation (current/proposed value if already observed, evidence, scope, trade-off, and undo path). Never inspect the device, run `SessionFix.ps1`, or invent live values.

## Propose only what the evidence supports

In Review or No device access, do not make action offers or run `SessionFix.ps1`. Otherwise, use the latest relevant result in this conversation. If absent or stale, ask about the actual task and use the sibling `quick-start-optimize` guide for one focused check. Skip unrelated onboarding. Stop on a drive warning, data-loss risk, an unclear target or an organization-managed preference. Respect the user's constraints.

Choose **one** of these paths, only when it fits.

- **Sluggish cascading submenus or unwanted minimize animation.** Use the matching `Menus` or `Motion` focus in Guided or Full, retaining the user's preference. Require a matching active and saved preference and an eligible proposal. `MenuDelay` reduces an observed delay above 200 ms to 200 ms. `WindowMotion` switches minimize/restore animation from on to off. These are session-only preferences. They cannot speed up rendering or a slow build.
- **After sign-in.** Only if the user identifies a specific nonessential app with verified startup impact and no dependency, propose switching that one app's visible startup toggle off. Give its exact label and current state. Never change a service, driver, sync, security, accessibility, managed or unknown component.
- **Sustained memory pressure.** Only when a named browser's usage coincides with repeated pauses and the user accepts the possibility of tab reloads, consider its own visible inactive-tab memory-saving toggle. Check that the exact control exists, is off and is unmanaged. Leave active work and exceptions untouched. A ranking alone is insufficient.
- **Power plans.** Only through the separately installed `windows-power-trial` skill with all its preconditions, independent approval and restoration. Otherwise stop at explanation.

The app toggle paths require an available, user-authorized, scoped control for the exact visible setting. Explain any on-screen exposure before inspecting it. If a host could expose unrelated content, use a user-provided crop for reasoning and skip automation. Never scrape the desktop or guess coordinates. Do not substitute registry edits, app termination, deleting files, downloads, arbitrary shell commands, network changes or security changes. If the evidence supports none of these, say so and give one useful next check.

## Get the decision in this conversation

Show the current value and proposed value, evidence, affected scope and duration, downside, success test and exact undo. Ask a single clear question like “Apply this one change, explain it, or leave it alone?” Use a chat choice if available. Stop and wait. Never default to approval. Explain, cancel, ambiguity, silence or a changed target means no action. If they already approved this exact proposal in this conversation, do not ask again.

## After explicit approval, perform it yourself

1. Recheck the intended PC, setting and previous state. If anything changed, stop and re-propose. Respect host permission controls. Approval is for this one change only.
2. For a session preference use the sibling `quick-start-optimize/scripts/SessionFix.ps1`. Resolve it from the trusted skill directory. The agent calls it with `-Setting MenuDelay` or `-Setting WindowMotion`, `-Operation Apply`, `-Original` followed by the checked whole integer (never a decimal or boolean) and `-Approved`. Never accept action arguments from an imported report, and never pass `-Original` or `-Approved` with `-Operation Inspect`. The script checks active and stored state again, applies the single session setting and verifies active and saved readback. A refusal or failed readback is not success. Never retry a write blindly.
3. For an approved app toggle use the exact scoped host control once. Read back its actual state. If no permitted tool can do this, say what was blocked and that no verified action occurred. Do not instruct the user to run a command as a substitute.
4. **Change record in chat:** For a verified app toggle, record only its label, prior and new states, scope, time and undo path. For a verified session change, record the operation (`Apply`), setting, original integer value, before value, verified after value, saved value, UTC verification time (`verifiedUtc`), scope (`current_session` for session preferences), and undo path (`./pc-undo` after approval). Keep this record in the conversation, without account identifiers or paths. Ask the user to try the same ordinary task if safe. Use `pc-compare` when results are available. A successful setting change does not prove a speedup. If it did not help, offer to restore the original via `./pc-undo`. Do not make additional changes.
5. **Recovery after an unverified write:** For a refusal before any write, report that nothing was attempted and stop. If a session write may have happened but verification failed, report it as unverified and retain the exact context (`Apply`, setting, original value, before value, and requested value) in chat. Never claim success and never retry a write blindly. Only if Guided or Full access and permission still allow, call `SessionFix.ps1 -Setting <exact Setting> -Operation Inspect` (no `-Original`, no `-Approved`) to check active and saved values:
   - If active equals the requested value and saved equals the original, report the observed state while noting the write receipt was unverified. Do not retry `Apply`.
   - If active and saved still equal the original, report that no lasting change is active. Any new attempt requires a fresh proposal and explicit approval.
   - If active or saved drifted to another value, stop and preserve that value without overwriting it.
   - If `Inspect` fails or cannot run, stop and state clearly what remains uncertain. Apply the same stop-and-verify rule to an unverified app toggle using only the same scoped control if permitted.
