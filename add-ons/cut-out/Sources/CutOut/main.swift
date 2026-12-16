import Foundation
import LedgeKit
import CutOutCore

// Cut Out: choose Send with Cut Out on a picture on the shelf, and its subject comes back on the shelf as a PNG with
// a transparent background. The iPhone app has the same tool built in, for photos and the camera.

func showMenu() {
    AddOnSession.show(shareTarget: ShareTarget(title: "Cut Out", symbol: "person.crop.rectangle", destinations: [
        ShareDestination("lift", title: "Lift the Subject", symbol: "scissors")
    ]))
}

func cut(_ shared: SharedFiles) async {
    // The cut-outs are kept in the add-on's own folder, so the originals and their folders are never touched.
    guard let folder = try? await LedgeHost.dataFolder().appendingPathComponent("Cut Outs", isDirectory: true),
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
        try? await LedgeHost.notify(title: "Couldn't save the cut-out", symbol: "exclamationmark.triangle")
        return
    }
    var made: [URL] = []
    for url in shared.urls {
        guard let png = try? CutOut.png(at: url) else { continue }
        let place = CutOut.destination(for: url, in: folder) { FileManager.default.fileExists(atPath: $0.path) }
        if (try? png.write(to: place)) != nil { made.append(place) }
    }
    guard !made.isEmpty else {
        try? await LedgeHost.notify(title: "Couldn't find a subject", message: "Try a photo of a person, a pet or an object.", symbol: "person.crop.rectangle")
        return
    }
    try? await LedgeHost.addToShelf(made)
    try? await LedgeHost.notify(title: made.count == 1 ? "Cut out, on your shelf" : "\(made.count) cut-outs, on your shelf", symbol: "scissors")
}

var handlers = AddOnHandlers()
handlers.activate = { showMenu() }
handlers.onShare = { shared in await cut(shared) }
exit(await AddOnSession.run(id: "cut-out", handlers: handlers))
