import CoreGraphics
import CoreImage

public enum Gradient: String, Codable, CaseIterable, Sendable {
    case ember, dawn, paper, steel, moss, tide, dusk, night

    /// Top left to bottom right.
    public var colors: [CGColor] {
        func color(_ hex: Int) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return switch self {
        case .ember: [color(0xFFB347), color(0xFF5B1F), color(0xC2261A)]
        case .dawn: [color(0xFFE3B8), color(0xFFA68A), color(0xE8788A)]
        case .paper: [color(0xF7F4EE), color(0xDCD6CA)]
        case .steel: [color(0xA9B2B9), color(0x5E656B)]
        case .moss: [color(0xCFE0A8), color(0x5C9A64), color(0x23594A)]
        case .tide: [color(0xA6E3E0), color(0x3C9BC0), color(0x1B4F86)]
        case .dusk: [color(0xF2A65E), color(0xB3506B), color(0x35324F)]
        case .night: [color(0x3A4048), color(0x121212)]
        }
    }
}

/// What a capture stands on.
public struct Backdrop: Codable, Hashable, Sendable {
    public enum Fill: Codable, Hashable, Sendable {
        case clear, color(Ink), gradient(Gradient), wallpaper, blurredWallpaper
        /// A picture file, by its path.
        case picture(String), blurredPicture(String)

        /// The picture it's made of: a path, or empty for the wallpaper on the desktop.
        public var photo: String? {
            switch self {
            case .wallpaper, .blurredWallpaper: ""
            case .picture(let path), .blurredPicture(let path): path
            case .clear, .color, .gradient: nil
            }
        }

        public var isBlurred: Bool {
            switch self {
            case .blurredWallpaper, .blurredPicture: true
            default: false
            }
        }

        public static func photo(_ path: String, blurred: Bool) -> Fill {
            path.isEmpty ? (blurred ? .blurredWallpaper : .wallpaper) : blurred ? .blurredPicture(path) : .picture(path)
        }
    }

    public enum Ratio: String, Codable, CaseIterable, Sendable {
        case auto = "Auto", square = "1:1", standard = "4:3", wide = "16:9", portrait = "4:5", tall = "9:16"
        public var value: CGFloat? {
            switch self {
            case .auto: nil
            case .square: 1
            case .standard: 4 / 3
            case .wide: 16 / 9
            case .portrait: 4 / 5
            case .tall: 9 / 16
            }
        }
    }

    public var fill: Fill
    /// In points, as marks are.
    public var padding: CGFloat = 48, corners: CGFloat = 12
    /// 0 to 1.
    public var shadow: CGFloat = 0.5
    public var ratio = Ratio.auto

    public init(_ fill: Fill) { self.fill = fill }

    /// All of the finished picture, around the part of the capture that shows, in the capture's pixels.
    func canvas(around shown: CGRect, unit: CGFloat) -> CGRect {
        var size = CGSize(width: shown.width + padding * unit * 2, height: shown.height + padding * unit * 2)
        // Grows only: the capture is never cut or shrunk to fit.
        if let ratio = ratio.value { size = CGSize(width: max(size.width, size.height * ratio), height: max(size.height, size.width / ratio)) }
        let x = ((size.width - shown.width) / 2).rounded(), y = ((size.height - shown.height) / 2).rounded()
        return CGRect(x: shown.minX - x, y: shown.minY - y, width: shown.width + x * 2, height: shown.height + y * 2)
    }
}

extension Drawing {
    /// All of the finished picture, in the capture's pixels.
    public var canvas: CGRect { backdrop?.canvas(around: shown, unit: unit) ?? shown }

    /// The capture's edge on its backdrop.
    var outline: CGPath {
        let corner = min((backdrop?.corners ?? 0) * unit, shown.width / 2, shown.height / 2)
        return CGPath(roundedRect: shown, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }
}

extension Painter {
    /// `picture`, which is the part that shows, on the drawing's backdrop.
    func stand(_ picture: CGImage, _ drawing: Drawing, _ backdrop: Backdrop) -> CGImage? {
        let canvas = drawing.canvas, all = CGRect(origin: .zero, size: canvas.size)
        guard let context = Self.context(canvas.size, for: drawing) else { return nil }
        // Upright, as pictures are: y goes up from the bottom left.
        let place = CGRect(x: drawing.shown.minX - canvas.minX, y: canvas.maxY - drawing.shown.maxY, width: drawing.shown.width, height: drawing.shown.height)
        context.interpolationQuality = .high
        switch backdrop.fill {
        case .clear: break
        case .color(let ink):
            context.setFillColor(ink.color)
            context.fill(all)
        case .gradient(let gradient):
            if let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: gradient.colors as CFArray, locations: nil) {
                context.drawLinearGradient(shade, start: CGPoint(x: 0, y: all.maxY), end: CGPoint(x: all.maxX, y: 0), options: [])
            }
        case .wallpaper, .blurredWallpaper, .picture, .blurredPicture:
            guard var wallpaper = drawing.photo else { break }
            if backdrop.fill.isBlurred { wallpaper = blurred(wallpaper) ?? wallpaper }
            // Fills the canvas; what doesn't fit is cut evenly.
            let scale = max(all.width / CGFloat(wallpaper.width), all.height / CGFloat(wallpaper.height))
            let size = CGSize(width: CGFloat(wallpaper.width) * scale, height: CGFloat(wallpaper.height) * scale)
            context.draw(wallpaper, in: CGRect(x: all.midX - size.width / 2, y: all.midY - size.height / 2, width: size.width, height: size.height))
        }
        if backdrop.shadow > 0 {
            context.setShadow(offset: CGSize(width: 0, height: -10 * drawing.unit * backdrop.shadow), blur: 40 * drawing.unit * backdrop.shadow,
                              color: CGColor(gray: 0, alpha: 0.35 + 0.35 * backdrop.shadow))
        }
        // As one layer, so the shadow follows the rounded corners and a window's own shape.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.translateBy(x: place.minX - drawing.shown.minX, y: place.minY - drawing.shown.minY)
        context.addPath(drawing.outline)
        context.clip()
        context.draw(picture, in: drawing.shown)
        context.endTransparencyLayer()
        return context.makeImage()
    }

    private func blurred(_ wallpaper: CGImage) -> CGImage? {
        let image = CIImage(cgImage: wallpaper)
        return core.createCGImage(image.clampedToExtent().applyingGaussianBlur(sigma: Double(wallpaper.width) / 50), from: image.extent)
    }
}
