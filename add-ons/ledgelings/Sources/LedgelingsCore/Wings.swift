import CoreGraphics

/// Flying: it speeds up, slows down and turns rather than stopping dead. In points and seconds, from the ground up.
public struct Wings: Equatable, Sendable {
    public private(set) var x: CGFloat
    public private(set) var height: CGFloat
    public private(set) var velocity: CGVector
    /// Where it's off to. On the ground, that's where it lands.
    public var goal: CGPoint
    /// How high it goes on a long way.
    let cruise: CGFloat
    let fastest: CGFloat

    public init(x: CGFloat, height: CGFloat = 0, velocity: CGVector = .zero, to goal: CGPoint, cruise: CGFloat = 0, fastest: CGFloat = 420) {
        let most = Flight.fastest
        (self.x, self.height, self.goal, self.cruise, self.fastest) = (x, height, goal, cruise, fastest)
        self.velocity = CGVector(dx: min(max(velocity.dx, -most), most), dy: min(max(velocity.dy, -most), most))
    }

    /// Moves it on. True once it has landed.
    public mutating func step(_ seconds: Double, between walls: ClosedRange<CGFloat>, under ceiling: CGFloat) -> Bool {
        let time = CGFloat(min(seconds, 1 / 20))
        let across = min(max(goal.x, walls.lowerBound), walls.upperBound) - x
        let up = min(max(goal.y, 0) + min(cruise, abs(across) * 0.6), ceiling) - height
        let far = hypot(across, up)
        if goal.y <= 0, height < 3, abs(across) < 4 { (x, height, velocity) = (x + across, 0, .zero); return true }
        // Never so slow that it doesn't arrive.
        let speed = far > 0 ? max(40, fastest * min(1, far / 110)) / far : 0
        let change = min(1, 6 * time)
        velocity.dx += (across * speed - velocity.dx) * change
        velocity.dy += (up * speed - velocity.dy) * change
        x += abs(across) < abs(velocity.dx * time) && velocity.dx * across > 0 ? across : velocity.dx * time
        height = min(max(0, height + velocity.dy * time), max(0, ceiling))
        if !walls.contains(x) { x = min(max(x, walls.lowerBound), walls.upperBound); velocity.dx *= -0.4 }
        return false
    }
}
