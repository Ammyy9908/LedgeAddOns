import CoreGraphics
import Foundation

public enum Tool: String, CaseIterable, Sendable {
    case select, arrow, line, box, oval, pen, highlighter, text, step, blur, pixelate, cover, crop

    /// Hides what's under it.
    public var hides: Bool { [.blur, .pixelate, .cover].contains(self) }
    var followsPointer: Bool { self == .pen || self == .highlighter }
}

public enum Ink: String, Codable, CaseIterable, Sendable {
    case orange, red, yellow, green, blue, white, black

    public var color: CGColor {
        switch self {
        case .orange: CGColor(srgbRed: 1, green: 0.45, blue: 0.1, alpha: 1)
        case .red: CGColor(srgbRed: 0.93, green: 0.18, blue: 0.2, alpha: 1)
        case .yellow: CGColor(srgbRed: 1, green: 0.82, blue: 0.1, alpha: 1)
        case .green: CGColor(srgbRed: 0.15, green: 0.7, blue: 0.35, alpha: 1)
        case .blue: CGColor(srgbRed: 0.1, green: 0.45, blue: 1, alpha: 1)
        case .white: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    /// Text on top of it.
    var opposite: CGColor { self == .white || self == .yellow ? Ink.black.color : Ink.white.color }
}

public enum Size: Int, CaseIterable, Sendable {
    case small, medium, large
    /// In points; the picture's `unit` makes them pixels.
    var line: CGFloat { [2.5, 4, 7][rawValue] }
    public var text: CGFloat { [15, 22, 36][rawValue] }
}

/// Something drawn on a capture. Places are the picture's pixels, from its top left.
public struct Mark: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let tool: Tool
    public var points: [CGPoint]
    public var ink: Ink, size: Size
    public var text: String

    public init(_ tool: Tool, at point: CGPoint, ink: Ink, size: Size, text: String = "") {
        (id, self.tool, points, self.ink, self.size, self.text) = (UUID(), tool, [point], ink, size, text)
    }

    var start: CGPoint { points[0] }
    var end: CGPoint { points[points.count - 1] }

    /// The box its points make.
    public var frame: CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// The pointer moved. `straight`, with Shift, keeps lines at 45° steps and boxes square.
    public mutating func drag(to point: CGPoint, straight: Bool = false) {
        if tool.followsPointer { return points.append(point) }
        var point = point
        if straight {
            let dx = point.x - start.x, dy = point.y - start.y
            if tool == .arrow || tool == .line || tool == .step {
                let length = hypot(dx, dy), angle = (atan2(dy, dx) / (.pi / 4)).rounded() * .pi / 4
                point = CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
            } else {
                let side = max(abs(dx), abs(dy))
                point = CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
            }
        }
        points = [start, point]
    }

    public mutating func move(by offset: CGSize) {
        points = points.map { CGPoint(x: $0.x + offset.width, y: $0.y + offset.height) }
    }

    /// Too small to be meant: a click with a tool that needs a drag.
    public func isSlip(unit: CGFloat) -> Bool {
        switch tool {
        case .text: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .step: false
        case .arrow, .line, .pen, .highlighter: max(frame.width, frame.height) < 4 * unit
        default: min(frame.width, frame.height) < 4 * unit
        }
    }

    func isUnder(_ point: CGPoint, unit: CGFloat) -> Bool {
        let near = max(size.line, 8) * unit
        switch tool {
        case .arrow, .line, .pen, .highlighter:
            return zip(points, points.dropFirst()).contains { Self.distance(point, $0, $1) <= near }
        case .step: return hypot(point.x - start.x, point.y - start.y) <= stepRadius(unit) || points.count > 1 && Self.distance(point, start, end) <= near
        case .text: return textFrame(unit).insetBy(dx: -near / 2, dy: -near / 2).contains(point)
        default: return frame.insetBy(dx: -near / 2, dy: -near / 2).contains(point)
        }
    }

    /// Around all of it, for showing that it's selected.
    public func outline(unit: CGFloat) -> CGRect {
        switch tool {
        case .text: textFrame(unit)
        case .step: frame.insetBy(dx: -stepRadius(unit), dy: -stepRadius(unit))
        default: frame
        }
    }

    func stepRadius(_ unit: CGFloat) -> CGFloat { size.text * 0.75 * unit }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, squared = dx * dx + dy * dy
        let t = squared == 0 ? 0 : min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / squared, 0), 1)
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}

/// A capture and what's been done to it. The picture itself never changes, so everything can be undone.
public struct Drawing {
    private struct State: Equatable { var marks: [Mark] = [], crop: CGRect?, backdrop: Backdrop? }

    public let picture: CGImage
    /// Pixels in a point, so a line is as thick on a Retina capture as on any other.
    public let unit: CGFloat
    /// What backdrops made of pictures use, by `Fill.photo`. Not a change to undo: undo goes back to one of them.
    public var photos: [String: CGImage] = [:]
    private var now = State(), past: [State] = [], future: [State] = []

    public init(_ picture: CGImage, unit: CGFloat) { (self.picture, self.unit) = (picture, max(unit, 1)) }

    public var bounds: CGRect { CGRect(x: 0, y: 0, width: picture.width, height: picture.height) }
    public var marks: [Mark] { now.marks }
    public var crop: CGRect? { now.crop }
    public var backdrop: Backdrop? { now.backdrop }
    var photo: CGImage? { backdrop?.fill.photo.flatMap { photos[$0] } }
    public var shown: CGRect { crop ?? bounds }
    public var isEdited: Bool { now != State() }
    public func isSame(as other: Drawing) -> Bool { now == other.now }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// Adds the mark, or puts it in place of the one it was.
    public mutating func put(_ mark: Mark) {
        change { state in
            if let i = state.marks.firstIndex(where: { $0.id == mark.id }) { state.marks[i] = mark } else { state.marks.append(mark) }
        }
    }

    public mutating func remove(_ id: Mark.ID) { change { $0.marks.removeAll { $0.id == id } } }

    /// Nil, or all of it, shows the whole picture again.
    public mutating func crop(to area: CGRect?) {
        let all = bounds, area = area.map { $0.integral.intersection(all) }
        change { $0.crop = area == all || area?.isEmpty == true ? nil : area }
    }

    /// `continuing` a slide of the same slider, all of which is undone at once.
    public mutating func stand(on backdrop: Backdrop?, continuing: Bool = false) {
        if continuing { now.backdrop = backdrop } else { change { $0.backdrop = backdrop } }
    }

    private mutating func change(_ edit: (inout State) -> Void) {
        let before = now
        edit(&now)
        if now != before { (past, future) = (past + [before], []) }
    }

    public mutating func undo() {
        guard let last = past.popLast() else { return }
        future.append(now)
        now = last
    }

    public mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(now)
        now = next
    }

    /// The front mark there. What hides things is behind everything else, as it's drawn.
    public func mark(at point: CGPoint) -> Mark? {
        let under = marks.filter { $0.isUnder(point, unit: unit) }
        return under.last { !$0.tool.hides } ?? under.last
    }
}
