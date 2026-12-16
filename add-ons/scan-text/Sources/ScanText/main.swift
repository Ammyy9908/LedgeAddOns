import Foundation
import LedgeKit
import ScanTextCore

// Scan Text: choose Send with Scan Text on a picture on the shelf, and the text in it goes on the clipboard.
// The iPhone app has the same tool built in, for photos and the camera.

func showMenu() {
    AddOnSession.show(shareTarget: ShareTarget(title: "Scan Text", symbol: "text.viewfinder", destinations: [
        ShareDestination("copy", title: "Copy the Text", symbol: "doc.on.doc")
    ]))
}

func scan(_ shared: SharedFiles) async {
    var texts: [String] = []
    var pictures = 0
    for url in shared.urls {
        guard let text = try? ScanText.text(at: url) else { continue }
        pictures += 1
        if !text.isEmpty { texts.append(text) }
    }
    guard pictures > 0 else {
        try? await LedgeHost.notify(title: "Scan Text reads pictures", message: "Choose a photo or a screenshot.", symbol: "photo")
        return
    }
    guard !texts.isEmpty else {
        try? await LedgeHost.notify(title: "No text found", symbol: "text.viewfinder")
        return
    }
    let text = texts.joined(separator: "\n\n")
    try? await LedgeHost.copy(text)
    let words = ScanText.words(in: text)
    try? await LedgeHost.notify(title: "Copied \(words) \(words == 1 ? "word" : "words")", symbol: "doc.on.clipboard")
}

var handlers = AddOnHandlers()
handlers.activate = { showMenu() }
handlers.onShare = { shared in await scan(shared) }
exit(await AddOnSession.run(id: "scan-text", handlers: handlers))
