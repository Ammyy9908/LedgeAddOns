import ConvertCore
import Foundation
import LedgeKit

// Convert: choose Send with Convert on pictures on the shelf, then a format, and the converted files come back on
// the shelf. The Ledge iPhone app has the same tool built in.

func showMenu() {
    AddOnSession.show(shareTarget: ShareTarget(title: "Convert", symbol: "arrow.left.arrow.right", destinations: [
        ShareDestination("jpeg", title: "To JPEG", subtitle: "Opens anywhere", symbol: "photo"),
        ShareDestination("png", title: "To PNG", subtitle: "Keeps transparency", symbol: "photo"),
        ShareDestination("heic", title: "To HEIC", subtitle: "Smallest, for Apple devices", symbol: "photo"),
        ShareDestination("pdf", title: "To PDF", subtitle: "One page per picture", symbol: "doc.richtext")
    ]))
}

func convert(_ shared: SharedFiles) async {
    guard let format = Convert.Format(rawValue: shared.destination) else { return }
    // Kept in the add-on's own folder, so the originals and their folders are never touched.
    guard let folder = try? await LedgeHost.dataFolder().appendingPathComponent("Converted", isDirectory: true),
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
        try? await LedgeHost.notify(title: "Couldn't save the files", symbol: "exclamationmark.triangle")
        return
    }
    let made = Convert.pictures(shared.urls, to: format, in: folder)
    guard !made.isEmpty else {
        try? await LedgeHost.notify(title: "Convert works on pictures", message: "Choose photos or screenshots.", symbol: "photo")
        return
    }
    try? await LedgeHost.addToShelf(made)
    try? await LedgeHost.notify(title: made.count == 1 ? "\(format.title) on your shelf" : "\(made.count) \(format.title)s on your shelf",
                                symbol: "arrow.left.arrow.right")
}

var handlers = AddOnHandlers()
handlers.activate = { showMenu() }
handlers.onShare = { shared in await convert(shared) }
exit(await AddOnSession.run(id: "convert", handlers: handlers))
