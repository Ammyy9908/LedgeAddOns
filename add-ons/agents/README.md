# Agents

What your [Claude Code](https://code.claude.com) sessions are doing, in the notch, and their permission prompts
answered from it.

## Connecting

In Ledge's Settings, Add-ons, Agents, press **Connect**. Ledge adds its hooks to `~/.claude/settings.json` and keeps
everything else in the file; the file as it was is saved beside it as `settings.json.ledge-backup`. Sessions you
start after connecting show up. **Disconnect**, or removing the add-on, takes the hooks out again.

Each hook pipes Claude Code's event to a socket in the add-on's folder with `nc`. When Ledge isn't running the hook
does nothing, so Claude Code works as before.

## What it shows

- On Home: while a session works or waits for your approval, opening the notch shows it in Home's place, and the
  closed notch shows it over the song playing. Ledge's Settings, Live Activities, Add-ons can lead Home turns it off.
- Beside the notch: the latest session's folder and step, like "ledge · Editing Notch.swift", a tick for a few
  seconds when it finishes, and a hand when it's waiting for permission.
- On the add-on's page in the notch: the latest session, with what you last typed, its last steps and the file or
  command it's on. With more than one, **All** lists every session with its step and the lines its edits changed.
- A Home widget: your latest three sessions and what each is doing. It also shows on your iPhone, under At a glance
  in Add-ons, and opens the Agents page there.

## Approvals

When Claude Code wants permission for a tool, the notch asks, naming the command or file. **Allow** and **Deny**
answer Claude Code. With no answer in 45 seconds, Claude Code asks as usual. Turn this off in the add-on's settings
to always answer in Claude Code. Questions Claude Code asks you and plan approvals stay in Claude Code.

## Usage

**Usage**, the gauge in the page's header, shows a ring for Claude Code: how much is left of the limit closest to
running out, green, then orange under 25% and red under 10%, and when it resets. The checklist in its place goes
back to the sessions. Claude Code tells its limits only to a status line, and only on a Pro or Max plan, so connecting adds a
status line that shows nothing and passes them to Ledge, unless you already have a status line, which stays as it
is. Disconnecting takes Ledge's status line out too.

Press the ring for each limit in full, with when it resets, how much is left and a bar.

## Settings

- **Answer agents from the notch**: Claude Code's permission prompts, answered in the notch.
- **Keep agent status in the notch**: off, the pill shows for a moment as a turn starts, then goes.
- **When music is also playing, show**: Agents, which takes the notch from the song and opens on the agent, or Music.
- **Sound when an agent finishes**: one of macOS's alert sounds, or none.
- **Usage**: show what is left or what is used; which limit the rings show; warn once per window when a limit
  crosses 75, 80, 90 or 95% used; and say when a limit that ran low is back to full. Preview alerts shows each
  alert in the notch once, to see what it looks like.

## What it asks for

- `agent-hooks`: it adds hooks to Claude Code's settings and receives each prompt, tool call and stop of your
  sessions, including commands and file paths, and a status line that passes on how much of your plan is used. They stay on this Mac.
- `questions`, to ask you about permission prompts in the notch.
