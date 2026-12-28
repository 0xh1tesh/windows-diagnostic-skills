---
name: quick-start-optimize
description: Start a personalized Windows PC optimization conversation. Use for /quick-start-optimize, ./quick-start-optimize, or a guided PC tune-up. Ask in chat first, match one check to the task, and propose a reversible change only when justified.
---

# Quick Start Optimize

This is a **chat skill**. Treat `./quick-start-optimize`, `/quick-start-optimize` and `$quick-start-optimize` as requests to start this conversation. Never execute the trigger, ask for a terminal, print a script for the user, or start a scan on a bare invocation.

## First reply

Use the user's language. Ask only what's missing, with at most three short questions in chat. Prefer the host's native answer choices and allow free text. Wait for an answer. A default or timeout is never consent. A user can answer all three in a sentence.

1. **What should feel better?** Offer everyday work, gaming, startup, app CPU/RAM, crashes, battery/heat, storage, desktop feel or unsure.
2. **When would you notice the difference?** Ask for the particular task or symptom and one constraint. Adapt to the first answer. Examples include a tab switch, exporting a project, before versus after sign-in, stutter versus low FPS, unplugged runtime or quieter fans. Ask about already active versus occasional slowdowns if it changes timing. Avoid project paths and private names.
3. **How much help do you want?** Offer Guided (recommended, propose a fix and apply only after approval), Review (evidence only), No device access (use only what they describe or share), or Full via host (broader exposure, still approve each fix). A hosted agent can receive tool output. Even a read-only shell may read personal files. Full access can also allow writes and network use. A skill cannot grant, restrict or revoke it.

If the user already described a goal, ask about the relevant trade-off instead of listing every category. Respect limits like “keep my browser open”, “battery matters more” or “no changes”. In a remote session, establish the intended PC before host access. Never ask again for answers the user already gave.

Example for a bare command:

> What should feel faster or more reliable on your PC?
> Which task would you use to tell if it helped, and what should I leave alone?
> Should I propose a fix and ask before applying it, only report findings, or work with no PC access? Full host access is optional and can expose private files.

## After the answer

Use [the agent guide](references/agent-guide.md). Choose one narrow focus, state the goal, what reaches chat and the success measure, then run the check yourself when permitted. Keep app labels private unless the user asks for identification. Never treat access as permission to make changes.

| User's objective | Focus for the internal check |
|---|---|
| Switching tabs or apps, slow build or export, only memory, general overview | `Switching`, `Work`, `Memory`, `Overview` |
| Stutter, low FPS | `Stutter`, `Fps` |
| Startup before sign-in, desktop not ready after sign-in | `Boot`, `SignIn` |
| Biggest CPU or RAM users | `Cpu`, `Ram` |
| Battery runtime, heat or noise | `Battery`, `Heat` |
| Application failures, display resets, unexpected shutdowns | `Crashes`, `Display`, `Restarts` |
| Space needed for an operation, drive health | `Space`, `Drive` |
| Cascading submenu delay, minimize/restore motion | `Menus`, `Motion` |

For both CPU and RAM in one request use `pc-apps`. If the user asks to explain a concept or provides an existing report, answer from that context. No new scan. Network and malware investigations are outside this bundle.

## Finish in chat

Lead with the answer to the user's specific question. Give the strongest evidence, key limitation, one next step and the success measure. Never paste a raw diagnostic log. If a timed complaint was missed, say so and offer one focused repeat, never an automatic stress test.

In Guided or Full, when a fix is justified, use the sibling `pc-fix/SKILL.md` now. Present one exact proposal in this conversation. Wait for the user's answer. On approval, perform the action yourself through the supported tool, verify and offer undo. No need for the user to invoke another command. If no safe fix fits, explain why and give the smallest useful test. Do not invent a change.

For “help” or “commands”, list the chat shortcuts only. `pc-apps` ranks app totals, `pc-crashes` checks seven days, `pc-startup` separates boot and sign-in, `pc-gaming` checks stutter or low FPS, `pc-fix` reviews a change, `pc-compare` checks the outcome and `pc-undo` restores a known change.
