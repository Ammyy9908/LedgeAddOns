# Clack

A keyboard sound for every key you press, in any app.

## Requirements

- A Ledge implementing LedgeKit API 0.39.0.
- Allow **Ledge** in System Settings → Privacy & Security → Accessibility. Ledge asks for it from this add-on's
  settings.

## Use

Open Clack in the notch and pick a sound; it plays a few keys and turns on. The speaker button turns it off and on.

| Sound | Feel |
| --- | --- |
| Smooth | Soft and quick |
| Bumpy | A small bump |
| Clicky | A sharp click |
| Heavy | Low and firm |
| Tight | Short and dry |
| Mellow | Warm and gentle |
| Full | Big, with a low thud |
| Deep | Low and round |

Settings:

- **Keyboard sounds:** every sound in one list. Play types a line on a small keyboard on screen, Use switches to it, and
  Install downloads one of ten more: Holy Panda, Alpaca, Black Ink, Red Ink, Turquoise, Cream, Box Navy, Buckling Spring,
  Topre and Blue Alps. The bin removes a sound you installed.
- **Sound:** the keyboard, with a play button to hear it, the volume, and how much the pitch varies from press to press.
- **Behavior:** sounds as keys come back up, for modifier keys and for mouse clicks; quiet while Music, Spotify or VLC
  plays (macOS 14.2 or later); and where it plays: the system output, headphones only, or one output. An output that's
  unplugged falls back to the system's.
- **Shortcuts:** one that turns key sounds on and off. You pick its keys.

## Privacy and limits

Ledge listens for keys and clicks and tells Clack that one went down or up, and whether it was Space, Return, Delete, a
modifier or another key. Clack never learns which letter, or where you typed or clicked. macOS hides keys in password fields, so those stay
silent. A held key sounds once. A Bluetooth or USB speaker counts as headphones.

Clack goes online only when you press Install. It downloads twelve short recordings, about 30 KB, from one fixed version
of kbsim on GitHub, trims them, matches their loudness to the others and keeps them in its own folder.

## Sounds

The eight it comes with are from [Mechvibes](https://mechvibes.com), CC BY 4.0. The ones you install are from
[kbsim](https://github.com/tplai/kbsim), MIT. See [NOTICE.md](NOTICE.md).

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/clack-check.json
ledgekit lint
ledgekit validate --submit
```
