---
name: pc-crashes
description: Identify repeated Windows app crashes, hangs and display resets over the past seven days. Use for /pc-crashes or ./pc-crashes in agent chat.
---

# PC Crashes

Handle the request in chat. Use the sibling `quick-start-optimize/references/agent-guide.md` and skip general intake.

- For a bare command ask whether to show executable names here or keep groups anonymous. If the user specifically asks which apps crashed, disclose that names will appear and use names for this check only.
- Use `Crashes` or, for a specific black screen or unexpected shutdown, `Display` or `Restarts`. Respect existing limits and the intended PC. Avoid provoking a crash.
- Give the leading seven-day crash counts, latest age, total and unmatched count where available. For a partial list label its sum as the supplied subtotal. Distinguish hangs and restarts. A count of 128 can be a lower bound. Several programs can share a filename. Do not identify an executable's publisher or assign fault from the name alone.
- Ask whether the event timing matches the problem. With permission to review an existing report only, stay offline. For exceptions or missing history, ask for the smallest relevant redacted detail. Never ask for a complete log or dump.

A recurring executable is a lead. Avoid automatic repairs or disabling system features. Stop for drive danger. For a justified action use `pc-fix`.
