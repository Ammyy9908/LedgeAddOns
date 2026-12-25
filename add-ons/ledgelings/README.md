# Ledgelings

Small pets for the edge of your screen.

- **Companions:** Miso the cat, Biscuit the dog and Pip the parrot, one out at a time. Change their names in the settings.
- **On the desktop:** your pet walks along the bottom of the screen, sits and naps, over other windows and on every
  desktop. It stays out of full-screen apps. Drag it anywhere and it comes down when you let go. Move the pointer back and
  forth over it to stroke it.
- **Card:** click your pet. Feed it, play with it, send it for a nap, let another one out, or put it away. Bring it back
  with **On the desktop** in the settings.
- **Mood and stars:** it gets a bit peckish after five hours and up for a game after three, and that's as bad as it gets.
  Seeing to it then earns a star, and so does each turn Claude finishes.
- **Claude Code:** once connected, it gets its laptop out while Claude works, with the step beside it. It says when Claude
  needs you, and leaps when Claude is done.
- **Sounds:** each has its own for when Claude needs you, when Claude is done, and when you stroke it. Turn them off in the
  settings.
- **Settings:** which one is out, its name and size, sounds, and whether it walks around. With Reduce Motion on it stays put.

## Claude Code

**Connect** adds hooks to `~/.claude/settings.json` and leaves everything else in it. The file as it was is saved beside it
as `settings.json.ledgelings-backup`. **Disconnect** takes the hooks out, and so does removing the add-on. It works beside
the Agents add-on: each has its own hooks. Sessions already open may need a restart to pick them up.

The hooks tell Ledgelings which tool Claude Code is using. File names show without their folder, and commands show only
their first two plain words, so a password in a command never does. None of it is saved, and nothing leaves this Mac.

Your pet doesn't answer Claude Code. Permission prompts stay where they are.

## What it saves

Which one is out, its size, each one's name, stars, last meal and last game, and whether sounds are on, in the add-on's own settings.

## The drawings

They're rows of characters in `Sources/LedgelingsCore/Companion.swift`, one per pixel. The outline is added when they're
drawn. The sounds are made the same way, from the pitches in `Voice.swift`, so there are no recordings.

Claude belongs to Anthropic. This add-on isn't made or endorsed by them.
