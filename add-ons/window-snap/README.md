# Window Snap

Put windows in halves, quarters and thirds of the screen, from the keyboard or by dragging.

## Requirements

- A Ledge implementing LedgeKit API 0.31.0.
- Allow **Ledge** in System Settings → Privacy & Security → Accessibility. Ledge asks for it from this add-on's
  settings.

## Shortcuts

Hold ⌃⌥ (or ⌃⌥⌘) and press:

| Key | Puts the front window |
| --- | --- |
| ← → ↑ ↓ | in that half; again, on the next display that way |
| U I J K | in the top-left, top-right, bottom-left or bottom-right quarter |
| D F G | in the first, centre or last third |
| E T | in the first or last two-thirds |
| Return | across the whole screen |
| C | in the middle, at its size |
| Delete | back where it was before it was snapped |

A shortcut another one already uses, in Ledge or another app, does nothing here, and settings lists it.

## Dragging

- **Drag from anywhere**: hold the drag keys (⌃⌥) and drag anywhere in a window. Ledge keeps the click from the app.
- **Snap from the title bar**: drag a window by its title bar as usual, with no keys held.

Let go with the pointer at a screen's left or right edge for a half, in a corner for a quarter, or at the top edge
to maximize. An outline shows where it will go.

## Privacy and limits

Ledge moves the windows; the add-on only chooses the options and never sees a window or its title. Full-screen
windows, sheets and panels aren't moved, and some apps keep a minimum size. Turning the add-on off in Ledge, or
removing it, turns the shortcuts and dragging off.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/window-snap-check.json
ledgekit lint
ledgekit validate --submit
```
