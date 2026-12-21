# Lintel

The notch on your Mac, put to work. Hover the notch and it opens into a small
command strip: your coding agents, pull requests waiting on you, system load and
a focus timer.

## What it does

- **Agents** — every running Claude Code session in one list, with live status
  (working, waiting for you, done), the tool it's running and its last reply.
  When a session asks for permission the notch opens by itself and you can
  **Allow**, **Deny**, or hand it back to the **Terminal**. Click a session to
  jump to its terminal.
- **Live strip** — while collapsed, the notch grows a little to show what's
  happening: a spinning spark while agents work, a pulsing hand when one needs
  you, a check when one finishes, the focus countdown.
- **Reviews** — GitHub pull requests that request your review, plus your own
  open ones, through the GitHub CLI. Click to open.
- **System** — CPU (with history), memory and disk.
- **Focus** — work/break cycles with a ring, sounds and a notch announcement.

Works on Macs with and without a physical notch (it draws one under the menu bar).

## Build

Needs macOS 14+ and the Swift toolchain (Command Line Tools are enough, no Xcode).

```bash
./scripts/bundle.sh --install   # builds and copies Lintel.app to /Applications
open /Applications/Lintel.app
```

## Connect Claude Code

Open the notch → Agents → **Install hooks** (or menu bar icon → Settings).
This adds one hook command per event to `~/.claude/settings.json`; a backup is
written to `~/.claude/settings.json.lintel-backup`. Start a new `claude` session
afterwards.

How it works: the app binary doubles as the hook command
(`Lintel.app/Contents/MacOS/Lintel hook`). It forwards each hook event to the app
over a Unix socket in `~/Library/Application Support/Lintel/`. For
`PermissionRequest` it waits for your answer in the notch and returns it as the
hook decision. If the app isn't running, the hook exits at once and Claude Code
behaves as if no hook were installed.

## Reviews

Install and sign in to the GitHub CLI:

```bash
brew install gh && gh auth login
```

## Development

`Lintel snapshot <file.png> [coding|reviews|system|focus|collapsed]` asks the
running app to render the notch to a PNG, handy for checking layout without
screen-recording permission.
