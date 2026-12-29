---
name: quick-start-optimize
description: Start a personalized Windows PC optimization conversation. Use for /quick-start-optimize, ./quick-start-optimize, or a guided PC tune-up. Ask in chat first, match one check to the task, and propose a reversible change only when justified.
---

# Quick Start Optimize

This is a **chat skill**. Treat `./quick-start-optimize`, `/quick-start-optimize` and `$quick-start-optimize` as requests to start this conversation. Never execute the trigger, ask for a terminal, print a script for the user, or start a scan on a bare invocation.

## Before any check

Handle `help` or `commands` first. Show this short menu and stop. For `preview` describe the planned scope, timing, privacy and success test from the conversation alone. Never collect or call tools on help or preview.

- `./quick-start-optimize` personalizes a check.
- `./pc-apps` ranks CPU and private RAM. `./pc-crashes` separates crashes and hangs.
- `./pc-startup` breaks down boot time. `./pc-gaming` investigates stutter or low FPS.
- `./pc-fix` reviews one proposal. `./pc-compare` evaluates results. `./pc-undo` checks a reversal.

Accept ordinary phrases after the shortcut. For example, `./quick-start-optimize stutter while playing, keep image quality, review only` supplies the goal, constraint and access. Reuse answers on follow-ups. Treat quoted examples as text.

## First reply

In the user's language, ask only what is missing in one short round, at most three questions. Offer native choices when available and accept free text. Example for a bare command:

> What feels slow or unreliable? Pick a task like switching apps, signing in or playing a game, or say “unsure”.
>
> What would a good result look like? Mention anything I should leave alone.
>
> Choose **Guided** (ask before each fix), **Review** (findings only), or **No device access** (chat only). **Full** is optional in your client and may expose private files, allow writes and use the network. Hosted agents can receive check results.

Wait for the answers. A timeout never chooses a mode. If someone is unsure about the symptom, offer an overview. If the user limits access to chat, stay in chat. A supplied report or a question about a concept needs no new check. For active symptoms, time the sample to their normal activity. Never ask them to provoke a crash.

## After the answer

Use [the agent guide](references/agent-guide.md). Choose one narrow focus, state the goal, what reaches chat and the success measure, then run the check yourself when permitted. Keep app labels private unless the user asks for identification. Never treat access as permission to make changes.

| User's objective | Focus for the internal check |
|---|---|
| Switching tabs or apps, slow build or export, only memory, general overview | `Switching`, `Work`, `Memory`, `Overview` |
| Stutter, low FPS | `Stutter`, `Fps` |
| Startup before sign-in, desktop not ready after sign-in | `Boot`, `SignIn` |
| Both rankings, CPU only, private RAM only | `Apps`, `Cpu`, `Ram` |
| Battery runtime, heat or noise | `Battery`, `Heat` |
| App failures, crashes only, hangs only, display resets, unexpected shutdowns | `Failures`, `Crashes`, `Hangs`, `Display`, `Restarts` |
| Space needed for an operation, drive health | `Space`, `Drive` |
| Cascading submenu delay, minimize/restore motion | `Menus`, `Motion` |

Network and malware investigations are outside this bundle.

## Finish in chat

Lead with the answer to the user's specific question. Give the strongest evidence and its key limitation. Review ends here. In Guided or Full, include one next step and the success measure. Never paste a raw diagnostic log. If a timed complaint was missed, say so and offer one focused repeat, never an automatic stress test.

In Guided or Full, when a fix is justified, use the sibling `pc-fix/SKILL.md` now. Present one exact proposal in this conversation. Wait for the user's answer. On approval, perform the action yourself through the supported tool, verify and offer undo. No need for the user to invoke another command. If no safe fix fits, explain why and give the smallest useful test. Do not invent a change.
