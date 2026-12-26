import AppKit

/// The picture on each card: a keycap in the sound's colour, with a tick on the one in use.
public enum Keycap {
    public static func colour(_ sound: Sound) -> NSColor {
        switch sound {
        case .smooth: NSColor(srgbRed: 0.93, green: 0.27, blue: 0.30, alpha: 1)
        case .bumpy: NSColor(srgbRed: 0.66, green: 0.45, blue: 0.31, alpha: 1)
        case .clicky: NSColor(srgbRed: 0.20, green: 0.50, blue: 0.96, alpha: 1)
        case .heavy: NSColor(srgbRed: 0.36, green: 0.37, blue: 0.41, alpha: 1)
        case .tight: NSColor(srgbRed: 0.93, green: 0.55, blue: 0.14, alpha: 1)
        case .mellow: NSColor(srgbRed: 0.58, green: 0.38, blue: 0.86, alpha: 1)
        case .full: NSColor(srgbRed: 0.88, green: 0.36, blue: 0.62, alpha: 1)
        case .deep: NSColor(srgbRed: 0.12, green: 0.58, blue: 0.52, alpha: 1)
        case .panda: NSColor(srgbRed: 0.94, green: 0.92, blue: 0.86, alpha: 1)
        case .alpaca: NSColor(srgbRed: 0.85, green: 0.74, blue: 0.60, alpha: 1)
        case .blackInk: NSColor(srgbRed: 0.20, green: 0.21, blue: 0.26, alpha: 1)
        case .redInk: NSColor(srgbRed: 0.76, green: 0.14, blue: 0.22, alpha: 1)
        case .turquoise: NSColor(srgbRed: 0.10, green: 0.70, blue: 0.72, alpha: 1)
        case .cream: NSColor(srgbRed: 0.93, green: 0.83, blue: 0.60, alpha: 1)
        case .boxNavy: NSColor(srgbRed: 0.13, green: 0.24, blue: 0.48, alpha: 1)
        case .buckling: NSColor(srgbRed: 0.62, green: 0.62, blue: 0.58, alpha: 1)
        case .topre: NSColor(srgbRed: 0.42, green: 0.31, blue: 0.66, alpha: 1)
        case .blueAlps: NSColor(srgbRed: 0.34, green: 0.62, blue: 0.88, alpha: 1)
        }
    }

    /// Dark on the pale caps, where white wouldn't show.
    public static func letter(_ sound: Sound) -> NSColor {
        let colour = colour(sound)
        return colour.redComponent + colour.greenComponent + colour.blueComponent > 2 ? NSColor(white: 0.15, alpha: 1) : .white
    }

    private static let cache = Dictionary(uniqueKeysWithValues: Sound.allCases.flatMap { sound in
        [true, false].map { ("\(sound) \($0)", draw(sound, chosen: $0)) }
    })

    static func png(_ sound: Sound, chosen: Bool) -> Data? { cache["\(sound) \(chosen)"] ?? nil }

    private static func draw(_ sound: Sound, chosen: Bool) -> Data? {
        let side = 64
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: Double(side) / 96, y: Double(side) / 96)  // Drawn below on a 96-point grid.
        let colour = colour(sound)
        // The skirt, then the top of the cap sitting back on it.
        colour.blended(withFraction: 0.42, of: .black)?.setFill()
        NSBezierPath(roundedRect: NSRect(x: 6, y: 5, width: 84, height: 86), xRadius: 20, yRadius: 20).fill()
        let top = NSBezierPath(roundedRect: NSRect(x: 15, y: 22, width: 66, height: 64), xRadius: 14, yRadius: 14)
        NSGradient(starting: colour, ending: colour.blended(withFraction: 0.22, of: .white) ?? colour)?.draw(in: top, angle: 90)
        let initial = NSAttributedString(string: String(sound.name.prefix(1)), attributes: [
            .font: NSFont.systemFont(ofSize: 34, weight: .bold), .foregroundColor: letter(sound),
        ])
        let size = initial.size()
        initial.draw(at: NSPoint(x: 48 - size.width / 2, y: 54 - size.height / 2))
        if chosen {
            NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 60, y: 2, width: 34, height: 34)).fill()
            let tick = NSBezierPath()
            tick.move(to: NSPoint(x: 69, y: 19)); tick.line(to: NSPoint(x: 75, y: 13)); tick.line(to: NSPoint(x: 86, y: 25))
            tick.lineWidth = 4.5; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
            NSColor.white.setStroke(); tick.stroke()
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}
