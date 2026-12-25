import Foundation

/// How a companion has been looked after. It only ever gets peckish or bored: nothing here can go badly wrong.
public struct Care: Codable, Equatable, Sendable {
    public var name: String
    public private(set) var stars = 0
    var fed: Date
    var played: Date

    public init(name: String, now: Date = Date()) {
        self.name = name
        (fed, played) = (now, now)
    }

    public enum Mood: Equatable, Sendable { case fine, peckish, bored }

    public func mood(at now: Date = Date()) -> Mood {
        if now.timeIntervalSince(fed) > 5 * 3600 { return .peckish }
        return now.timeIntervalSince(played) > 3 * 3600 ? .bored : .fine
    }

    /// A star for a meal it wanted; a snack in between is only a snack.
    public mutating func feed(at now: Date = Date()) {
        if mood(at: now) == .peckish { stars += 1 }
        fed = now
    }

    public mutating func play(at now: Date = Date()) {
        if now.timeIntervalSince(played) > 3 * 3600 { stars += 1 }
        played = now
    }

    /// A star for each turn Claude finishes beside it.
    public mutating func sawWorkDone() { stars += 1 }
}

/// What a companion does next, given everything asked of it.
public enum Act: Equatable, Sendable {
    case sit, walk, work, leap, sleep

    /// Something just asked of it comes first, then Claude, then a nap; otherwise it pleases itself.
    public static func choose(asked: Act?, claude: ClaudeWatch.Work, napping: Bool, wandering: Bool, still: Bool) -> Act {
        // With Reduce Motion on it doesn't travel.
        if let asked { return still && (asked == .walk || asked == .leap) ? .sit : asked }
        switch claude {
        case .working: return .work
        case .asking: return .sit
        case .idle: return napping ? .sleep : wandering && !still ? .walk : .sit
        }
    }

    public var pose: Companion.Pose {
        switch self { case .sit: .sit; case .walk: .walk; case .work: .work; case .leap: .leap; case .sleep: .sleep }
    }
}
