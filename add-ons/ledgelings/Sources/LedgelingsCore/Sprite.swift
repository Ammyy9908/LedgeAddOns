import CoreGraphics

/// A picture made of characters, one per pixel, with a dark outline drawn round it so it reads on any wallpaper.
public struct Sprite: Equatable, Sendable {
    public let rows: [String]
    let palette: [Character: UInt32]

    /// Pixels with the outline, which adds one on every side.
    public var width: Int { (rows.map(\.count).max() ?? 0) + 2 }
    public var height: Int { rows.count + 2 }

    static let ink: UInt32 = 0x1E1512

    /// The colour at each pixel, outline included; nil is clear.
    func colours() -> [[UInt32?]] {
        var grid = [[UInt32?]](repeating: [UInt32?](repeating: nil, count: width), count: height)
        for (y, row) in rows.enumerated() { for (x, pixel) in row.enumerated() { grid[y + 1][x + 1] = palette[pixel] } }
        var outlined = grid
        for y in 0..<height { for x in 0..<width where grid[y][x] == nil {
            let beside = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
            if beside.contains(where: { $0.0 >= 0 && $0.0 < width && $0.1 >= 0 && $0.1 < height && grid[$0.1][$0.0] != nil }) { outlined[y][x] = Self.ink }
        } }
        return outlined
    }

    /// One image pixel per pixel; whoever draws it scales it up without smoothing.
    public func image(flipped: Bool = false) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        for (y, row) in colours().enumerated() { for (x, colour) in row.enumerated() {
            guard let colour else { continue }
            context.setFillColor(CGColor(srgbRed: CGFloat(colour >> 16 & 255) / 255, green: CGFloat(colour >> 8 & 255) / 255,
                                         blue: CGFloat(colour & 255) / 255, alpha: 1))
            context.fill(CGRect(x: flipped ? width - 1 - x : x, y: height - 1 - y, width: 1, height: 1))
        } }
        return context.makeImage()
    }
}
