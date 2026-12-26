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

Settings add a sound as keys come back up, and two ways to keep quiet: while Music or Spotify plays (macOS 14.2 or
later), and without headphones.

## Privacy and limits

Ledge listens for keys and tells Clack that one went down or up, and whether it was Space, Return, Delete or another
key. Clack never learns which letter, or which app you typed in. macOS hides keys in password fields, so those stay
silent. A held key sounds once. ⌘, ⇧, ⌥, ⌃ and Caps Lock make no sound. A Bluetooth or USB speaker counts as headphones.

## Sounds

Keyboard sounds from [Mechvibes](https://mechvibes.com), CC BY 4.0. See [NOTICE.md](NOTICE.md).

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/clack-check.json
ledgekit lint
ledgekit validate --submit
```
