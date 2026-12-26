import CoreGraphics

/// A picture of whole pixels, with a dark outline round it so it reads on any wallpaper.
public struct Sprite: Hashable, Sendable {
    /// The colour at each pixel, row by row from the top; nil is clear.
    let pixels: [[UInt32?]]

    public var width: Int { pixels.first?.count ?? 0 }
    public var height: Int { pixels.count }

    static let ink: UInt32 = 0x1E1512

    /// From characters, one a pixel. The outline adds one on every side.
    init(rows: [String], palette: [Character: UInt32]) {
        let width = (rows.map(\.count).max() ?? 0) + 2, height = rows.count + 2
        var grid = [[UInt32?]](repeating: [UInt32?](repeating: nil, count: width), count: height)
        for (y, row) in rows.enumerated() { for (x, pixel) in row.enumerated() { grid[y + 1][x + 1] = palette[pixel] } }
        var outlined = grid
        for y in 0..<height { for x in 0..<width where grid[y][x] == nil {
            let beside = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
            if beside.contains(where: { $0.0 >= 0 && $0.0 < width && $0.1 >= 0 && $0.1 < height && grid[$0.1][$0.0] != nil }) { outlined[y][x] = Self.ink }
        } }
        pixels = outlined
    }

    init(_ canvas: Canvas, from top: Int) { pixels = Array(canvas.rows.dropFirst(top)) }

    private init(pixels: [[UInt32?]]) { self.pixels = pixels }

    /// Without the empty columns and rows round it, for showing it in a small space.
    public var snug: Sprite {
        let filled = pixels.filter { $0.contains { $0 != nil } }
        let columns = (0..<width).filter { x in filled.contains { $0[x] != nil } }
        guard let first = columns.first, let last = columns.last else { return self }
        return Sprite(pixels: filled.map { Array($0[first...last]) })
    }

    /// The head of a pet that's sitting, square, for a space too small for all of it: from the top of its hat, or
    /// down to what's round its neck.
    public func head(toNeck: Bool) -> Sprite {
        let side = 28, top = toNeck ? height - side - 6 : 0
        return Sprite(pixels: (top..<top + side).map { y in
            // A short pet has nothing that high.
            pixels.indices.contains(y) ? Array(pixels[y][8..<8 + side]) : [UInt32?](repeating: nil, count: side)
        })
    }

    /// One image pixel per pixel, or `scale`; whoever draws it scales it up without smoothing.
    public func image(flipped: Bool = false, scale: Int = 1) -> CGImage? {
        guard let context = CGContext(data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        for (y, row) in pixels.enumerated() { for (x, colour) in row.enumerated() {
            guard let colour else { continue }
            context.setFillColor(CGColor(srgbRed: CGFloat(colour >> 16 & 255) / 255, green: CGFloat(colour >> 8 & 255) / 255,
                                         blue: CGFloat(colour & 255) / 255, alpha: 1))
            context.fill(CGRect(x: (flipped ? width - 1 - x : x) * scale, y: (height - 1 - y) * scale, width: scale, height: scale))
        } }
        return context.makeImage()
    }
}
