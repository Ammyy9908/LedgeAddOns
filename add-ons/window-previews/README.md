# Window Previews

See your windows over the Dock, and switch between them from the keyboard.

## Requirements

- A Ledge implementing LedgeKit API 0.30.0.
- Allow **Ledge** in System Settings → Privacy & Security → Accessibility, to find and switch windows, and Screen
  Recording, for the pictures. Ledge asks for both from this add-on's settings. Without Screen Recording the cards
  show app icons.

## Settings

- **Dock previews**: hover an app's Dock icon to see its windows. Click a card to switch to that window; the red and
  yellow buttons close or minimize it.
- **Window switcher**: hold ⌥ and press Tab to step through every window, Shift to go back, or ` for the front app's
  windows; let go of ⌥ to switch. Type to search by title or app, then press Return. Esc cancels. ⌘Tab stays macOS's.
- **Shortcut**: ⌥Tab, or ⌃⌥Tab when another app uses ⌥Tab.
- **Picture size** and **Show titles** apply to both.

## Privacy and limits

Ledge finds the windows, takes their pictures and switches. The add-on only chooses the options above and never sees
a window, its title or its picture. macOS draws only windows on the current Space, so a window elsewhere shows the
last picture Ledge saw, or its app's icon. A window that opened on another Space and was never shown can't be found
until you visit it. Turning the add-on off in Ledge, or removing it, turns both off.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/window-previews-check.json
ledgekit lint
ledgekit validate --submit
```
