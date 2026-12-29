---
name: pc-undo
description: Review and restore one known Windows optimization from this conversation after scoped approval. Use for /pc-undo or ./pc-undo in agent chat.
---

# PC Undo

Handle this in chat. Never run the trigger as a shell command.

## Help and preview (chat only)

For `./pc-undo help`, `/pc-undo help`, `./pc-undo preview`, `/pc-undo preview`, or equivalent help/preview requests, reply in chat only with **no tools, scripts, or device reads**.

- **Help:** Explain that `pc-undo` restores one recorded change after explicit approval, verifies the current state first, stops on drift or uncertainty, and takes no actions in Review or No device access.
- **Preview:** Summarize only the matching recorded change from this conversation (setting, original value, recorded applied value, scope, and downside) without calling `SessionFix.ps1` or reading the device.

## Review and restore

In Review or No device access give only a chat explanation. If access is unset, ask whether the user wants Guided or explanation only before inspecting settings. Find the last verified change in this conversation or the specific one the user identified. If there is no reliable record of the PC, setting, original value and applied value, stop. Never infer an old setting from defaults, a pasted command or an app name. Do not run a broad scan.

- If there are multiple candidates ask which one. Respect No device access, system policy and user constraints. When continuity is uncertain, ask whether this is the same PC and Windows sign-in session. Never collect host or account identifiers to infer it. Stop if uncertain or if the user signed out since the session change.
- For `MenuDelay` or `WindowMotion` use the sibling `quick-start-optimize/scripts/SessionFix.ps1` with `-Operation Inspect` and the exact `-Setting` only. Require current active value equal to the recorded applied value, saved preference equal to the known original, and the same user session. If already restored, report that and stop. If a third party changed it, stop and preserve their choice.
- For an app toggle, require the same app and trusted control, same scoped visibility permission, and the applied state still present. A power trial can only be recovered by the separate `windows-power-trial` procedure.

Describe the exact restoration and downside. Ask for approval unless the user has already authorized this specific reversal. A bare command requests review, never a blind restore. On approval perform it yourself in Guided or Full access only. For session settings call that same script with `-Operation Undo`, the fixed `-Setting`, `-Original` followed by the recorded whole integer (never a decimal or boolean) and `-Approved`. For a supported app control, set the original value once. Verify active and saved readback.

## Change record and recovery

- **Change record in chat:** For a verified app restoration, record only the actual toggle states, scope and time. For a verified session `Undo`, record its own receipt in chat: operation (`Undo`), setting, original integer value, before value (applied value), verified after value, saved value, UTC verification time (`verifiedUtc`), and scope (`current_session` for session preferences). Do not include account identifiers or paths.
- **Recovery after an unverified write:** If refused before a write, report that no write was attempted and stop. If a session undo may have happened but verification failed, treat it as unverified and keep the exact context (`Undo`, setting, original value, before value, and requested value) in chat. Never claim restoration succeeded and never retry blindly. Only if Guided or Full access and permission still allow, run `SessionFix.ps1 -Setting <exact Setting> -Operation Inspect` (no `-Original`, no `-Approved`) to inspect active and saved values:
  - If active and saved both equal the original, report that the setting appears restored now while noting the `Undo` receipt was unverified, and stop.
  - If active still equals the applied value and saved equals the original, report that restoration did not take effect. Any new attempt requires fresh explicit approval.
  - If active or saved drifted, stop and preserve the observed state.
  - If `Inspect` fails or cannot run, stop and state what remains uncertain. Never chain further changes.
