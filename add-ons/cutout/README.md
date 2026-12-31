# Cutout

Capture one element, an area, a window or the whole screen, mark it up and send it on.

- **Capture:** four shortcuts, or the widget. The screen pauses while you pick, so menus and tooltips stay put.
- **Toolbar:** on the paused screen. Switch kinds, type an exact size, wait 3, 5 or 10 seconds, copy text, pick a
  colour, or capture a page while you scroll. Space hides it, Esc cancels.
- **Corner:** the picture waits there to be copied, saved, dragged out, put on the shelf, edited or pinned.
- **Editor:** arrow, line, box, oval, pen, highlighter, text, numbered steps, blur, pixelate, solid cover and crop.
- **Backgrounds:** gradients, colours, your wallpaper, the wallpapers macOS keeps on the Mac or any picture, blurred if
  you like, with padding, corners, shadow, shapes and saved looks.

## Permissions

macOS counts the add-on as part of Ledge, so it asks for these as Ledge:

- **Screen Recording**, to capture anything.
- **Accessibility**, to find single elements. Without it, Element captures the window.

## What it keeps

The settings and saved looks, through Ledge. A look with your own picture keeps where the file is, not a copy of it. Pictures are only written to the folder you chose, when you save or put one
on the shelf, or to the temporary folder when you drag one out. Text is read on the Mac by Apple's Vision. There is no
network code.

## What it can't do

- Scroll for you, or scroll sideways. It joins what it sees while you scroll down, up to 30,000 pixels tall. When it
  can't tell how far the page moved it says so and waits for you to scroll back, instead of guessing. A video or a
  scroll bar moving inside the area can leave marks.
- Hide text for certain with blur or pixelate. Use the solid cover for passwords.
- Find elements in apps that don't describe themselves to Accessibility. There it captures a larger part.
- Read text at once the first time: macOS takes up to half a minute to get ready.

## How it works

Ledge has no surface for the desktop, so the add-on opens its own windows, as Ledgelings does. `CutoutCore` holds what
can be tested without a screen: the picking geometry, marks, backgrounds, settings and how scrolled pictures are joined.

## Checking it by hand

The tests can't see a screen. After changing it, try each kind of capture, one on a second display, a scrolled page with
a header that stays put, and copy and save from the editor.
