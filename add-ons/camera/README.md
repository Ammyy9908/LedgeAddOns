# Camera

A live preview of your camera in the notch, like a mirror, for checking how you look before a call.

## Requirements

- A Ledge implementing LedgeKit API 0.29.0.
- A camera: the built-in one, one plugged in, or an iPhone with Continuity Camera.
- macOS asks to allow **Ledge** to use the camera the first time you start it. You can also allow it from the
  add-on's settings in Ledge, or in System Settings → Privacy & Security → Camera.

## Using it

Open Camera's page in the notch and press **Start Camera**. **Mirror** in the page's header flips between how you
see yourself and how others on a call see you.

## Settings

- **Camera** picks which camera to show. Automatic follows the camera macOS prefers. A camera you chose that's
  unplugged stays chosen, and Automatic's camera shows until it's back.
- **Mirror** is the same switch as the page's header button.

## Privacy and limits

Ledge runs the camera and draws the preview. The add-on only chooses the camera and mirroring, never sees the
picture, and nothing is recorded or saved. The camera stays off until you press Start Camera, and turns off when you
leave the page, the notch closes, or the Mac locks or sleeps; coming back starts from off. There's no photo button.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/camera-check.json
ledgekit lint
ledgekit validate --submit
```
