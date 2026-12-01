# Lid Fold

As you close your MacBook's lid, the screen folds up into its top edge, and unfolds as you open it again.

## Requirements

- A Ledge implementing LedgeKit API 0.28.0.
- A MacBook with a lid angle sensor Ledge can read: the 2019 16-inch MacBook Pro and later, except the M1
  MacBook Air and the MacBook Pros with a Touch Bar. On other Macs the settings page says so.
- Allow **Ledge** in System Settings → Privacy & Security → Screen Recording. Without it the lid closes as usual.

## Settings

- **Follow the lid** makes the fold track the hinge, so it stops and turns back with your hand. Off plays the whole
  fold on its own once the lid starts closing, and unfolds when you open it again.
- **Tempo** is how fast it plays on its own: Duo (the pace of Apple's iPhone Duo), Brisk or Quick.
- **Play fold** shows it once without closing the lid.

## Privacy and limits

Ledge reads the hinge sensor, takes the picture of the screen and draws the fold. The add-on only chooses the
options above and never sees the screen. The fold goes the moment the Mac locks, so it never shows over the lock
screen. If the lid stops part-way, the screen unfolds. Turning the add-on off in Ledge, or removing it, stops the fold.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/lid-fold-check.json
ledgekit lint
ledgekit validate --submit
```
