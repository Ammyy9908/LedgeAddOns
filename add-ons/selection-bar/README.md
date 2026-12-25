# Selection Bar

Select text with the mouse in any app and a small bar appears beside it.

| Button | What it does |
| --- | --- |
| The answer | Shows when the selection is a sum, such as `1,250 / 5` or `80 + 15%`. Press it to copy the answer. |
| Copy | Copies the selected text. |
| Search | Opens the selected text in your search engine, in your default browser. |
| Translate | Opens Quick Translate's card. Shows when the Quick Translate add-on is on, which needs macOS 15. |
| Rewrite | Opens a card that proofreads, shortens or rewords the text, then copies it or replaces the selection. Shows on macOS 26 or later with Apple Intelligence on, for languages Apple's model supports. |

The bar closes when you type, scroll, click elsewhere or switch apps.

## Requirements

- A Ledge implementing LedgeKit API 0.37.0.
- Allow **Ledge** in System Settings → Privacy & Security → Accessibility. If the bar isn't on because of this, allow
  it and press **Try again** in this add-on's settings.

## Settings

Turn each button on or off, and choose Google, DuckDuckGo, Bing or Brave for Search. With every button off, the bar
doesn't show.

## Privacy and limits

Ledge reads the selection and does what the buttons say; the add-on only chooses the options and never sees your text.
**Search sends the selected text to the search engine you chose**, only when you press it. The other buttons work on
your Mac. While the bar is open Ledge notices that a key was pressed, to close it, but not which key.

Password fields never show the bar, nor do selections over 4,000 characters. Search leaves out selections over 500
characters. Rewrite can get things wrong, so read the result before pressing Replace; on web pages it only copies. Selections made with the keyboard don't show the bar, and some apps don't let Ledge read what's selected.
Text that could be a date, range, phone number or fraction isn't treated as a sum, so `100-20` gets no answer but
`100 - 20` does. A comma always groups thousands.

`Store/Bar.png` is a labelled illustrative preview, with the bar drawn by Ledge itself.

## Verify

```sh
swift test
ledgekit build
ledgekit check --report /tmp/selection-bar-check.json
ledgekit check --deny all --report /tmp/selection-bar-denied.json
ledgekit lint
ledgekit validate --submit
```
