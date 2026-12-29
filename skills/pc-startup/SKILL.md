---
name: pc-startup
description: Find out why Windows is slow to boot or slow to become usable after sign-in. Use for /pc-startup or ./pc-startup in agent chat.
---

# PC Startup

For `help` give this command's purpose and one example. For `preview` describe the scope, timing and privacy of the proposed check. Neither request starts collection. Respect No device access and Review throughout. Example: `./pc-startup after sign-in, keep sync running`.

Use the sibling `quick-start-optimize/references/agent-guide.md`. Ask in chat only what is unknown, “Where is the wait longest, before sign-in or after the desktop appears?” If unsure, collect one `Boot` check and explain both phases. Use `SignIn` for the latter phase. Never execute the chat trigger.

Use the available boot count, median, latest duration, startup registrations and disk evidence. When present, show the latest main path and post-boot times separately in seconds. Main path goes toward desktop visibility. Post-boot includes background work. Neither is an exact sign-in timer. Never subtract a phase from a median or mix boots. If timings are unavailable, ask for the rough wait before versus after the desktop appears. If access is denied explain the gap. Do not elevate. A registration count does not identify enabled apps or startup delay.

For sign-in delay, use measured startup impact and the user's needs before considering a single optional app. Never infer startup cost from a running process. Leave required sync, accessibility, security, driver and work tools alone. If a specific candidate is justified, follow `pc-fix`. Measure the same phase at the next normal sign-in. Never restart or sign the user out.
