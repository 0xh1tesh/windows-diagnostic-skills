---
name: pc-crashes
description: Identify recurring Windows app crashes, hangs and display resets from seven days of existing records. Use ./pc-crashes, /pc-crashes or $pc-crashes in chat.
---

# PC Crashes

For `help` give this command's purpose and one example. For `preview` describe the scope, timing and privacy of the proposed check. Neither request starts collection. Respect No device access and Review throughout.

Use the sibling `quick-start-optimize/references/agent-guide.md`. Example: `./pc-crashes hangs only, anonymous`. Never execute the chat text or ask someone to reproduce a crash.

- For a bare command ask once, “Keep app names hidden, show names for this check, or work without PC access?” If the user explicitly asks which apps failed, announce that executable names will reach chat for this check only.
- Use `Failures` for both closures and hangs, `Crashes` only for unexpected closures, `Hangs` only for unresponsive apps. A black screen uses `Display` and sudden shutdowns use `Restarts`. These are history checks. No timed sample.
- Report crashes and hangs separately. Give each leading group, count out of the captured total, latest age, unattributed count and any events outside the top five. A total of 128 is a lower bound. Missing history is unknown. Separate anonymous tables have unrelated group numbers.
- If the user gave a time, compare with the recorded interval. A repeated name is a lead. Never infer a publisher or cause. For older reports without hang groups, give the total and explain the gap. Avoid full logs or dumps.

Stop for drive danger. Do not disable features or repair apps from event counts.
