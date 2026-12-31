import AppKit
import ImageIO

/// Pictures to stand a capture on. macOS's own are read from the Mac they're on, never shipped with the add-on.
enum Photos {
    /// The ones macOS keeps in full. The others it lists are small until they're downloaded in System Settings.
    static let builtIn: [String] = {
        let folder = "/System/Library/Desktop Pictures"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { $0.hasSuffix(".heic") }.sorted().map { "\(folder)/\($0)" }
    }()

    /// Big enough for a full screen, and small enough to try many.
    static func full(_ path: String) async -> CGImage? { await load(path, side: 2880) }

    @MainActor private static var small: [String: CGImage] = [:]
    @MainActor static func thumbnail(_ path: String) async -> CGImage? {
        if small[path] == nil { small[path] = await load(path, side: 160) }
        return small[path]
    }

    private static func load(_ path: String, side: Int) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary)
        }.value
    }

    @MainActor static func choose(_ chosen: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use"
        let finish = { (answer: NSApplication.ModalResponse) in if answer == .OK, let path = panel.url?.path { chosen(path) } }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: finish) } else { panel.begin(completionHandler: finish) }
    }
}
