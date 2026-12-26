import Foundation

/// Something it says without being asked.
public enum Remark: String, CaseIterable, Sendable {
    case itself, morning, back, late, hot, battery

    public var title: String {
        switch self {
        case .itself: "When it wants something"
        case .morning: "Good morning"
        case .back: "Welcome back"
        case .late: "Late nights"
        case .hot: "Hot Mac"
        case .battery: "Low battery"
        }
    }
    public var detail: String {
        switch self {
        case .itself: "Peckish, or up for a game."
        case .morning: "The first time it sees you, before noon."
        case .back: "After a quarter of an hour away."
        case .late: "Once a night, after half past eleven."
        case .hot: "When it's warm enough to slow down."
        case .battery: "Once, at 20%."
        }
    }
}

/// When to say which. Each has its own reason not to say it twice.
public struct Chat: Equatable, Sendable {
    static let away: TimeInterval = 15 * 60

    private var wasAway = false
    private var said: [Remark: Date] = [:]
    private var wanted = Care.Mood.fine
    private var wasHot = false

    public init() {}

    /// Call it now and then. `idle` is how long since the person touched the Mac.
    public mutating func check(at now: Date, idle: TimeInterval, mood: Care.Mood, hot: Bool, calendar: Calendar = .current) -> Remark? {
        if idle >= Self.away { wasAway = true }
        guard idle < 60 else { return nil }
        // Late runs past midnight, so it's one night either side of it.
        let clock = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let returned = wasAway, newlyWants = mood != wanted && mood != .fine, newlyHot = hot && !wasHot
        (wasAway, wanted, wasHot) = (false, mood, hot)
        if (5 * 60..<12 * 60).contains(clock), said[.morning].map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true { return note(.morning, now) }
        if newlyHot { return note(.hot, now) }
        if clock >= 23 * 60 + 30 || clock < 4 * 60, said[.late].map({ now.timeIntervalSince($0) > 8 * 3600 }) ?? true { return note(.late, now) }
        if returned { return note(.back, now) }
        return newlyWants ? note(.itself, now) : nil
    }

    private mutating func note(_ remark: Remark, _ now: Date) -> Remark { said[remark] = now; return remark }
}
