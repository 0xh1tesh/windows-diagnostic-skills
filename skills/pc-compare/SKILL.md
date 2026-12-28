---
name: pc-compare
description: Compare two Windows performance checks and judge whether a change actually helped. Use for /pc-compare or ./pc-compare in agent chat.
---

# PC Compare

Work in chat. Default to the two relevant checks already in this conversation, with no collection or changes. If only one exists, ask for the missing result or offer a focused repeat when ready. Never invent a baseline. Use the sibling `quick-start-optimize/references/agent-guide.md` for any new measurement.

1. Identify the specific task, success measure and single intervention. Confirm comparable PC, workload, project or scene, power state, sample length and timing method. Ask only about decisive gaps. A similar build number cannot establish that two machines are the same.
2. Prefer validated reports and observed values with matching units and coverage. Distinguish average and peak. For time saved use before minus after. For percentages give percentage-point changes. Express relative change only for a nonzero baseline. Never join anonymous groups by rank or compare sums of process peaks.
3. Give the before, after and difference in chat. State whether the user's symptom recurred and whether improvement exceeds normal variation. If conditions differ or measurements are too sparse, report the numerical difference and leave the effect unresolved.
4. Distinguish verified state from verified benefit. If the result regressed, offer `pc-undo` for an identified change. This command never changes a setting or authorizes another test.
