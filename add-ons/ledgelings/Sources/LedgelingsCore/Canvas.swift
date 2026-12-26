import Foundation

struct RGB: Equatable {
    var r, g, b: Double
    init(_ h: UInt32) {
        r = Double(h >> 16 & 255)
        g = Double(h >> 8 & 255)
        b = Double(h & 255)
    }
    init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    var hex: UInt32 { UInt32(r.rounded()) << 16 | UInt32(g.rounded()) << 8 | UInt32(b.rounded()) }
}
/// One colour in the four strengths a shape needs.
struct Ramp {
    let light, base, shade, line: UInt32
    init(_ h: UInt32) {
        let c = RGB(h)
        base = h
        light = c.mix(RGB(0xFFF6DC), 0.32).hex
        shade = c.mix(RGB(0x3A2350), 0.27).hex
        line = c.mix(RGB(0x1C1226), 0.62).hex
    }
}

/// Where a pet is drawn: ovals, limbs and points in whole pixels, lit from above. The ground is row 33.
struct Canvas {
    /// Rows above the drawing, for tall ears and hats.
    static let above = 9
    /// Columns to its left, for a tail held out.
    static let left = 2
    let w: Int, h: Int
    var px: [UInt32?]
    var ln: [UInt32]
    init(_ w: Int, _ h: Int) {
        self.w = w
        self.h = h
        px = .init(repeating: nil, count: w * h)
        ln = .init(repeating: 0, count: w * h)
    }
    mutating func set(_ u: Int, _ v: Int, _ c: UInt32, line: UInt32 = 0x1C1226) {
        let x = u + Self.left
        let y = v + Self.above
        guard x >= 0, y >= 0, x < w, y < h else { return }
        px[y * w + x] = c
        ln[y * w + x] = line
    }
    func has(_ u: Int, _ v: Int) -> Bool {
        let x = u + Self.left
        let y = v + Self.above
        return x >= 0 && y >= 0 && x < w && y < h && px[y * w + x] != nil
    }
    /// Fills where `inside` says so. `tone` below 0 is lit, above is shaded. `edge` draws a line where it lies over something else.
    mutating func fill(_ ramp: Ramp, edge: Bool = false, only: Bool = false, _ tone: (Double, Double) -> Double?) {
        var hit: [(Int, Int, Double)] = []
        for y in -Self.above..<(h - Self.above) {
            for x in -Self.left..<(w - Self.left) { if let t = tone(Double(x) + 0.5, Double(y) + 0.5), !only || has(x, y) { hit.append((x, y, t)) } }
        }
        let before = self
        let set = Set(hit.map { $0.1 * w + $0.0 })
        for (x, y, t) in hit {
            let dither = (x + y) % 2 == 0 ? 0.07 : -0.07
            var c = t + dither > 0.5 ? ramp.shade : t + dither < -0.5 ? ramp.light : ramp.base
            if edge, [(x - 1, y), (x + 1, y), (x, y + 1), (x, y - 1)].contains(where: { before.has($0.0, $0.1) && !set.contains($0.1 * w + $0.0) }) {
                c = ramp.line
            }
            self.set(x, y, c, line: ramp.line)
        }
    }
    mutating func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ r: Ramp, edge: Bool = false, only: Bool = false, flat: Bool = false) {
        fill(r, edge: edge, only: only) { x, y in
            let a = (x - cx) / rx
            let b = (y - cy) / ry
            return a * a + b * b <= 1 ? (flat ? 0 : b * 0.85 - a * 0.25) : nil
        }
    }
    mutating func limb(_ pts: [(Double, Double)], _ r0: Double, _ r1: Double, _ r: Ramp, edge: Bool = false) {
        let n = Double(max(1, pts.count - 1))
        fill(r, edge: edge) { x, y in
            var best: Double?
            for i in 0..<(pts.count - 1) {
                let (a, b) = (pts[i], pts[i + 1])
                let dx = b.0 - a.0
                let dy = b.1 - a.1
                let t = min(1, max(0, ((x - a.0) * dx + (y - a.1) * dy) / max(0.001, dx * dx + dy * dy)))
                let rad = r0 + (r1 - r0) * (Double(i) + t) / n
                let ex = x - a.0 - dx * t
                let ey = y - a.1 - dy * t
                if ex * ex + ey * ey <= rad * rad { best = min(best ?? 9, (ey - ex * 0.3) / rad * 0.75) }
            }
            return best
        }
    }
    mutating func triangle(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ r: Ramp, tone: Double = 0, only: Bool = false) {
        func s(_ p: (Double, Double), _ q: (Double, Double), _ x: Double, _ y: Double) -> Double { (x - q.0) * (p.1 - q.1) - (p.0 - q.0) * (y - q.1) }
        fill(r, only: only) { x, y in
            let d = [s(a, b, x, y), s(b, c, x, y), s(c, a, x, y)]
            return d.allSatisfy { $0 >= -0.6 } || d.allSatisfy { $0 <= 0.6 } ? tone : nil
        }
    }
    mutating func box(_ x: Int, _ y: Int, _ bw: Int, _ bh: Int, _ c: UInt32) { for j in y..<(y + bh) { for i in x..<(x + bw) { set(i, j, c) } } }
    /// The outline takes the colour of what it's round, so it stays soft.
    func outlined() -> Canvas {
        var o = self
        for y in -Self.above..<(h - Self.above) {
            for x in -Self.left..<(w - Self.left) where !has(x, y) {
                for (i, j) in [(x, y - 1), (x - 1, y), (x + 1, y), (x, y + 1)] where has(i, j) {
                    o.set(x, y, RGB(ln[(j + Self.above) * w + i + Self.left]).mix(RGB(0x140C1C), 0.45).hex)
                    break
                }
            }
        }
        return o
    }
    var rows: [[UInt32?]] { (0..<h).map { Array(px[$0 * w..<($0 + 1) * w]) } }
    var emptyRows: Int { rows.firstIndex { $0.contains { $0 != nil } } ?? 0 }
}
