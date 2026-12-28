---
name: pc-undo
description: Review and restore one known Windows optimization from this conversation after scoped approval. Use for /pc-undo or ./pc-undo in agent chat.
---

# PC Undo

Handle this in chat. Never run the trigger as a shell command. Find the last verified change in this conversation or the specific one the user identified. If there is no reliable record of the PC, setting, original value and applied value, stop. Never infer an old setting from defaults, a pasted command or an app name. Do not run a broad scan.

- If there are multiple candidates ask which one. Respect No device access, system policy and user constraints. When continuity is uncertain, ask whether this is the same PC and Windows sign-in session. Never collect host or account identifiers to infer it. Stop if uncertain or if the user signed out since the session change.
- For `MenuDelay` or `WindowMotion` use the sibling `quick-start-optimize/scripts/SessionFix.ps1` with `-Operation Inspect` and the exact `-Setting` only. Require current active value equal to the recorded applied value, saved preference equal to the known original, and the same user session. If already restored, report that and stop. If a third party changed it, stop and preserve their choice.
- For an app toggle, require the same app and trusted control, same scoped visibility permission, and the applied state still present. A power trial can only be recovered by the separate `windows-power-trial` procedure.

Describe the exact restoration and downside. Ask for approval unless the user has already authorized this specific reversal. A bare command requests review, never a blind restore. On approval perform it yourself. For session settings call that same script with `-Operation Undo`, the fixed `-Setting`, `-Original` followed by the recorded integer and `-Approved`. For a supported app control, set the original value once. Verify readback, report the outcome and state what remains uncertain. If verification fails, stop. Never chain further changes.
