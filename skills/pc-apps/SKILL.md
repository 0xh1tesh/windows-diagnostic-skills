---
name: pc-apps
description: Rank Windows apps by total CPU or private RAM across processes in a single sample. Use for ./pc-apps, /pc-apps or $pc-apps in chat.
---

# PC Apps

For `help` give this command's purpose and one example. For `preview` describe the scope, timing and privacy of the proposed check. Neither request starts collection. Respect No device access and Review throughout.

Follow the sibling `quick-start-optimize/references/agent-guide.md` in chat. Never execute the trigger. Example: `./pc-apps RAM only, anonymous, while I edit`.

1. Use `Apps` for **both** CPU and RAM, `Cpu` or `Ram` for just one. Skip general intake. For a bare command ask once, “Keep app names hidden, show names for this check, or work without PC access?” If the user already specified anonymity or requested identification, honor that choice. A general health check keeps names private.
2. Run one check. Use the 10-second baseline for a snapshot. During an active slowdown or on a ready cue, use a 30-second workload. Use the raw Load collector instead only for individual process details. Never collect twice for two rankings.
3. Lead with the top app in each requested ranking. Show up to five entries per ranking, including units, matched vs actual samples and peak simultaneous process count. A short-lived leader can dominate the intervals it was present. Reuse group numbers across both rankings **within this sample only**.
4. Explain whether the system was under pressure and what might have skewed the sample. Separate average CPU from peak private RAM. Flag unclassified groups and shared hosts. Never sum individual peaks or infer a private name.

A high rank alone is no reason to close an app. Leave programs, services and security controls alone. If a freeze was missed, say so. In Guided or Full offer a focused repeat only if useful.
