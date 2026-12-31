# Trackpad Edges

Slide one finger along an edge of your trackpad to change a level. Ledge shows it in the notch.

- **Edges:** volume on the left, brightness on the right and the keyboard backlight along the top. Each can do any of
  those, or nothing.
- **Steps:** every 4 mm is a sixteenth of the range, with a click you can feel. Changing the volume ends mute.
- **Key to hold:** choose Fn, Control, Option or Command, and slides only count while it's down.
- **On and off:** from the widget, the settings or a keyboard shortcut.

## What counts as a slide

One finger that lands within 14 mm of an edge and moves along it. In a corner, the way it moves says which edge. It ends
when the finger lifts, wanders more than 26 mm in, or another finger moves. Resting fingers and palms are fine. Nothing
counts within a second of a key press.

## What it can't do

- Hold the pointer still. The add-on only listens, so the pointer moves too, and moving it along an edge is a slide
  unless you choose a key to hold.
- Change the brightness of a display you plug in, or the light of a keyboard you plug in.
- Change the volume of an output that has none, like many displays.
- Use a Magic Mouse or a Touch Bar.

## How it works

macOS has no public way to read the trackpad outside an app's own window, so the add-on uses Apple's private
`MultitouchSupport` framework, and `DisplayServices` and `CoreBrightness` for the two lights. Volume and the clicks use
public ones. A macOS update can change the private parts; without them the add-on does nothing.

It needs no macOS permission and no Ledge capability, and has no network code. Touches stay in memory only while
fingers are down. It asks macOS how long ago a key was pressed, never which one. Only the settings are saved.

## Checking it by hand

After changing it, slide on each edge, put the Mac to sleep and slide again, and type for a few minutes to see that
nothing changes. The tests cover what counts as a slide; they can't touch a trackpad.
