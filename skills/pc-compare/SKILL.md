---
name: pc-compare
description: Compare two Windows performance checks and judge whether a change actually helped. Use for /pc-compare or ./pc-compare in agent chat.
---

# PC Compare

For `help`, explain how to supply two results, e.g. `./pc-compare same export, AC both times, 82 s before and 65 s after`. For `preview`, identify the matched task and missing conditions. Both are chat only. Respect Review and No device access. Never run command text in a shell.

Work in chat. Default to the two relevant checks already in this conversation, with no collection or changes. If only one exists, ask for the missing result or offer a focused repeat when ready. Never invent a baseline. Use the sibling `quick-start-optimize/references/agent-guide.md` for any new measurement.

1. Identify the specific task, success measure and single intervention. Confirm comparable PC, workload, project or scene, power state, sample length and timing method. Ask only about decisive gaps. A similar build number cannot establish that two machines are the same.
2. Prefer validated reports and observed values with matching units and coverage. Distinguish average and peak. For time saved use before minus after. For percentages give percentage-point changes. Express relative change only for a nonzero baseline. With anonymous results compare task time, total load or available memory. Never join anonymous groups by rank or compare sums of process peaks. Seven-day event windows can overlap, so fewer events may mean older ones expired.
3. With repeated timings use the median and range for each set. Flag overlapping ranges and single pairs as uncertain. In the example above, the second run took 17 seconds less (20.7%). One pair cannot establish a durable speedup. For a lower-is-better measure label time saved. For FPS show after minus before.
4. Give the before, after and difference in chat. State whether the user's symptom recurred and whether improvement exceeds normal variation. If conditions differ or measurements are too sparse, report the numerical difference and leave the effect unresolved.
5. Distinguish verified state from verified benefit. If the result regressed in Guided or Full, offer to use `./pc-undo` in this chat for an identified change. This command never changes a setting or authorizes another test.
