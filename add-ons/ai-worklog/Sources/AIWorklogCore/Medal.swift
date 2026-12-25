import AppKit

/// Draws a badge as a scalloped medal in its tier's metal, with a pip for each tier reached and how far the next is. A
/// page can only carry pictures, so these are PNGs, at twice their size. The name under it says the same to VoiceOver.
enum Medal {
    // NSCache is thread-safe.
    private nonisolated(unsafe) static let drawn = NSCache<NSString, NSData>()

    /// The points a medal is drawn at with its progress.
    static let size = 108.0

    /// A badge's medal over its pips, bar and numbers.
    static func image(_ badge: Badge) -> Data {
        let share = badge.next?.share ?? 1
        return draw("\(badge.symbol) \(badge.tier?.rawValue ?? 0) \(Int(share * 100)) \(badge.short)", size: size) {
            seal(badge.symbol, badge.tier, centre: CGPoint(x: size / 2, y: 70), radius: 36)
            progress(badge.tier, share: share, text: badge.short)
        }
    }

    /// The medal alone, filling the square.
    static func image(_ symbol: String, tier: Tier?, size: Double) -> Data {
        draw("\(symbol) \(tier?.rawValue ?? 0) \(size)", size: size) {
            seal(symbol, tier, centre: CGPoint(x: size / 2, y: size / 2), radius: size * 0.45)
        }
    }

    private static func draw(_ key: String, size: Double, _ drawing: () -> Void) -> Data {
        let key = key as NSString
        if let data = drawn.object(forKey: key) { return data as Data }
        let side = Int(size * 2)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 2, y: 2)
        drawing()
        NSGraphicsContext.restoreGraphicsState()
        let data = bitmap.representation(using: .png, properties: [:]) ?? Data()
        drawn.setObject(data as NSData, forKey: key)
        return data
    }

    /// A metal's light, middle and dark shades; graphite for one not earned yet.
    private static func metal(_ tier: Tier?) -> (light: NSColor, middle: NSColor, dark: NSColor) {
        func shade(_ hex: Int) -> NSColor { NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1) }
        return switch tier {
        case nil: (shade(0x4A4A4E), shade(0x333337), shade(0x222225))
        case .bronze: (shade(0xF2B489), shade(0xC67A48), shade(0x7E4322))
        case .silver: (shade(0xF1F5FA), shade(0xAEB9C7), shade(0x667282))
        case .gold: (shade(0xFFE79A), shade(0xF5B52E), shade(0xA56A08))
        case .platinum: (shade(0xE4FBFF), shade(0x86C9F2), shade(0x6A62C9))
        }
    }

    private static func seal(_ symbol: String, _ tier: Tier?, centre: CGPoint, radius: Double) {
        let (light, middle, dark) = metal(tier)
        let edge = NSBezierPath()
        for step in 0..<240 {
            let angle = Double(step) / 240 * 2 * .pi, reach = radius * (0.955 + 0.045 * cos(angle * 14))
            let point = CGPoint(x: centre.x + reach * sin(angle), y: centre.y + reach * cos(angle))
            step == 0 ? edge.move(to: point) : edge.line(to: point)
        }
        edge.close()
        func disc(_ share: Double) -> NSBezierPath {
            NSBezierPath(ovalIn: CGRect(x: centre.x - radius * share, y: centre.y - radius * share, width: radius * share * 2, height: radius * share * 2))
        }
        NSGradient(colors: [light, middle, dark])?.draw(in: edge, angle: -65)
        // The face is sunk into the rim: lit from below where the rim is lit from above.
        NSGradient(starting: dark, ending: light)?.draw(in: disc(0.79), angle: -65)
        NSGradient(starting: middle, ending: middle.blended(withFraction: 0.45, of: dark) ?? dark)?.draw(in: disc(0.74), angle: -65)

        let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: radius * 0.72, weight: .bold).applying(.init(paletteColors: [.white.withAlphaComponent(tier == nil ? 0.35 : 1)])))
        guard let glyph else { return }
        let fit = min(1, radius * 0.95 / max(glyph.size.width, glyph.size.height)), box = CGSize(width: glyph.size.width * fit, height: glyph.size.height * fit)
        NSGraphicsContext.saveGraphicsState()
        // No shadow around the medal: its soft edge took the picture over LedgeKit's 32 KB.
        let shadow = NSShadow()
        (shadow.shadowColor, shadow.shadowBlurRadius, shadow.shadowOffset) = (dark.blended(withFraction: 0.5, of: .black) ?? dark, radius * 0.06, CGSize(width: 0, height: -radius * 0.05))
        shadow.set()
        glyph.draw(in: CGRect(x: centre.x - box.width / 2, y: centre.y - box.height / 2, width: box.width, height: box.height))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Four pips, lit in the metals reached, over a bar in the metal it's heading for and the numbers.
    private static func progress(_ tier: Tier?, share: Double, text: String) {
        let reached = tier?.rawValue ?? 0, pip = 5.0, gap = 4.0, width = 66.0
        for each in Tier.allCases {
            (each.rawValue <= reached ? metal(each).middle : NSColor(white: 1, alpha: 0.16)).setFill()
            NSBezierPath(ovalIn: CGRect(x: size / 2 - (pip * 4 + gap * 3) / 2 + Double(each.rawValue - 1) * (pip + gap), y: 25, width: pip, height: pip)).fill()
        }
        let label = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                                                                  .foregroundColor: NSColor(white: 1, alpha: 0.7)])
        label.draw(at: CGPoint(x: (size - label.size().width) / 2, y: 0))
        let bar = CGRect(x: (size - width) / 2, y: 16, width: width, height: 4)
        NSColor(white: 1, alpha: 0.16).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
        guard share > 0 else { return }
        metal(Tier(rawValue: reached + 1) ?? .platinum).middle.setFill()
        NSBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(4, width * share), height: 4), xRadius: 2, yRadius: 2).fill()
    }
}
