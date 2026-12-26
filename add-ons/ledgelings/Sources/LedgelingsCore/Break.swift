import Foundation

/// Something good for the person at the Mac, which the companion asks for now and then and does along with them.
public enum Nudge: String, CaseIterable, Sendable {
    case stretch, eyes, water, own

    public var title: String { switch self { case .stretch: "Stretch"; case .eyes: "Rest your eyes"; case .water: "Drink some water"; case .own: "Your own" } }
    public var symbol: String { switch self { case .stretch: "figure.flexibility"; case .eyes: "eye"; case .water: "drop.fill"; case .own: "bell.fill" } }
    public var question: String {
        switch self {
        case .stretch: "Stretch with me? Click me."
        case .eyes: "Rest your eyes? Click me."
        case .water: "Time for water? Click me."
        // Whoever wrote it knows what it says.
        case .own: "A reminder. Click me."
        }
    }
    public var deed: Deed { switch self { case .stretch: .stretch; case .eyes: .eyes; case .water: .water; case .own: .own } }
    public var thanks: String { switch self { case .stretch: "Much better."; case .eyes: "Good as new."; case .water: "Aah."; case .own: "Done." } }

    /// What to do, and when to start doing it.
    private var steps: [(from: TimeInterval, line: String)] {
        switch self {
        case .stretch: [(0, "Up you get, if you can."), (6, "Reach for the ceiling."), (14, "Now roll your shoulders."), (22, "And let go.")]
        case .eyes: [(0, "Look at something far away."), (10, "Keep looking."), (17, "Blink a few times.")]
        case .water: [(0, "Cheers!")]
        case .own: [(0, "Good.")]
        }
    }
    public var lasts: TimeInterval { switch self { case .stretch: 30; case .eyes: 20; case .water: 5; case .own: 2 } }
    public func line(after seconds: TimeInterval) -> String { steps.last { $0.from <= seconds }?.line ?? steps[0].line }
}

/// When to ask for one.
public struct Break: Equatable, Sendable {
    /// How long it waits for a click before letting it go until the next time.
    public static let waits: TimeInterval = 120
    /// Away this long was a break already.
    static let away: TimeInterval = 300

    var since: Date
    public private(set) var asked: Date?

    public init(now: Date = Date()) { since = now }

    public enum News: Equatable, Sendable { case none, ask, letGo }

    /// Call it now and then. `idle` is how long since the person touched the Mac.
    public mutating func check(at now: Date = Date(), every: TimeInterval, idle: TimeInterval, busy: Bool) -> News {
        if let asked {
            guard now.timeIntervalSince(asked) >= Self.waits else { return .none }
            self = Break(now: now)
            return .letGo
        }
        if idle >= Self.away { since = now }
        guard now.timeIntervalSince(since) >= every, !busy else { return .none }
        asked = now
        return .ask
    }
}
