# Voice Transcribe

Dictate into any app. Speech becomes text on this Mac with Apple's built-in dictation, Parakeet or Whisper.

## Requirements

- macOS 26 or later, and a Ledge implementing LedgeKit API 0.35.0.
- Allow **Ledge** to use the **Microphone**, and in **Accessibility** to watch the keys and type. Ledge asks for both
  from this add-on's settings.

## Dictating

- **Shortcut:** press ⌃⌥⌘Space (or ⌃⌥V) to start, talk, and press it again to finish.
- **Hold a key:** hold the right ⌥ key (or right ⌘, or Fn) while you talk, and let go to finish. A quick tap, or
  another key pressed while holding it, does nothing, so ⌥ shortcuts keep working.
- **Escape** drops what you said.

While you talk the notch shows your newest words. When you finish, Ledge types the text where you're typing, with a
space after it if you like. If nothing there takes text, it's copied and the notch says so.

## Speech models

Apple's engine is built in. Parakeet (NVIDIA's Parakeet TDT v3, CC BY 4.0) and Whisper (OpenAI's Whisper large-v3
turbo in Argmax's Core ML build, MIT) need a third-party model of about 600 MB from Hugging Face. Picking one doesn't
download anything: choose **Download** under Speech model, and Ledge asks first, naming the model, its size, its source
and its licence. **Reinstall** downloads it again and **Delete** removes it. Until a model is installed, dictation uses
Apple's engine.

## Privacy and limits

Ledge listens and transcribes on this Mac; the audio is never saved or sent anywhere, and the add-on only chooses the
options: it never hears you or sees the text. The first dictation in a language may wait while macOS downloads its
model. Apps that don't tell Accessibility where you're typing get the text copied instead. Turning the add-on off in
Ledge, or removing it, turns dictation off.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/voice-transcribe-check.json
ledgekit lint
ledgekit validate --submit
```
