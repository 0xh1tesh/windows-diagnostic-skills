# Windows diagnostic symptom guide

Use this guide to decide what the evidence supports. The [collector contract](evidence.md) defines the available measurements. Additional evidence in this guide can come from the user. Stay within the [read-only workflow](../SKILL.md) even when a setting looks relevant.

## Safety first

A drive health warning, bad block, qualifying file system error or risk of data loss takes priority over performance tuning. Stop workload reproduction, protect important files and confirm the affected volume. A System log event could concern another disk. Repeated crashes or severe hardware errors also call for investigation before a repeat. Never provoke a crash or drive failure to obtain a measurement.

## Freezes, hangs and pauses

Choose `Load` for an active freeze and `Memory` when the request is limited to memory. A smooth idle sample leaves an intermittent freeze unexplained. Compare ordinary activity and the affected task on the same PC.

| Pattern during a pause | Interpretation and next check |
|---|---|
| Little available memory, high commit and repeated page reads coincide | Memory pressure likely contributes if the pattern repeats with pauses. Save work and compare with one fewer nonessential workload. Cache use alone is weak evidence. |
| One logical processor peaks while total CPU remains low | The busiest core can change between intervals. Check whether the same operation repeatedly stalls and whether the load disappears on completion. |
| Many intervals with high total CPU | A render may use every core productively. Compare completion time and responsiveness against the same task. Check sampler overhead. |
| Delayed disk transfers with a concurrent queue | Verify the affected task uses the Windows volume. Compare after background transfers finish. Other volumes are outside these counters. |
| Only one spike or a missing provider | Name the uncertainty. Check the user's timing against the per-interval values. A short stall can fall between samples. |

Use `application.leaders` for grouped CPU and private RAM. Use `process.leaders` for individual processes. Compare each with overall CPU use, available RAM, commit and reads. A group seen for one interval can lead by average CPU during a brief burst. Report its sample count. Peak private working set differs from committed private bytes. Never add peaks across processes, infer ownership of shared hosts or recommend terminating a process from rank alone. Schema 1 and 2 reports cannot reconstruct concurrent app totals.

## Boot and sign-in

Ask where the wait occurs. A delay before sign-in could involve firmware, drivers or storage. A delay after the desktop appears can involve startup programs, shell extensions or background work.

Use `Startup` to compare recent boot durations, registrations, service state, storage and relevant faults. Registration counts cannot establish which entries are enabled or how much they cost. The collector cannot time a separate sign-in phase. If boot history is denied, explain that gap. A user-provided Task Manager startup impact or a timed sign-in on the next ordinary boot can narrow the cause.

Check dependencies before suggesting any change.

- A PC without a physical printer can still need Print Spooler for PDF printing.
- Hyper-V can support VMs, WSL, containers and security features. IPv6 and IP Helper may support the ISP, a VPN or a corporate network.
- Bluetooth and radios can support input and audio devices. Windows Image Acquisition can support scanners. Location-aware software can depend on geolocation.
- Preserve assistive software, antivirus, vendor tools, Windows Update and any required Insider enrollment. An idle service or an automatic service currently stopped can be normal.

## Crashes, black screens and device faults

Check `reliability.crash_groups` and `reliability.hang_groups` separately. A hang can recover. If one executable name has three or more events, give its count out of the seven-day total and its latest age. Mention unmatched events and the 128-event cap when relevant. Compare the timestamp with the user's experience. Distinct programs can share an executable name. A crash can originate in a dependency. Use `-IncludeAppNames` only if the user asks to identify the apps. Never reproduce a crash on purpose.

Use `Reliability`. Compare the event category, count and latest age with the complaint. A single unrelated crash, an unclean shutdown or a corrected hardware event needs context. A recurring display reset warrants checking the driver history and the timing of any visible interruption. Ask about recent updates when relevant. A device code can reflect an intentional choice.

Counts may combine different apps or devices. Ask for a narrow summary from Reliability Monitor or Device Manager if necessary. Do not request an entire log, dump or desktop capture.

## Gaming and display

Ask whether the symptom is uneven frame pacing, low throughput or input delay. Use `Gaming` for baseline settings and recent faults. For a live repeat, use the same scene, graphics settings and power source. Check frame times from the user's existing overlay or benchmark alongside the sample. Report a missed episode honestly.

- Adapter count alone cannot establish hybrid topology or which GPU rendered the game. A single engine peak cannot establish FPS, VRAM eviction, frame pacing or input latency.
- Keep Game Mode, opening Game Bar with a controller, capture preferences and hardware-accelerated GPU scheduling (HAGS) separate. A stored preference may differ from effective behavior. Check any background recording or windowed rendering setting with the user.
- Check `gpu_3d_percent` against frame-time spikes. A high 3D engine reading can be normal. Low readings cannot rule out activity on other engines.
- Compare the power source and plan. Windows power mode is a separate control. Use `Hardware` for a snapshot of charge, full capacity relative to design, cycle count, CPU frequency and limit, optional package and GPU core temperatures, and firmware history. Battery charge can be 100% even after capacity has declined. A thermal zone reading may describe a different sensor. Repeated firmware limits can have several causes. If a sensor is missing, leave the temperature unknown.
- Treat HAGS as workload-dependent. If relevant, ask about overlays, V-Sync, in-game Reflex and driver latency settings, shader cache and visual quality. These can affect responsiveness, appearance and storage in different ways. Change one variable at a time in a user-controlled comparison.
- Preserve Memory Integrity. Never infer safe XMP, DOCP, EXPO, SMT, Hyper-Threading, Above 4G Decoding or ReBAR changes from RAM speed or core count. Leave firmware and registry scheduler tweaks outside the diagnostic workflow.

## Desktop delay and visual preferences

Use `Desktop` to distinguish a hover or menu delay from an app that hangs. Compare `desktop.menu_delay_ms` and `desktop.hover_delay_ms` with the affected interaction. Window animations and transparency can change perceived responsiveness. A shorter animation cannot establish faster task completion.

Ask whether the user values thumbnails, readable fonts, previews and visible window contents during dragging. Avoid rules based on RAM capacity. For actual application stalls, follow the freeze guidance.

## Storage and maintenance

Use `Storage`. Identify the Windows volume and check both free GiB and free percentage against what the task needs. When discussing low space, explain that cleanup recovers disk space and leaves RAM capacity unchanged. Tell the user to protect Downloads and personal files before considering cleanup.

A recent successful SSD retrim and an OK status justify leaving maintenance alone. An explicit “needed” status can justify reviewing the schedule and last result. The live collector provides a matching event's age when visible. Age alone is insufficient to recommend work. Missing history stays unknown.

Protect Downloads and personal folders. Respect the user's Storage Sense, hibernation, sync and search preferences. Never scan personal folders recursively, clear Prefetch, run cleanup or apply bulk debloat or registry edits.

## When a repeat helps

Offer one focused 30–60 second sample during normal use. Let the user say “ready”, skip or cancel. If a client cannot filter foreground-window details from Windows MCP errors, use the manual cue. A foreground match proves focus only. Announce the end and ask when the symptom occurred.

For a before-and-after comparison, match the PC, task, power source, duration and timing method. Report the measured difference and whether the symptom recurred. If these conditions changed, explain the uncertainty. A recommendation needs a measurable benefit and trade-off. The separate power-plan trial requires specific authorization and has its own recovery rules.
