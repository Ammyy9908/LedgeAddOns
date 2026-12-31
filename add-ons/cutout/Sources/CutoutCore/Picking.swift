import CoreGraphics
import Foundation

/// What to capture.
public enum Mode: String, CaseIterable, Sendable {
    case element, area, window, screen
    /// An area, taken again and again while the person scrolls it.
    case scroll
    /// These copy what they find instead of making a picture.
    case text, color

    /// The ones with a shortcut: Ledge gives an add-on four. The toolbar has the rest.
    public static let captures: [Mode] = [.element, .area, .window, .screen]
}

/// Sizes and places, in points from the top left of the main display, as Accessibility and ScreenCaptureKit give them.
public enum Picking {
    /// Anything smaller is a slip of the pointer, not a choice.
    static let smallest: CGFloat = 4

    /// The area dragged from one point to another, kept on its display, and in the shape of `ratio`, width to height.
    public static func area(from a: CGPoint, to b: CGPoint, on screen: CGRect, ratio: CGFloat? = nil) -> CGRect? {
        if let ratio {
            let left = b.x < a.x, up = b.y < a.y
            // As far as the pointer went, but no further than the display's edge.
            let width = min(max(abs(a.x - b.x), abs(a.y - b.y) * ratio), left ? a.x - screen.minX : screen.maxX - a.x, (up ? a.y - screen.minY : screen.maxY - a.y) * ratio).rounded()
            let height = (width / ratio).rounded()
            guard width >= smallest, height >= smallest else { return nil }
            return CGRect(x: left ? a.x - width : a.x, y: up ? a.y - height : a.y, width: width, height: height)
        }
        let area = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(screen)
        return area.width >= smallest && area.height >= smallest ? area.integral : nil
    }

    /// An area of an exact size with the pointer in its middle, kept on the display.
    public static func area(_ size: CGSize, around point: CGPoint, on screen: CGRect) -> CGRect {
        let width = min(size.width, screen.width), height = min(size.height, screen.height)
        return CGRect(x: min(max((point.x - width / 2).rounded(), screen.minX), screen.maxX - width),
                      y: min(max((point.y - height / 2).rounded(), screen.minY), screen.maxY - height), width: width, height: height)
    }

    /// The size typed in the toolbar, or nil until both numbers make sense.
    public static func size(_ width: String, _ height: String) -> CGSize? {
        guard let width = Int(width.trimmingCharacters(in: .whitespaces)), let height = Int(height.trimmingCharacters(in: .whitespaces)),
              CGFloat(width) >= smallest, CGFloat(height) >= smallest, width <= 20_000, height <= 20_000 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The element to capture: the innermost of `frames` that's big enough to be worth a picture, cut to the part of
    /// its window that shows. With none, the window.
    public static func element(_ frames: [CGRect], in window: CGRect) -> CGRect {
        frames.lazy.map { $0.intersection(window) }.first { $0.width >= 8 && $0.height >= 8 } ?? window
    }

    /// `area` in the pixels of a picture of `screen`, or nil when none of it is on that display.
    public static func pixels(_ area: CGRect, on screen: CGRect, picture: CGSize) -> CGRect? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        let x = picture.width / screen.width, y = picture.height / screen.height
        let shown = area.intersection(screen)
        guard !shown.isEmpty else { return nil }
        return CGRect(x: (shown.minX - screen.minX) * x, y: (shown.minY - screen.minY) * y, width: shown.width * x, height: shown.height * y)
            .integral.intersection(CGRect(origin: .zero, size: picture))
    }
}

public enum FileName {
    /// A name nothing in the folder has, such as "Cutout 2026-12-31 at 21.47.02.png".
    public static func make(_ date: Date, timeZone: TimeZone = .current, taken: (String) -> Bool) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Cutout \(format.string(from: date))"
        var name = "\(base).png", count = 2
        while taken(name) { (name, count) = ("\(base) \(count).png", count + 1) }
        return name
    }
}

/// The pixels around one, for picking its colour.
public struct Loupe {
    /// Pixels on each side of the middle one.
    public static let reach = 6
    public let picture: CGImage
    /// "#FF5B1F", as the web and design apps count colours (sRGB).
    public let hex: String

    /// `point` is in the picture's pixels, from its top left.
    public init?(_ point: CGPoint, in picture: CGImage) {
        let side = Self.reach * 2 + 1, x = Int(point.x), y = Int(point.y)
        let area = CGRect(x: x - Self.reach, y: y - Self.reach, width: side, height: side)
        let there = area.intersection(CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard there.contains(CGPoint(x: x, y: y)), let part = picture.cropping(to: there),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(part, in: CGRect(x: there.minX - area.minX, y: area.maxY - there.maxY, width: there.width, height: there.height))
        guard let made = context.makeImage(), let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let middle = (Self.reach * side + Self.reach) * 4
        self.picture = made
        hex = String(format: "#%02X%02X%02X", bytes[middle], bytes[middle + 1], bytes[middle + 2])
    }
}
