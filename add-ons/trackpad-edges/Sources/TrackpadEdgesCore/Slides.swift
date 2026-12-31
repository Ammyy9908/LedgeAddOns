/// A finger on the trackpad, in millimetres from its bottom left corner.
public struct Touch: Equatable, Sendable {
    public let id: Int
    public let x, y: Double

    public init(id: Int, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

public enum Edge: String, CaseIterable, Sendable { case left, top, right }

/// Turns touches into slides along an edge. One finger has to land in the strip at an edge and move along it; other
/// fingers may rest, but not move.
public struct Slides: Sendable {
    /// Measured on a MacBook Air: real slides began up to 13.4 mm in from the side and 11.8 mm from the top.
    static let strip = 14.0
    /// How far in a slide may wander before it ends.
    static let reach = 26.0
    static let start = 3.0
    static let step = 4.0
    /// Movement that still counts as resting.
    static let rest = 2.5
    /// Seconds after a key press in which a touch is a palm or thumb, not a slide.
    static let typing = 1.0

    private let width, height: Double
    public var size: (width: Double, height: Double) { (width, height) }
    /// Where each finger on the trackpad landed.
    private var landed: [Int: Touch] = [:]
    /// Fingers that already were a slide, or turned out to be something else. They count again once lifted.
    private var spent: Set<Int> = []
    private var slide: (finger: Int, edge: Edge, last: Double)?

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    /// Takes every finger now on the trackpad. Returns the steps slid since the last call: up and right are positive.
    /// `isAllowed` is false while a key has to be held and isn't.
    public mutating func moved(to touches: [Touch], sinceKey: Double, isAllowed: Bool = true) -> (edge: Edge, steps: Int)? {
        let down = Set(touches.map(\.id))
        landed = landed.filter { down.contains($0.key) }
        spent.formIntersection(down)
        for touch in touches where landed[touch.id] == nil { landed[touch.id] = touch }
        if let slide, !down.contains(slide.finger) { self.slide = nil }

        if slide == nil { begin(touches, isAllowed: isAllowed && sinceKey >= Self.typing) }
        guard let slide, let touch = touches.first(where: { $0.id == slide.finger }) else { return nil }
        guard isAllowed, depth(touch, slide.edge) <= Self.reach, !othersMoved(touches, than: touch.id) else {
            self.slide = nil
            return nil
        }
        let steps = Int((along(touch, slide.edge) - slide.last) / Self.step)
        guard steps != 0 else { return nil }
        self.slide?.last += Double(steps) * Self.step
        return (slide.edge, steps)
    }

    private mutating func begin(_ touches: [Touch], isAllowed: Bool) {
        for touch in touches where !spent.contains(touch.id) {
            guard let from = landed[touch.id] else { continue }
            let across = abs(touch.x - from.x), up = abs(touch.y - from.y)
            guard max(across, up) >= Self.start else { continue }
            spent.insert(touch.id)
            // In a corner, the way the finger moves says which edge was meant.
            let edges: [Edge] = up > across ? [.left, .right] : [.top]
            guard let edge = edges.first(where: { depth(from, $0) <= Self.strip }), isAllowed,
                  !othersMoved(touches, than: touch.id) else { continue }
            slide = (touch.id, edge, along(touch, edge))
            return
        }
    }

    private func othersMoved(_ touches: [Touch], than finger: Int) -> Bool {
        touches.contains { touch in
            guard touch.id != finger, let from = landed[touch.id] else { return false }
            return max(abs(touch.x - from.x), abs(touch.y - from.y)) > Self.rest
        }
    }

    private func along(_ touch: Touch, _ edge: Edge) -> Double { edge == .top ? touch.x : touch.y }

    private func depth(_ touch: Touch, _ edge: Edge) -> Double {
        switch edge {
        case .left: touch.x
        case .right: width - touch.x
        case .top: height - touch.y
        }
    }
}
