import CompressCore
import Foundation
import LedgeKit

// Compress: choose Send with Compress on pictures or videos on the shelf, and smaller copies come back on the shelf.
// The Ledge iPhone app has the same tool built in.

func showMenu() {
    AddOnSession.show(shareTarget: ShareTarget(title: "Compress", symbol: "arrow.down.right.and.arrow.up.left", destinations: [
        ShareDestination("smaller", title: "Smaller", subtitle: "Still sharp on a big screen", symbol: "arrow.down.right.and.arrow.up.left"),
        ShareDestination("smallest", title: "Smallest", subtitle: "For messages and email", symbol: "arrow.down.right.and.arrow.up.left")
    ]))
}

func compress(_ shared: SharedFiles) async {
    guard let level = Compress.Level(rawValue: shared.destination) else { return }
    guard let folder = try? await LedgeHost.dataFolder().appendingPathComponent("Compressed", isDirectory: true),
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
        try? await LedgeHost.notify(title: "Couldn't save the files", symbol: "exclamationmark.triangle")
        return
    }
    var made: [URL] = []
    var before: Int64 = 0, after: Int64 = 0
    for url in shared.urls {
        guard let output = await Compress.file(at: url, level: level, in: folder) else { continue }
        made.append(output)
        before += Compress.size(of: url)
        after += Compress.size(of: output)
    }
    guard !made.isEmpty else {
        try? await LedgeHost.notify(title: "Nothing to make smaller", message: "Compress works on pictures and videos that aren't small already.", symbol: "arrow.down.right.and.arrow.up.left")
        return
    }
    try? await LedgeHost.addToShelf(made)
    let sizes = ByteCountFormatter.string(fromByteCount: before, countStyle: .file) + " → " + ByteCountFormatter.string(fromByteCount: after, countStyle: .file)
    try? await LedgeHost.notify(title: made.count == 1 ? "Smaller copy on your shelf" : "\(made.count) smaller copies on your shelf",
                                message: sizes, symbol: "arrow.down.right.and.arrow.up.left")
}

var handlers = AddOnHandlers()
handlers.activate = { showMenu() }
handlers.onShare = { shared in await compress(shared) }
exit(await AddOnSession.run(id: "compress", handlers: handlers))
