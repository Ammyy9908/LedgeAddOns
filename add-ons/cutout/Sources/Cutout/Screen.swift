import AppKit
import ScreenCaptureKit

/// A display as it was when the capture began.
struct Paused {
    let id: CGDirectDisplayID
    /// In points, from the top left of the main display.
    let frame: CGRect
    let picture: CGImage
}

enum Screen {
    struct Failure: Error {}

    /// Pictures of the displays, or only of `one`. `ledge` is left out when its open notch was used to start the capture.
    static func pause(_ one: CGDirectDisplayID? = nil, without ledge: pid_t? = nil) async throws -> [Paused] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let hidden = content.windows.filter { $0.owningApplication?.processID == getpid() || ledge != nil && $0.owningApplication?.processID == ledge }
        var paused: [Paused] = []
        for display in content.displays where one == nil || display.displayID == one {
            let picture = try await picture(SCContentFilter(display: display, excludingWindows: hidden))
            paused.append(Paused(id: display.displayID, frame: display.frame, picture: picture))
        }
        guard !paused.isEmpty else { throw Failure() }
        return paused
    }

    /// One window on its own, with see-through corners and nothing that covers it.
    static func window(_ id: CGWindowID) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw Failure() }
        return try await picture(SCContentFilter(desktopIndependentWindow: window))
    }

    /// The same area again and again, as it is each time, without the add-on's own windows.
    struct Camera {
        private let filter: SCContentFilter, config: SCStreamConfiguration

        /// `area` is in points from the top left of the main display.
        init(_ area: CGRect, on screen: Paused) async throws {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == screen.id }) else { throw Failure() }
            filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { $0.owningApplication?.processID == getpid() })
            config = SCStreamConfiguration()
            config.sourceRect = area.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            config.width = Int(area.width * CGFloat(filter.pointPixelScale))
            config.height = Int(area.height * CGFloat(filter.pointPixelScale))
            config.showsCursor = false
            config.captureResolution = .best
        }

        func picture() async throws -> CGImage { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
    }

    /// The wallpaper as it is on screen, so a moving one works too, without the icons on it.
    static func wallpaper(_ display: CGDirectDisplayID) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let level = Int(CGWindowLevelForKey(.desktopWindow))
        guard let display = content.displays.first(where: { $0.displayID == display }) ?? content.displays.first else { throw Failure() }
        // macOS draws it in windows of its own, at the desktop's level or under it. Finder's icons are above that.
        let windows = content.windows.filter { $0.windowLayer <= level && $0.frame.intersects(display.frame) }
        guard !windows.isEmpty else { throw Failure() }
        return try await picture(SCContentFilter(display: display, including: windows))
    }

    private static func picture(_ filter: SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
