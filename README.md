<div align="center">

# Windows Diagnostic Skills

**Why did my PC freeze? Which apps are using my RAM? Did that fix actually help?**

Ask your AI agent in chat. It checks Windows while you work, explains what it measured, and asks before changing a setting.

[![Download Windows installer](https://img.shields.io/badge/Download_Windows_installer-0067B8?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/0xh1tesh/windows-diagnostic-skills/releases/latest/download/WindowsDiagnosticSkills.exe)
[![Download portable ZIP](https://img.shields.io/badge/Portable_ZIP-334155?style=for-the-badge&logo=github&logoColor=white)](https://github.com/0xh1tesh/windows-diagnostic-skills/releases/latest/download/windows-diagnostic-skills.zip)

Windows 10 & 11 · Eight chat commands · App names hidden by default

[Install](#install) · [Try it](#try-it) · [Commands](#eight-commands) · [Privacy](#access-and-privacy) · [Workflow](#workflow) · [Undo](#fixes-and-undo)

</div>

## Install

[**Download the Windows installer**](https://github.com/0xh1tesh/windows-diagnostic-skills/releases/latest/download/WindowsDiagnosticSkills.exe), open it, select one or more destinations and click **Install** once. Start a fresh chat in your agent.

| Choose in the installer | Personal skills folder |
| --- | --- |
| Codex · GitHub Copilot · Gemini CLI · OpenCode | `~/.agents/skills/` (shared) |
| Claude Code | `~/.claude/skills/` |
| Cursor | `~/.cursor/skills/` |

Setup works offline, runs without admin rights and copies nine skill folders. Other agents that read those folders can discover the skills too. Setup runs no diagnostics. It skips matching copies and stops if a bundled file differs or is missing in an existing skill.

> [!NOTE]
> The installer is unsigned. Windows may show a publisher warning. You can use the [portable ZIP](https://github.com/0xh1tesh/windows-diagnostic-skills/releases/latest/download/windows-diagnostic-skills.zip), check the [release checksums](https://github.com/0xh1tesh/windows-diagnostic-skills/releases/latest) or inspect the [installer source](Installer.cs).

<details>
<summary><strong>Manual setup, project folders and agent documentation</strong></summary>

Extract the portable ZIP directly into one folder below. If you cloned the repository, copy the nine folders inside [skills/](skills/) instead. Keep the eight commands beside the shared [diagnostics skill](skills/windows-pc-diagnostics/).

Choose **one** location per agent. Project paths start at your workspace root. Personal paths start at your home folder (`~`).

| Agent and official guide | Project folder | Personal folder |
| --- | --- | --- |
| [OpenAI Codex](https://developers.openai.com/codex/skills/) | `.agents/skills/` | `~/.agents/skills/` |
| [Claude Code](https://code.claude.com/docs/en/skills) | `.claude/skills/` | `~/.claude/skills/` |
| [GitHub Copilot](https://docs.github.com/en/copilot/concepts/customizations/agent-skills) | `.github/skills/` | `~/.copilot/skills/` |
| [Cursor](https://cursor.com/docs/context/skills) | `.cursor/skills/` | `~/.cursor/skills/` |
| [Gemini CLI](https://geminicli.com/docs/cli/skills/) | `.gemini/skills/` | `~/.gemini/skills/` |
| [OpenCode](https://opencode.ai/docs/skills/) | `.opencode/skills/` | `~/.config/opencode/skills/` |

**Using several agents?** Codex, GitHub Copilot, Gemini CLI and OpenCode can share a single installation in `~/.agents/skills/`. For example, Quick Start should land at `~/.agents/skills/quick-start-optimize/SKILL.md`.

**Update or remove** · Back up any local edits. Move just the [nine skill folders](skills/) out of the destination and restart the agent. For an update, install the new bundle before restarting. Leave unrelated skills in place.

</details>

## Try it

Paste this into **agent chat**. If your client uses a skill picker, select **quick-start-optimize** and send the symptom.

```text
./quick-start-optimize My laptop freezes when I switch from my browser to my editor. Keep both open, hide app names and only report findings.
```

Quick Start asks up to three questions about your goal, how to test it and what access you want. It skips details you already gave.

> **Example reply · simulated 30-second check**
>
> All three pauses lined up with low available memory (about 300 MiB, down from 4 GiB) and more reads from disk. Memory pressure likely contributed. I can't tell which app caused it.
>
> Both apps are still open. No settings changed. To test the browser's role, repeat the same task with fewer inactive tabs.

For a walkthrough without reading your PC, try `./quick-start-optimize preview`.

**Live checks** require an agent that can read sibling skill folders and run 64-bit Windows PowerShell 5.1 or PowerShell 7 on the intended Windows 10 or 11 PC. If your agent runs elsewhere, choose **No device access** and share only the details you want reviewed.

The table reflects documented `SKILL.md` support. End-to-end testing across all six clients is still pending. Available actions depend on each client's permissions and controls.

Use these shortcuts in chat. Your client may use a picker or a different prefix. Agents that follow [AGENTS.md](AGENTS.md) recognize `./quick-start-optimize`, `/quick-start-optimize` and `$quick-start-optimize`. You don't need a terminal.

## Eight commands

Add **help** for an example or **preview** to see the scope of a check or change. Both stay in chat without reading the PC.

| I want to… | Use in chat | What I get |
| --- | --- | --- |
| Start with a symptom | [`./quick-start-optimize`](skills/quick-start-optimize/SKILL.md) | One focused check for a slowdown, battery drain, heat, low disk space or another concern. Add `help` to see the shortcuts. |
| Find heavy apps | [`./pc-apps`](skills/pc-apps/SKILL.md) | Separate rankings for average CPU and peak private RAM, grouping processes by executable name. |
| Investigate crashes | [`./pc-crashes`](skills/pc-crashes/SKILL.md) | Separate crash and hang rankings for seven days, including recent occurrences and unattributed events. |
| Explain a slow startup | [`./pc-startup`](skills/pc-startup/SKILL.md) | Latest and median boot times, with main path and post-boot activity when Windows recorded them. |
| Troubleshoot a game | [`./pc-gaming`](skills/pc-gaming/SKILL.md) | A check for stutter, low FPS or black screens during normal play. |
| Try one change | [`./pc-fix`](skills/pc-fix/SKILL.md) | A specific proposal with its downside, success test and undo steps. You decide whether the agent applies it. |
| Check the result | [`./pc-compare`](skills/pc-compare/SKILL.md) | A before-and-after comparison that flags differences in workload, power source or timing. |
| Reverse a change | [`./pc-undo`](skills/pc-undo/SKILL.md) | A check of the recorded and current values before you approve restoration. |

<details>
<summary><strong>More prompts to copy</strong></summary>

| Chat message | What happens |
| --- | --- |
| `./quick-start-optimize help` | Lists all eight shortcuts. |
| `./pc-apps anonymous, review only` | Ranks CPU and RAM from one sample. Group numbers match across those two lists only. |
| `./pc-crashes hangs only, show names` | Identifies apps that stopped responding. Crash names stay out of the reply. |
| `./pc-startup after sign-in, keep sync running` | Focuses on the wait for a usable desktop while preserving your sync app. |
| `./pc-gaming stutter, preview` | Describes the check and what reaches chat before you play. |
| `./pc-compare same export, 82 s before and 65 s after` | Calculates 17 seconds saved and explains what one pair cannot prove. |
| `./pc-fix preview` or `./pc-undo preview` | Reviews the change already discussed without touching the PC. |

</details>

For an agreed workload check, say **ready** when you're doing the task. Say **skip** to drop it or **stop** to cancel. A 30-second sample can show roughly when pressure appeared. Compare those times with the pauses you noticed. **Again** repeats a clear, safe check with names hidden unless you request them again.

## Access and privacy

| Mode | What the agent can do |
| --- | --- |
| **Guided · default** | Run a focused read-only check with current permissions. Propose one supported fix, wait for approval, then apply it and verify the setting. |
| **Full access · optional** | Explain what broader access could resolve. You decide whether to grant it in your agent client. The same diagnostic scope and per-change approval rules apply. |

> [!WARNING]
> **Full access can expose unrelated files, allow writes and enable network activity.** Even read-only checks can send measurements to a hosted agent. Your client may retain chat and tool output.
>
> The skill cannot grant, limit or revoke permissions. Your client and Windows enforce them. Use the least access needed and return to restricted permissions afterward. **Full access never approves a fix.**

For **Review**, the agent checks the PC and stops at findings. For **No device access**, it works only from what you share in chat.

App names stay hidden by default. Asking which apps crashed or consumed resources makes names visible for that check only. The skills don't save reports by default. Say **stop** or use your client's cancel control to interrupt a check.

## Workflow

Start with Quick Start or jump straight to a focused command. If you already have results, `/pc-compare` can use them without starting a scan. You can also return to `/pc-fix` or `/pc-undo` in the same conversation.

```mermaid
flowchart TD
    A(["Quick Start or a focused command"]) --> B("Set a goal, choose access and agree on a test")
    B -->|No device access| D["Use only the details you share"]
    B -->|Guided or Review| E["Run one read-only check"]
    B -->|Full| F["Review risks and choose permissions"]
    F --> E
    E -->|Drive warning| H["Stop and protect files"]
    E -->|Results| J["Explain the evidence and gaps"]
    E -->|Missed symptom| I["Offer one optional repeat"]
    J -->|Guided or Full| L["/pc-fix · Propose one supported change"]
    J -->|Review or no safe fix| K(["Finish without changes"])
    L --> M("Do you approve?")
    M -->|No or unsure| X(["Leave settings alone"])
    M -->|Yes| N["Recheck the original value"]
    N -->|Matches| P["Apply once and verify"]
    N -->|Changed or blocked| O["Stop and explain"]
    P -->|Unverified| O
    P -->|Verified| Q["Record the change and retest"]
    Q --> R["/pc-compare · Assess the result"]
    R -->|Keep| S(["Finish"])
    R -->|Undo| T("/pc-undo · Check state and ask for approval")
    T -->|Matches and approved| U["Restore and verify"]
    T -->|Otherwise| V["Keep current value"]
    classDef action fill:#e0f2fe,stroke:#0284c7,color:#0c4a6e
    classDef choice fill:#fef3c7,stroke:#b45309,color:#78350f
    classDef stop fill:#ffe4e6,stroke:#be123c,color:#881337
    class A,E,L,R,U action
    class B,M,T choice
    class H,O stop
```

## Fixes and undo

The agent shows you the current and proposed values, scope, downside, test and rollback before asking for approval. You can answer directly in chat.

| Supported change | Limits |
| --- | --- |
| Shorten the hover delay for cascading submenus | Only when the current delay exceeds 200 ms. The new delay lasts for the sign-in session. |
| Turn off minimize and restore animations | Applies to the current sign-in session. It changes how the desktop feels. |
| Disable one nonessential startup app | Requires verified startup impact and an authorized control for that exact app. |
| Enable a browser's inactive-tab memory saver | Requires evidence of sustained memory pressure and an authorized control. Inactive tabs may reload. |

**A verified setting and a faster task are separate results.** Repeat the same task on the same PC and power source. Keep the conversation for `/pc-undo`. If the original value is missing, the setting has changed again, or the session has ended for a temporary fix, the agent stops.

<details>
<summary>Verify or build the portable bundle</summary>

From the repository root on Windows, run `.\tests\Run.ps1` for the offline checks. Setting changes are simulated. Run `.\Build.ps1` on 64-bit Windows with the .NET Framework 4.x compiler to produce `dist\WindowsDiagnosticSkills.exe` and `dist\windows-diagnostic-skills.zip`. Run `powershell.exe -NoProfile -File tests\Installer.ps1` to check setup in a temporary profile. The archive contains the nine sibling skill folders, ready to extract into a skills directory.

</details>
