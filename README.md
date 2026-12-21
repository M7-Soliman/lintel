# Lintel

The notch on your Mac, put to work. Hover the notch and it opens into a small
command strip built around your coding agents, with media, tasks, notes, a file
shelf and a dashboard you arrange yourself.

## What it does

- **Agents** — every Claude Code and Codex session in one list, live: working,
  waiting, needs approval, done, the tool it's running, how long it has been at
  it and its last reply. When an agent asks for permission the notch opens with
  **Allow**, **Deny**, or **Terminal** (answer in the agent's own window). Click
  a session to jump to its terminal or app.
- **Dashboard** — four columns of widgets: Agents, Now Playing (wide), Focus,
  Tasks, Today, System, Reviews, Note, Shelf. Tap **Edit** to add, remove and
  reorder; tap a widget to open its module.
- **Now Playing** — Spotify and Music: artwork, title, scrubbable progress,
  previous / play-pause / next. The collapsed notch shows artwork and live
  equalizer bars, and briefly shows each new track.
- **Tasks** and **Notes** — a quick checklist and a scratchpad, saved on this
  Mac. Notes translate in place with macOS's built-in translation.
- **Shelf** — drag files onto the notch: drop on the left to park them on the
  shelf, on the right to AirDrop them. Drag them back out into any app later.
- **Reviews** — GitHub pull requests waiting on you (and your own) via `gh`.
- **System** and **Focus** — CPU/memory/disk, and a work/break timer.
- **Live strip** — while collapsed, the notch widens just enough to show what
  matters: a pulsing hand when an agent needs you, a spinning spark while agents
  work, a check when one finishes, the playing track, the focus countdown.

Every module can be hidden in Settings, and the dashboard can be arranged there
too. Works with and without a physical notch. Motion follows Reduce Motion.

## Build

Needs macOS 15+ and the Swift toolchain (Command Line Tools are enough, no Xcode).

```bash
./scripts/bundle.sh --install   # builds and copies Lintel.app to /Applications
open /Applications/Lintel.app
```

## Connect your agents

Open the notch → Agents → **Install hooks** for Claude Code and/or Codex (or
menu bar icon → Settings → Coding agents).

| Agent | File | Notes |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | Start a new `claude` session afterwards. |
| Codex | `~/.codex/hooks.json` | Codex asks you to review new hooks once before running them. |

Each file is backed up next to itself as `*.lintel-backup` before it changes.

How it works: both agents speak the same hook protocol. The app binary doubles
as the hook command (`Lintel.app/Contents/MacOS/Lintel hook claude|codex`). It
forwards each event to the app over a Unix socket in
`~/Library/Application Support/Lintel/`. For `PermissionRequest` it waits for
your answer in the notch and returns it as the hook's decision. If Lintel isn't
running the hook exits at once and the agent behaves as if no hook were
installed.

## Agent trees and launching

The Agents tab shows each session as a tree:

- **Subagents the agent starts itself** (Claude Code's Task/Agent tool, Codex sub-agents) are nested under their session. Each one shows its title, type, live activity, how long it ran and its final answer. A permission request from inside a subagent names the subagent on the Allow/Deny card.
- **Branches you start** sit under the session they came from. A branch can be branched again.

To start agents from the notch:

- **New agent** (⌘N in the Agents tab, or **+** on the dashboard widget): pick Claude or Codex, a project folder and a prompt. Choose **In Terminal** for a window you can talk to, or **In background** for a headless run you follow in the notch. You can stop a background run from the notch. Its output goes to `~/Library/Application Support/Lintel/runs/`; click the row to open the log.
- **New subagent** (hover a session → branch icon): forks the session's conversation into a new agent. It starts with the parent's full context, and the parent carries on untouched. This uses `claude --resume <id> --fork-session` or `codex fork <id>`.
- **Message** (Codex sessions only): queues a message into a running Codex session with `codex queue`.

Automation can do the same through the running app:

```bash
/Applications/Lintel.app/Contents/MacOS/Lintel launch claude ~/code/app background "Fix the flaky test"
/Applications/Lintel.app/Contents/MacOS/Lintel launch claude ~/code/app background "Try the other approach" <parent-session-id>
```

## Media

The first time you use the controls, macOS asks to let Lintel control Spotify
or Music. Lintel listens for the players' own now-playing broadcasts and never
launches a player that isn't already running.

## Reviews

```bash
brew install gh && gh auth login
```

## Development

`Lintel snapshot <file.png> <mode>` asks the running app to render the notch to
a PNG, without screen-recording permission. Modes: any tab name (`home`,
`agents`, `media`, `tasks`, `notes`, `shelf`, `reviews`, `system`, `focus`),
`collapsed`, `edit` (dashboard edit mode), `drop` (drop zones), `peek`.
