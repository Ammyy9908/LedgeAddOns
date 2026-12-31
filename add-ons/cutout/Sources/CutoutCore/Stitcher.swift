import CoreGraphics

/// Joins pictures of the same part of the screen, taken while it scrolled, into one tall picture. Headers and footers
/// that stay put appear once. Used from one task at a time.
public final class Stitcher: @unchecked Sendable {
    public enum Step: Sendable {
        case still, moved
        /// Nothing in it matches what came before: scrolled too far, or something else is showing.
        case lost
        /// As tall as it gets.
        case full
    }

    /// Pixels. Pictures much taller than this can't be opened by many apps.
    static let tallest = 30_000
    private static let bins = 64

    /// The brightness across each row, in a few wide steps: enough to know a row again.
    private struct Rows {
        let bytes: [UInt8], count: Int

        init?(_ picture: CGImage) {
            count = picture.height
            var bytes = [UInt8](repeating: 0, count: bins * count)
            guard let context = CGContext(data: &bytes, width: bins, height: count, bitsPerComponent: 8, bytesPerRow: bins,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: bins, height: count))
            self.bytes = bytes
        }
    }

    private var last: Rows
    private let first: CGImage, size: CGSize
    /// How far down the last picture is from the first.
    private var position = 0
    /// Rows at the bottom that stay put, once something has moved.
    private var foot: Int?
    /// Where the joined rows end, without the foot.
    private var end: Int
    private var strips: [(picture: CGImage, y: Int)] = []
    /// The picture that reached furthest: its foot ends the result.
    private var furthest: CGImage

    public init?(_ first: CGImage) {
        guard let rows = Rows(first) else { return nil }
        (self.first, last, end, furthest, size) = (first, rows, first.height, first, CGSize(width: first.width, height: first.height))
    }

    /// Pixels.
    public var height: Int { end + (foot ?? 0) }

    public func add(_ picture: CGImage) -> Step {
        guard picture.width == Int(size.width), picture.height == Int(size.height), let rows = Rows(picture) else { return .lost }
        let count = rows.count
        var head = 0, tail = 0
        while head < count, Self.same(last, head, rows, head) { head += 1 }
        while tail < count - head, Self.same(last, count - 1 - tail, rows, count - 1 - tail) { tail += 1 }
        // A blinking cursor or a button lighting up. A slow scroll adds up until it's more than that.
        if count - head - tail < count / 8 { return .still }
        // Again without the edges: a see-through header changes with what's under it, so it doesn't count as staying put.
        let inner = max(head, count / 6)..<(count - max(tail, count / 6))
        guard let moved = Self.offset(from: last, to: rows, in: head..<(count - tail)) ?? Self.offset(from: last, to: rows, in: inner)
            ?? Self.shading(from: last, to: rows, in: inner) else { return .lost }
        last = rows
        guard moved != 0 else { return .still }
        position += moved
        let foot = min(foot ?? count, tail)
        if self.foot == nil { end = count - foot }
        self.foot = foot
        let reach = position + count - foot
        guard reach > end else { return .moved }
        guard let strip = Self.copy(picture, (end - position)..<(count - foot)) else { return .full }
        strips.append((strip, end))
        (end, furthest) = (reach, picture)
        return height >= Self.tallest ? .full : .moved
    }

    /// Nil when there's no memory for it.
    public func finish() -> CGImage? {
        guard let foot, !strips.isEmpty else { return first }
        let whole = Drawing(first, unit: 1)
        guard let context = Painter.context(CGSize(width: size.width, height: CGFloat(height)), for: whole) else { return nil }
        func draw(_ picture: CGImage, at y: Int) {
            context.draw(picture, in: CGRect(x: 0, y: height - y - picture.height, width: picture.width, height: picture.height))
        }
        draw(first, at: 0)
        for strip in strips { draw(strip.picture, at: strip.y) }
        if foot > 0, let last = furthest.cropping(to: CGRect(x: 0, y: furthest.height - foot, width: furthest.width, height: foot)) { draw(last, at: end) }
        return context.makeImage()
    }

    private static func same(_ a: Rows, _ i: Int, _ b: Rows, _ j: Int) -> Bool {
        for x in 0..<bins where abs(Int(a.bytes[i * bins + x]) - Int(b.bytes[j * bins + x])) > 2 { return false }
        return true
    }

    private static let tolerance = 5

    /// The columns where something changed: a sidebar that stays put says nothing about the scroll.
    private static func changed(_ old: Rows, _ new: Rows, in range: Range<Int>) -> [Int] {
        (0..<bins).filter { x in range.contains { abs(Int(old.bytes[$0 * bins + x]) - Int(new.bytes[$0 * bins + x])) > tolerance } }
    }

    /// How many rows the content went up by between two pictures; negative when it was scrolled back.
    private static func offset(from old: Rows, to new: Rows, in range: Range<Int>) -> Int? {
        let active = changed(old, new, in: range)
        return old.bytes.withUnsafeBufferPointer { old in
            new.bytes.withUnsafeBufferPointer { new in
                func differs(_ a: UnsafeBufferPointer<UInt8>, _ i: Int, _ b: UnsafeBufferPointer<UInt8>, _ j: Int, _ x: Int) -> Bool {
                    abs(Int(a[i * bins + x]) - Int(b[j * bins + x])) > tolerance
                }
                guard !active.isEmpty else { return nil }
                // Room for a scroll bar, which moves by its own rules.
                let allowed = active.count >= 8 ? 1 + active.count / 16 : 0
                // Rows unlike the one above them. Blank space matches everywhere.
                var telling = range.dropFirst().filter { row in active.contains { differs(new, row, new, row - 1, $0) } }
                if telling.count > 160 { telling = (0..<160).map { telling[$0 * telling.count / 160] } }
                let enough = max(8, telling.count / 6)
                var scores: [(offset: Int, score: Double)] = [], thin = scores
                for distance in 0..<range.count {
                    for offset in distance == 0 ? [0] : [distance, -distance] {
                        var seen = 0, matched = 0
                        for row in telling where range.contains(row + offset) {
                            seen += 1
                            var wrong = 0
                            for x in active where differs(old, row + offset, new, row, x) {
                                wrong += 1
                                if wrong > allowed { break }
                            }
                            if wrong <= allowed { matched += 1 }
                        }
                        if seen >= enough { scores.append((offset, Double(matched) / Double(seen))) } else if seen >= 8 {
                            thin.append((offset, Double(matched) / Double(seen)))
                        }
                    }
                }
                // The nearest of those as good: a list of equal rows matches at every row.
                func nearest(_ scores: [(offset: Int, score: Double)], atLeast least: Double) -> Int? {
                    guard let best = scores.map(\.score).max(), best >= least else { return nil }
                    return scores.first { $0.score >= best - 0.02 }?.offset
                }
                // Little to go by, after a big jump or over a picture, has to match nearly all of it.
                return nearest(scores, atLeast: 0.75) ?? nearest(thin, atLeast: 0.9)
            }
        }
    }

    /// The same for a smooth picture, which has no rows to know again but gets lighter or darker on the way down.
    /// Only when a single answer fits: on blank space, any would.
    private static func shading(from old: Rows, to new: Rows, in range: Range<Int>) -> Int? {
        let active = changed(old, new, in: range)
        guard !active.isEmpty else { return nil }
        let rows = stride(from: range.lowerBound, to: range.upperBound, by: max(1, range.count / 160))
        var errors: [(offset: Int, error: Double)] = []
        old.bytes.withUnsafeBufferPointer { old in
            new.bytes.withUnsafeBufferPointer { new in
                for offset in -(range.count * 3 / 4)...(range.count * 3 / 4) {
                    var sum = 0, seen = 0
                    for row in rows where range.contains(row + offset) {
                        seen += active.count
                        for x in active { sum += abs(Int(old[(row + offset) * bins + x]) - Int(new[row * bins + x])) }
                    }
                    if seen > 0 { errors.append((offset, Double(sum) / Double(seen))) }
                }
            }
        }
        guard let best = errors.min(by: { $0.error < $1.error }), best.error < 0.1,
              errors.allSatisfy({ abs($0.offset - best.offset) <= 3 || $0.error > best.error + 0.15 }) else { return nil }
        return best.offset
    }

    /// Its own copy: a crop would keep the whole picture in memory.
    private static func copy(_ picture: CGImage, _ rows: Range<Int>) -> CGImage? {
        guard rows.lowerBound >= 0, let part = picture.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: picture.width, height: rows.count)),
              let context = Painter.context(CGSize(width: part.width, height: part.height), for: Drawing(picture, unit: 1)) else { return nil }
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        return context.makeImage()
    }
}
