# Lintel

**Your Mac's notch, turned into a control strip for your coding agents.**

Lintel lives in the notch. Hover it and it opens into a small panel. There you can
watch every Claude Code and Codex session, see the subagents each one starts,
answer their permission requests, start new agents and branch off existing
ones. It also has media controls, tasks, notes, a file shelf and a dashboard you
arrange yourself.

<p align="center">
  <img src="docs/screenshots/agents-tree.png" width="760" alt="The Agents tab: a Claude Code session with two subagents and a branch nested under it">
</p>

- **Live and event-driven.** The agents report to Lintel through their own hooks
  the moment something happens. Nothing polls log files.
- **Answer from the notch.** Allow or Deny a tool call without switching windows.
- **Native and small.** SwiftUI and AppKit, with no dependencies. It runs as a
  menu bar app with no Dock icon.

---

## Contents

- [Agents](#agents)
  - [Permission requests](#permission-requests)
  - [Agent trees](#agent-trees)
  - [Starting agents and subagents](#starting-agents-and-subagents)
- [The collapsed notch](#the-collapsed-notch)
- [Dashboard](#dashboard)
- [Now Playing](#now-playing)
- [Tasks, Notes and Shelf](#tasks-notes-and-shelf)
- [System](#system)
- [More modules](#more-modules)
- [Install](#install)
- [Connect Claude Code and Codex](#connect-claude-code-and-codex)
- [How it works](#how-it-works)
- [Privacy](#privacy)
- [Uninstall](#uninstall)
- [Development](#development)

---

## Agents

The Agents tab shows every Claude Code and Codex session on your Mac. For each
one you see:

- its project and which agent is running it
- its state: working, needs approval, waiting for you, done or stopped
- the tool it's using right now
- how long it has been working
- the last thing you asked it, and its last reply

Click a session to jump to its terminal window or to the Codex app.

### Permission requests

When an agent wants to run something that needs your approval, the notch opens
by itself. The request appears on a glowing card at the top:

<p align="center">
  <img src="docs/screenshots/agents-ask.png" width="760" alt="A Codex permission request with Terminal, Deny and Allow buttons">
</p>

- **Allow** approves the tool call. Return does the same.
- **Deny** refuses it, and the agent is told it was denied from the notch.
- **Terminal** hands the question back to the agent's own window and takes you there.

If you answer in the agent's own window instead, the card goes away.

### Agent trees

Each session is shown as a tree:

- **Subagents the agent starts itself** appear under it. These come from Claude
  Code's Task/Agent tool and Codex's sub-agents. Each one shows its title, its
  type, what it's doing, how long it ran and its final answer.
- **Branches you start from Lintel** sit under the session they came from, and
  a branch can be branched again.
- **Permission requests from a subagent** name that subagent on the card, so
  you know which one is asking.

Click the count next to a session to collapse its tree.

### Starting agents and subagents

<p align="center">
  <img src="docs/screenshots/launcher.png" width="760" alt="The New agent sheet with Claude and Codex, a prompt, a project folder and Terminal or background mode">
</p>

**New agent.** Use the button in the Agents tab, ⌘N, or **+** on the dashboard.
Pick Claude or Codex, a project folder and a prompt, then choose how it runs:

- **In Terminal** opens a normal interactive session in Terminal (or iTerm, in
  Settings) that you can keep talking to.
- **In background** runs without a window, and you follow it in the notch. You
  can stop it from the notch. Its output is saved to
  `~/Library/Application Support/Lintel/runs/`; click the row to open it.

<p align="center">
  <img src="docs/screenshots/branch.png" width="760" alt="The New subagent sheet branching off a running session">
</p>

**New subagent.** Hover a session and click the branch icon. Lintel forks that
session's conversation into a new agent:

- The new agent starts with the parent's full context and works on the task you
  give it.
- The parent keeps going, unaffected.
- The new agent appears under the parent in the tree.

Under the hood this runs `claude --resume <id> --fork-session` or
`codex fork <id>`.

**Message** (Codex only). Hover a Codex session to send it a message. It's
queued with `codex queue` and picked up on the session's next turn.

Scripts can start agents too, through the running app:

```bash
Lintel=/Applications/Lintel.app/Contents/MacOS/Lintel
$Lintel launch claude ~/code/app background "Fix the flaky checkout test"
$Lintel launch codex  ~/code/app terminal   "Upgrade to the new SDK"
$Lintel launch claude ~/code/app background "Try the other approach" <parent-session-id>
```

## The collapsed notch

When it's closed, the notch widens just enough to show what matters most:

| | |
|---|---|
| <img src="docs/screenshots/collapsed-ask.png" width="300" alt="Collapsed notch asking for approval"> | An agent is waiting for your approval. |
| <img src="docs/screenshots/collapsed-working.png" width="300" alt="Collapsed notch with agents working"> | Agents are working. |

It also flashes a check when an agent finishes, shows the playing track with
moving equaliser bars, and counts down a running focus timer.

## Dashboard

The Home tab is a grid of widgets. You choose which widgets it shows and in
what order.

<p align="center">
  <img src="docs/screenshots/home.png" width="760" alt="Dashboard with Agents, Tasks and Focus widgets">
</p>

Tap **Edit** to remove widgets, move them left or right, or add new ones. Each
widget opens its full module when you click it.

<p align="center">
  <img src="docs/screenshots/edit.png" width="760" alt="Dashboard in edit mode">
</p>

The available widgets are Agents, Now Playing, Tasks, Focus, Today, System,
Reviews, Note and Shelf. Agents and Now Playing are two columns wide.

## Now Playing

<p align="center">
  <img src="docs/screenshots/media.png" width="760" alt="Now Playing with artwork, title, progress bar and controls">
</p>

Works with Spotify and Music. It shows the artwork, title and artist, a
progress bar you can drag to seek, and previous / play-pause / next buttons.
Lintel never opens a player that isn't already running.

## Tasks, Notes and Shelf

<table>
  <tr>
    <td><img src="docs/screenshots/tasks.png" alt="Tasks"></td>
    <td><img src="docs/screenshots/notes.png" alt="Notes"></td>
  </tr>
  <tr>
    <td><b>Tasks</b>: a quick checklist.</td>
    <td><b>Notes</b>: a scratchpad that can translate itself with macOS's built-in translation.</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/drop.png" alt="Drop zones"></td>
    <td><img src="docs/screenshots/shelf.png" alt="Shelf"></td>
  </tr>
  <tr>
    <td><b>Drop files on the notch.</b> The left half keeps them on the shelf; the right half sends them by AirDrop.</td>
    <td><b>Shelf</b>: files you parked. Drag them back out into any app, or AirDrop them all at once.</td>
  </tr>
</table>

Tasks and notes are stored only on this Mac.

## System

<p align="center">
  <img src="docs/screenshots/system.png" width="760" alt="System tab with the GPU at 108 degrees in the critical zone and the CPU warm">
</p>

GPU and CPU load with recent history, their temperatures, and memory and disk
use. Each temperature sits on a scale, and its card glows red once it's critical:

| Zone | From |
|---|---|
| Normal | below 80 °C |
| Warm | 80 °C |
| Hot | 95 °C |
| Critical | 105 °C |

- The temperature shown is the hottest sensor on that part of the chip.
- Apple doesn't publish limits, so the zones are practical estimates. Lintel
  also tells you when macOS itself reports that it's slowing the Mac down.
- Temperatures need Apple silicon. They come from undocumented sensors, checked
  on an M5 Pro; if a Mac doesn't expose them, Lintel says so.

## More modules

- **Reviews**: GitHub pull requests waiting for your review, plus your own open
  ones. Needs the [`gh`](https://cli.github.com) command-line tool.
- **Focus**: a work/break timer.

You can hide any module in Settings, which you open from the menu bar icon.

## Install

**You need:**

- macOS 15 or later
- Swift. The Command Line Tools are enough; you don't need Xcode. Install them
  with `xcode-select --install`.

```bash
git clone https://github.com/M7-Soliman/lintel.git
cd lintel
./scripts/bundle.sh --install     # builds Lintel.app and copies it to /Applications
open /Applications/Lintel.app
```

Lintel appears in the menu bar. Hover the notch to open it. On Macs without a
notch, it sits at the top centre of the screen.

## Connect Claude Code and Codex

Open the notch, go to **Agents** and click **Install hooks** for each agent. You
can also do this in Settings → Coding agents.

| Agent | What changes | After installing |
|---|---|---|
| Claude Code | Hooks are added to `~/.claude/settings.json` | Sessions started from now on report to Lintel. |
| Codex | Hooks are added to `~/.codex/hooks.json` | Codex asks you to review the new hooks once. Choose **Trust all and continue**. |

Before changing either file, Lintel saves a copy next to it as
`*.lintel-backup`. Your existing settings and hooks are kept.

## How it works

```
 claude / codex ──hook──▶ Lintel (hook mode) ──Unix socket──▶ Lintel.app ──▶ notch
                                     ◀──────── allow / deny ────────┘
```

- **One binary, two jobs.** The app binary is also the hook command:
  `Lintel.app/Contents/MacOS/Lintel hook claude|codex`.
- **Events.** On every event, such as a prompt, a tool call, a subagent starting
  or stopping, or the session ending, the hook passes the agent's JSON to the
  app over a Unix socket in `~/Library/Application Support/Lintel/`.
- **Permission requests.** The hook waits until you answer in the notch, then
  prints your answer as the hook's result, which the agent reads.
- **Safe when Lintel is off.** If Lintel isn't running, the hook exits at once
  and the agent carries on as if no hook were installed.
- **Placing sessions in the tree.** Sessions Lintel starts carry `LINTEL_LAUNCH`
  in their environment, and branches also carry `LINTEL_PARENT`. The hook
  forwards both, so each session lands in the right place in the tree.

## Privacy

Lintel works entirely on your Mac:

- It has no servers, accounts or analytics.
- Agent events go only from the hook to the app on the same Mac.
- Tasks, notes, the shelf list and the dashboard layout are saved in Lintel's
  own preferences.
- The only network access is through tools you already use: `gh` for Reviews,
  and the agents themselves.

## Uninstall

1. Settings → Coding agents → **Remove** for each agent. This takes Lintel's
   hooks out of both files and leaves everything else as it was.
2. Quit Lintel and delete `/Applications/Lintel.app`.
3. Optionally, delete `~/Library/Application Support/Lintel/`.

## Development

```
Sources/Lintel/
  App/        app delegate, menu bar item, settings
  Notch/      notch window, shape, model, tabs and live strip
  Coding/     hook client and server, session store and trees, launcher, agents UI
  Dashboard/  widget grid and widgets
  Media/      Spotify / Music controller and views
  Desk/       tasks, notes, shelf
  Reviews/ System/ Focus/
  Support/    paths, socket, sounds, animation helpers
```

`./scripts/bundle.sh` builds `build/Lintel.app`; add `--install` to copy it to
`/Applications`.

**Snapshots.** `Lintel snapshot <file.png> <mode> [prompt]` asks the running
app to draw the notch into a PNG. It doesn't need screen-recording permission.
The modes are:

- any tab name: `home`, `agents`, `media`, `tasks`, `notes`, `shelf`,
  `reviews`, `system`, `focus`
- `collapsed`
- `edit`: dashboard edit mode
- `drop`: the drop zones
- `peek`
- `launcher` or `branch`: with an optional prompt
- `allow` or `deny`: answers the first waiting request

**A separate demo copy.** Setting `LINTEL_SOCKET=/some/path.sock` on both the
app and its hook client runs a second copy on its own socket, so it doesn't pick
up your real sessions. The screenshots above were made this way, with sample
data.

**Simulated heat.** `LINTEL_DEMO_SENSORS="0.97,108,88"` (GPU load, GPU °C,
CPU °C) shows made-up readings, for checking the critical state.

**Raw events.** Settings → Coding agents → *Log raw hook events* writes every
event to `~/Library/Application Support/Lintel/events.jsonl`.

## License

[MIT](LICENSE)
