# Ledgelings

Small pets for the edge of your screen.

- **Thirteen pets:** a cat, dog, parrot, fox, rabbit, hamster, panda, red panda, hedgehog, frog, penguin, duck and owl, one
  out at a time. Each comes in three coats, and you can change its name.
- **On the desktop:** your pet walks along the bottom of the screen, follows the pointer or stays put, over other windows
  and on every desktop. It stays out of full-screen apps. Drag it anywhere and it comes down when you let go, or throw it
  and it bounces. The parrot, duck and owl fly:
  they catch themselves when you let go, and keep up with the pointer in the air. Move the pointer back and forth over
  your pet to stroke it. With Reduce Motion on it stays put.
- **Card:** click your pet. Feed it, play with it, send it for a nap, take a break together, dress it, change its coat or
  size, let another one out, or put it away. Bring it back with **On the desktop** in the settings.
- **In the notch:** open the notch's add-ons and choose Ledgelings. Three rings show food, energy and fun, and pressing one feeds your pet,
  sends it for a nap or starts a game. Beside them is what you did together today, and under the stars the counts so far.
  **Come here** calls it to the pointer. The buttons at the top open its pets, wardrobe and breaks.
- **Games:** five to play. Each pet has a toy of its own, from a slipper to a paper plane. The pointer picks up the toy, and
  you throw it: press, flick and let go, or just click to toss it. Your pet catches it, or fetches a ball, and brings it
  back for three throws. Right-click puts the toy away. It also bats some yarn about, hides at the edge of the screen
  until you click it, or chases your pointer. With Reduce Motion on there's only its toy, and it stays put.
- **Mood and stars:** it gets a bit peckish after five hours and up for a game after three, and that's as bad as it gets.
  Seeing to it then earns three stars. A stretch earns two. A stroke, another break, files carried and each turn Claude
  finishes earn one. Up to 30 a day, with a few extra for days in a row.
- **Wardrobe:** sixteen things to wear, from a bandana at 5 stars to a top hat at 450, each shown on your pet. All your
  pets' stars count together, and wearing something doesn't spend them. One thing each for the head, the face and the neck.
- **Files:** drop files on your pet and they go on Ledge's shelf. The files stay where they are.
- **Breaks:** choose how often your pet asks you to stretch, rest your eyes or drink some water. Click it to start, or leave
  it and it lets go. Five minutes away counts as a break. Off until you turn them on. Write a reminder of your own too.
- **Claude Code:** once connected, it gets its laptop out while Claude works, with the step beside it. It says when Claude
  needs you and in which folder, and leaps when Claude is done.
- **What it tells you:** when it wants a snack or a game, good morning, welcome back, when it's late, when the Mac runs hot
  and when the battery is low. Each has a switch.
- **Quiet during calls:** while the microphone is on, it keeps those, its sounds and Claude's steps to itself. It only asks
  the Mac whether the microphone is in use, and never listens.
- **Sounds:** each has its own for when Claude needs you, when Claude is done, and when you stroke it. Turn them off in the
  settings.

## Claude Code

**Connect** adds hooks to `~/.claude/settings.json` and leaves everything else in it. The file as it was is saved beside it
as `settings.json.ledgelings-backup`. **Disconnect** takes the hooks out, and so does removing the add-on. It works beside
the Agents add-on: each has its own hooks. Sessions already open may need a restart to pick them up. An update that
listens to more adds its hooks when it starts, with the same backup, if you're connected.

The hooks tell Ledgelings which tool Claude Code is using. A session that needs you shows by its folder's name. File names show without their folder, and commands show only
their first two plain words, so a password in a command never does. None of it is saved, and nothing leaves this Mac.

Your pet doesn't answer Claude Code. Permission prompts stay where they are.

## What it saves

Which one is out, its size, each one's name, coat, stars, clothes, last meal and last game, today's stars and what earned
them, how often and when you last did each thing together, your days in a row, and the choices in its settings, in the add-on's own settings.

## The drawings

They're made of ovals, lines and points in `Artist.swift` and `Wardrobe.swift` in `Sources/LedgelingsCore`, and every pet
uses the same poses, so everything fits everyone. A new pet needs a head, a tail, three coats and a voice. The sounds are
made the same way, from the pitches in `Voice.swift`, so there are no recordings.

Claude belongs to Anthropic. This add-on isn't made or endorsed by them.
