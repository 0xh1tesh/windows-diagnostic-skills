---
name: pc-gaming
description: Diagnose Windows game stutter, low FPS and display problems during normal play. Use for /pc-gaming or ./pc-gaming in agent chat.
---

# PC Gaming

For `help` give this command's purpose and one example. For `preview` describe the scope, timing and privacy of the proposed check. Neither request starts collection. Respect No device access and Review throughout. Example: `./pc-gaming stutter, keep image quality, ready now`.

Use the sibling `quick-start-optimize/references/agent-guide.md`. Keep everything in chat. Skip questions already answered.

Ask whether the problem is uneven frame timing, sustained low FPS, or black screens. Ask what they want to preserve, such as image quality, battery life or quiet fans. Use `Stutter`, `Fps` or `Display` accordingly. Network latency is outside this bundle.

If already playing and ready, use one 30-second workload sample for stutter or FPS. Otherwise offer a baseline or wait for readiness. Never launch a game, run a stress test or provoke a crash. Ask whether the event occurred. If the user already has frame-time readings, compare their timing with the sampled signals. For stutter, prefer frame-time spikes or comparable 1% lows. For low FPS, use repeatable FPS in the same scene. Frame time in milliseconds for a target frame rate is 1000 divided by target FPS. A 60 FPS goal gives about 16.7 ms per frame. Never report a target as measured. A busy 3D engine, refresh rate or stored preference cannot establish FPS or input lag.

Give one controlled comparison using the same scene and power source. Protect capture, accessibility and security requirements. Do not apply a generic list of tweaks. If an optional change is warranted, use `pc-fix`. Never assume an experimental power trial is installed or approved.
