import Foundation

/// How a companion has been looked after. It only ever gets peckish or bored: nothing here can go badly wrong.
public struct Care: Codable, Equatable, Sendable {
    public var name: String
    public private(set) var stars = 0
    /// What it has on. Optional, so what was saved before there was a wardrobe still opens.
    var worn: [Wearable]?
    /// Which of its coats, the first when it hasn't been chosen.
    public var coat: Int?
    var fed: Date
    var played: Date
    /// When it was last wide awake. Optional, like the diary, so what was saved before them still opens.
    var rested: Date?
    public private(set) var diary: Diary?

    public init(name: String, now: Date = Date()) {
        self.name = name
        (fed, played, rested) = (now, now, now)
    }

    public var wearing: [Wearable] { worn ?? [] }

    /// Puts it on in place of whatever was there, or takes it off.
    public mutating func toggle(_ one: Wearable) {
        worn = wearing.contains(one) ? wearing.filter { $0 != one } : wearing.filter { $0.place != one.place } + [one]
    }

    public mutating func wear(only outfit: [Wearable]) { worn = outfit }

    public enum Mood: Equatable, Sendable { case fine, peckish, bored }

    public func mood(at now: Date = Date()) -> Mood {
        if now.timeIntervalSince(fed) > 5 * 3600 { return .peckish }
        return now.timeIntervalSince(played) > 3 * 3600 ? .bored : .fine
    }

    // How full its rings are. Food and fun are down to a third when it asks.
    public func food(at now: Date = Date()) -> Double { Self.left(since: fed, of: 7.5, at: now) }
    public func fun(at now: Date = Date()) -> Double { Self.left(since: played, of: 4.5, at: now) }
    public func energy(at now: Date = Date()) -> Double { Self.left(since: rested ?? now, of: 12, at: now) }
    private static func left(since then: Date, of hours: Double, at now: Date) -> Double {
        min(1, max(0.05, 1 - now.timeIntervalSince(then) / (hours * 3600)))
    }

    /// Twenty minutes asleep make up for twelve hours awake.
    public mutating func doze(_ seconds: TimeInterval, at now: Date = Date()) {
        let since = max(rested ?? now, now.addingTimeInterval(-12 * 3600))
        rested = min(now, since.addingTimeInterval(max(0, seconds) * 36))
    }

    public mutating func note(_ moment: Diary.Moment, at now: Date = Date()) { diary = diary ?? Diary(); diary?.note(moment, at: now) }

    public var wantsToPlay: Bool { Date().timeIntervalSince(played) > 3 * 3600 }

    /// Three stars for a meal it wanted; a snack in between is only a snack.
    public mutating func feed(at now: Date = Date(), today: inout StarDay) {
        if mood(at: now) == .peckish { stars += today.earn(3, at: now) }
        fed = now
    }

    /// Three for a game it wanted.
    public mutating func play(at now: Date = Date(), today: inout StarDay) {
        if now.timeIntervalSince(played) > 3 * 3600 { stars += today.earn(3, at: now) }
        played = now
    }

    public mutating func earn(for deed: Deed, at now: Date = Date(), today: inout StarDay) {
        if today.counts(deed, at: now) { stars += today.earn(deed.stars, at: now) }
    }
}

/// What one of them has done with the person: how often in all, how often today, and when last.
public struct Diary: Codable, Equatable, Sendable {
    public enum Moment: String, CaseIterable, Sendable { case fed, played, stroked, rested, carried, worked }

    struct Entry: Codable, Equatable, Sendable { var total = 0, today = 0, last = Date.distantPast }
    private var entries: [String: Entry] = [:]

    public init() {}

    mutating func note(_ moment: Moment, at now: Date) {
        var entry = entries[moment.rawValue] ?? Entry()
        entry.today = Calendar.current.isDate(entry.last, inSameDayAs: now) ? entry.today + 1 : 1
        (entry.total, entry.last) = (entry.total + 1, now)
        entries[moment.rawValue] = entry
    }

    public func total(_ moment: Moment) -> Int { entries[moment.rawValue]?.total ?? 0 }

    /// Today's, the latest first.
    public func today(at now: Date = Date()) -> [(moment: Moment, times: Int, last: Date)] {
        Moment.allCases.compactMap { moment in
            entries[moment.rawValue].flatMap { Calendar.current.isDate($0.last, inSameDayAs: now) ? (moment, $0.today, $0.last) : nil }
        }.sorted { $0.last > $1.last }
    }
}

/// The small things that earn a star or two, each only so often.
public enum Deed: String, Sendable {
    case stroke, carry, work, stretch, water, eyes, own

    var stars: Int { self == .stretch ? 2 : 1 }
    /// Times a day it counts.
    var most: Int { switch self { case .stroke: 5; case .carry: 3; case .work: .max; case .stretch, .water, .eyes, .own: 8 } }
    /// How long before it counts again.
    var gap: TimeInterval { switch self { case .stroke, .carry, .work: 0; case .stretch, .water, .eyes, .own: 15 * 60 } }
}

/// What the companions have earned today, together. There's a limit, so the wardrobe takes weeks rather than an afternoon.
public struct StarDay: Codable, Equatable, Sendable {
    public static let most = 30
    /// The most a day adds for coming after others.
    static let mostForDays = 5

    private var day = Date.distantPast
    private var earned = 0
    // Optional, so a day saved before they were counted still opens.
    private var days: Int?
    private var done: [String: Int]?
    private var last: [String: Date]?

    public init() {}

    public func earned(on now: Date) -> Int { Calendar.current.isDate(day, inSameDayAs: now) ? earned : 0 }

    /// Days in a row with a star, today's included once it has one.
    public func inARow(on now: Date) -> Int {
        Calendar.current.isDate(day, inSameDayAs: now) || follows(now) ? days ?? 0 : 0
    }

    /// Whether the last day with a star was the day before.
    private func follows(_ now: Date) -> Bool {
        Calendar.current.date(byAdding: .day, value: 1, to: day).map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false
    }

    fileprivate mutating func counts(_ deed: Deed, at now: Date) -> Bool {
        let before = last?[deed.rawValue]
        if let before, now.timeIntervalSince(before) < deed.gap { return false }
        let sofar = before.map { Calendar.current.isDate($0, inSameDayAs: now) } == true ? done?[deed.rawValue] ?? 0 : 0
        guard sofar < deed.most else { return false }
        done = (done ?? [:]).merging([deed.rawValue: sofar + 1]) { $1 }
        last = (last ?? [:]).merging([deed.rawValue: now]) { $1 }
        return true
    }

    /// How many of them it gets: fewer near the day's limit, more on the first of a day that follows another.
    fileprivate mutating func earn(_ stars: Int, at now: Date) -> Int {
        var extra = 0
        if !Calendar.current.isDate(day, inSameDayAs: now) {
            days = follows(now) ? (days ?? 1) + 1 : 1
            extra = min((days ?? 1) - 1, Self.mostForDays)
            (day, earned) = (now, 0)
        }
        let given = min(stars + extra, Self.most - earned)
        earned += given
        return given
    }
}

/// What a companion does next, given everything asked of it.
public enum Act: Equatable, Sendable {
    case sit, walk, work, leap, sleep, stretch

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
        switch self { case .sit: .sit; case .walk: .walk; case .work: .work; case .leap: .leap; case .sleep: .sleep; case .stretch: .stretch }
    }
}
