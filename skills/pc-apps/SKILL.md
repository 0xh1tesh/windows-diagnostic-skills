---
name: pc-apps
description: Rank Windows apps by combined CPU or private RAM across processes. Use for /pc-apps or ./pc-apps in agent chat.
---

# PC Apps

Run this as a chat intent. Never execute the command text. Follow the sibling `quick-start-optimize/references/agent-guide.md`. Skip the onboarding questionnaire. If the user has denied device access, use only the facts they share.

1. Default to CPU and RAM together. For a bare command ask one question in chat, “Show app names in this chat or keep the rankings anonymous?” A direct question naming the apps they want identified already answers it. Respect a request for only one resource.
2. For both, use **one** `Load` check from the sibling `windows-pc-diagnostics` skill. Tell the user the scope, whether names reach chat and how to cancel. If the user is ready to measure ordinary use, sample 30 seconds. Otherwise use the short baseline. For just CPU or RAM the Quick Start adapter's `Cpu` or `Ram` focus is enough.
3. Sort `application.leaders` independently by `avgCpuPercent` and `peakPrivateMiB`. Give up to five per requested resource, with matched samples and `peakProcesses`. Compare overall CPU, commit and available RAM. Distinguish recognizable system components and shared hosts only when labels permit. Never guess them from anonymous numbers. Peak RAM and peak worker count can occur at different times.
4. Use `process.leaders` only for individual processes. Never sum process peaks, collapse unrelated executables, or guess anonymous labels. Flag short-lived leaders, unclassified processes or missing groups. A high rank alone cannot justify closing apps.

Conclude whether the sample shows actual pressure. If there is no pressure, say so. Do not close apps, stop services or touch security software. If the user wants action, follow `pc-fix` and ask first.
