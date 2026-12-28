---
name: pc-startup
description: Find out why Windows is slow to boot or slow to become usable after sign-in. Use for /pc-startup or ./pc-startup in agent chat.
---

# PC Startup

Use the sibling `quick-start-optimize/references/agent-guide.md`. Ask in chat only what is unknown, “Where is the wait longest, before sign-in or after the desktop appears?” If unsure, collect one `Boot` check and explain both phases. Use `SignIn` for the latter phase. Never execute the chat trigger.

Use the available boot count, median, latest duration, startup registrations and disk evidence. History often includes post-boot activity. If access is denied explain the gap. Do not elevate. A registration count does not identify enabled apps or startup delay.

For sign-in delay, use measured startup impact and the user's needs before considering a single optional app. Never infer startup cost from a running process. Leave required sync, accessibility, security, driver and work tools alone. If a specific candidate is justified, follow `pc-fix`. Measure the same phase at the next normal sign-in. Never restart or sign the user out.
