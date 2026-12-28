# Windows PC Chat

Diagnose a slow Windows PC from agent chat. Start with the task that feels slow, check what happened during that task, and decide whether a change is worth trying.

**Eight chat commands** · [Install](#install) · [Command guide](#command-guide) · [Access and privacy](#access-and-privacy) · [Fixes and undo](#fixes-and-undo)

## Start here

Select `/quick-start-optimize` in chat. You can answer up to three questions or give the agent everything in one message.

> `/quick-start-optimize` My laptop freezes when I switch from my browser to my editor. Keep both open and keep app names private. Use Guided mode.

The agent asks what you want to improve, how you'll judge success, and how much access you want to give it. The shortcut alone starts a conversation. It waits for your answers before checking your PC.

For the example above, the agent can sample CPU and memory while you switch apps. If the freeze never happens during the sample, it should say the cause is still unknown. If the evidence supports a fix, you see the trade-off and undo steps before you decide.

## Install

1. [Download the ZIP](https://github.com/0xh1tesh/windows-pc-chat/archive/refs/heads/main.zip) and extract it, or clone this repository.
2. Open [`skills/`](skills/) and copy **all nine folders inside it** into your agent's skills directory. For Codex, the usual location is `%USERPROFILE%\.codex\skills\`. Keep the folders side by side. Eight provide chat commands and [`windows-pc-diagnostics`](skills/windows-pc-diagnostics/) supplies their shared read-only checks.
3. Refresh skills or start a new chat. In Orca, type `/` and select **quick-start-optimize**. In Codex, you can also type `$quick-start-optimize`.

These are chat shortcuts. When your agent loads this repository's [AGENTS.md](AGENTS.md), it also recognizes `./quick-start-optimize` and the other `./` shortcuts as chat messages. You don't need to open a terminal.

Live checks target Windows 10 and 11 and require an agent that can run 64-bit Windows PowerShell 5.1 or PowerShell 7 on the intended PC. If your agent runs elsewhere, choose **No device access** and share only the details you want it to review.

## Command guide

| Command | When to use it |
| --- | --- |
| [`/quick-start-optimize`](skills/quick-start-optimize/SKILL.md) | Start with a goal such as smoother multitasking, quieter fans, more free space or better battery life. Add `help` for the command list. |
| [`/pc-apps`](skills/pc-apps/SKILL.md) | Find the biggest CPU and RAM users. See separate rankings for average CPU and peak private memory, grouping processes by executable name. |
| [`/pc-crashes`](skills/pc-crashes/SKILL.md) | Look for recurring crashes, hangs or display resets in the last seven days and check when they happened. |
| [`/pc-startup`](skills/pc-startup/SKILL.md) | Work out whether the wait is during boot or after sign-in. |
| [`/pc-gaming`](skills/pc-gaming/SKILL.md) | Investigate stutter, low FPS or black screens during normal play. Tell the agent what image quality or battery life to preserve. |
| [`/pc-fix`](skills/pc-fix/SKILL.md) | Review one evidence-backed change. The agent waits for approval, applies it when supported and checks the result. |
| [`/pc-compare`](skills/pc-compare/SKILL.md) | Compare two results already in chat. See what changed and whether the conditions were similar enough to draw a conclusion. |
| [`/pc-undo`](skills/pc-undo/SKILL.md) | Review a recorded change and approve restoring the previous value if the current state still matches. |

## Access and privacy

| Mode | What the agent does |
| --- | --- |
| **Guided · default** | Uses existing permissions for one focused, read-only check. Proposes a change only if the evidence supports it. Waits for your approval before acting. |
| **Full access · optional** | Explains what broader permissions could help with. You control access in your agent client. The same limits on collection and approval for each change still apply. |

> [!WARNING]
> **Full access can expose private files, allow writes and permit network activity.** Even read-only access can disclose sensitive information. A hosted agent may receive measurements and other tool output. Skill instructions describe expected behavior. Your agent client and Windows enforce permissions.
>
> Start with Guided. Grant only the access you need, then return to restricted permissions in your client. Full access never counts as approval for a fix.

For **Review**, the agent runs the requested read-only check and stops at findings. With **No device access**, it uses only what you share in chat.

- App names stay hidden by default. Asking which apps crashed or used the most memory includes names for that check only.
- The commands don't save a diagnostic report by default. Your client may retain conversations and tool output.
- Say **stop** or use the client's cancel control to interrupt a check.

## Fixes and undo

A proposal includes the current setting, proposed value, likely downside, how to test it and how to reverse it. You can approve, ask for an explanation or leave it alone. You can answer directly in the same chat.

- **Session settings** can shorten the hover delay for cascading submenus or turn off minimize and restore animations for the current sign-in session.
- **App settings** can include one nonessential startup app or a browser's memory-saving option. These require evidence and an authorized control scoped to that exact setting.

The agent checks the setting again after a change. Use `/pc-compare` to see whether the same task actually improved. Keep the conversation for `/pc-undo`. If the original value is unknown or the setting has changed since, the agent stops instead of guessing.
