import CoreGraphics

/// A throw: up, off the walls, and down in smaller and smaller bounces. In points and seconds, from the ground up.
public struct Flight: Equatable, Sendable {
    public private(set) var x: CGFloat
    public private(set) var height: CGFloat
    public private(set) var velocity: CGVector

    static let gravity: CGFloat = 2600
    static let fastest: CGFloat = 2400

    public init(x: CGFloat, height: CGFloat, velocity: CGVector = .zero) {
        (self.x, self.height) = (x, height)
        self.velocity = CGVector(dx: min(max(velocity.dx, -Self.fastest), Self.fastest), dy: min(max(velocity.dy, -Self.fastest), Self.fastest))
    }

    /// Moves it on. True once it has landed for good.
    public mutating func step(_ seconds: Double, between walls: ClosedRange<CGFloat>, under ceiling: CGFloat) -> Bool {
        let time = CGFloat(min(seconds, 1 / 20))
        velocity.dy -= Self.gravity * time
        x += velocity.dx * time
        height += velocity.dy * time
        if !walls.contains(x) {
            x = min(max(x, walls.lowerBound), walls.upperBound)
            velocity.dx *= -0.6
        }
        if height > ceiling { height = ceiling; velocity.dy = min(0, velocity.dy) }
        guard height <= 0 else { return false }
        height = 0
        velocity = CGVector(dx: velocity.dx * 0.7, dy: -velocity.dy * 0.45)
        guard velocity.dy < 160 else { return false }
        velocity = .zero
        return true
    }
}
