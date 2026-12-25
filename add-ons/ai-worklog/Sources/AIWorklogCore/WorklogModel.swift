import Foundation
import LedgeKit

/// What's saved in Ledge's settings. The counts are in the ledger, in the add-on's own folder.
public struct Saved: Codable, Sendable, Equatable {
    /// What the person pays for AI plans, in dollars a month.
    public var planPrice: Double?
    public var countsCommits = false
    /// The hour the day's summary shows in the notch; nil is never.
    public var tellAt: Int?
    /// The last day it did, so it's once a day.
    public var toldOn: String?
    /// Badge tiers already shown in the notch; nil before the first read, whose badges are old news.
    public var toldBadges: Set<String>?
    public init() {}
}

/// Everything the surfaces show, built from the ledger and what the person did.
public struct WorklogModel: Sendable {
    public static let tellChoices = Array(17...23)

    public var saved: Saved
    public var ledger: Ledger
    public var isReading = false
    public var readAt: Date?
    /// Something that went wrong on this Mac, like counts that couldn't be saved.
    public var problem: String?

    enum Period: String, CaseIterable { case today, week, all }
    var period = Period.today
    var showsDays = false
    var openDay: String?
    var showsBadges = false
    var openBadge: String?

    public init(saved: Saved = Saved(), ledger: Ledger = Ledger()) {
        self.saved = saved
        self.ledger = ledger
    }

    // MARK: What the person did

    /// Whether to read the sessions again.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        switch (event.control, event.action) {
        case ("refresh", .pressed): return true
        case ("days", .pressed):
            showsDays = true
            openDay = event.item
        case ("badges", .pressed): showsBadges = true
        case (let id, .pressed) where id.hasPrefix("badge-"): openBadge = String(id.dropFirst(6))
        case (let id, .pressed) where id.hasPrefix("open-"): if ledger.days[String(id.dropFirst(5))] != nil { openDay = String(id.dropFirst(5)) }
        case (PageScreen.backControl, .pressed):
            if openDay != nil { openDay = nil } else if openBadge != nil { openBadge = nil } else { (showsDays, showsBadges) = (false, false) }
        case ("plan", .edited(let text)), ("plan", .ended(let text)):
            let number = text.trimmingCharacters(in: .whitespaces).replacing("$", with: "").replacing(",", with: "")
            if number.isEmpty { saved.planPrice = nil }
            else if let price = Double(number), price.isFinite, (0...100_000).contains(price) { saved.planPrice = price > 0 ? price : nil }
            else { problem = "The plan's price has to be a number, like 200." }
        case ("commits", .toggled(let on)):
            saved.countsCommits = on
            return on
        case ("tell", .picked(let hour)): saved.tellAt = Int(hour).flatMap { Self.tellChoices.contains($0) ? $0 : nil }
        case (_, .pressed): if let period = Period(rawValue: event.control) { self.period = period }
        default: break
        }
        return false
    }

    // MARK: Adding up

    /// The days of a period up to today, and how many the plan was paid for.
    func days(in period: Period, now: Date) -> (keys: [String], count: Int) {
        let today = Ledger.key(now)
        let first = switch period {
        case .today: today
        case .week: Ledger.key(Calendar.current.dateInterval(of: .weekOfYear, for: now)?.start ?? now)
        case .all: ledger.days.keys.min() ?? today
        }
        let count = Ledger.date(first).map { (Ledger.calendar.dateComponents([.day], from: $0, to: now).day ?? 0) + 1 } ?? 1
        return (ledger.days.keys.filter { $0 >= first && $0 <= today }, max(count, 1))
    }

    func sum(_ period: Period, now: Date) -> Sum { Sum(days(in: period, now: now).keys.compactMap { ledger.days[$0] }) }

    /// Last week up to the same weekday, so a week that's just begun has a fair one to stand next to.
    func lastWeek(now: Date) -> Sum {
        let calendar = Calendar.current
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start, let from = calendar.date(byAdding: .day, value: -7, to: start),
              let to = calendar.date(byAdding: .day, value: -7, to: now) else { return Sum([]) }
        return Sum(ledger.days.filter { $0.key >= Ledger.key(from) && $0.key <= Ledger.key(to) }.values)
    }

    func badges(now: Date) -> [Badge] {
        Badge.all(ledger.days, planPrice: saved.planPrice, countsCommits: saved.countsCommits, now: now)
    }

    /// What the notch shows for tiers just reached.
    public struct News: Sendable {
        public var ids: [String]
        public var title: String
        public var message: String
        public var picture: Data
        public var tint: PageTint?
    }

    /// Tiers reached that the notch hasn't shown, the highest first in the picture. Call `shown` once it has; until
    /// then they come again. Those found by the first read are only remembered.
    public mutating func newBadges(now: Date) -> News? {
        let earned = badges(now: now).flatMap { badge in badge.steps.filter { $0.earned != nil }.map { (id: "\(badge.id)-\($0.tier.rawValue)", badge: badge, step: $0) } }
        guard let told = saved.toldBadges else {
            saved.toldBadges = Set(earned.map(\.id))
            return nil
        }
        let new = earned.filter { !told.contains($0.id) }
        guard let best = new.max(by: { $0.step.tier.rawValue < $1.step.tier.rawValue }) else { return nil }
        let one = new.count == 1
        return News(ids: new.map(\.id), title: one ? "\(best.step.tier.name) badge: \(best.badge.title)" : "\(new.count) new badge tiers",
                    message: one ? "\(best.step.goal). \(best.badge.detail)" : new.map { "\($0.badge.title) \($0.step.tier.name)" }.joined(separator: ", "),
                    picture: Medal.image(best.badge.symbol, tier: best.step.tier, size: 84), tint: best.step.tier.tint)
    }

    public mutating func shown(_ news: News) { saved.toldBadges?.formUnion(news.ids) }

    // MARK: The day's summary

    /// When to look at the clock for the day's summary; nil when it's off.
    public func nextTell(now: Date) -> Date? {
        guard let hour = saved.tellAt else { return nil }
        let calendar = Calendar.current
        guard let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) else { return nil }
        return saved.toldOn != Ledger.key(now) && now < today ? today
            : calendar.date(byAdding: .day, value: 1, to: today)
    }

    /// The day's summary if it's due now, once a day and up to two hours late, for a Mac that was asleep. A day without
    /// AI has nothing to say.
    public mutating func tell(now: Date) -> (title: String, message: String)? {
        let today = Ledger.key(now), hour = Calendar.current.component(.hour, from: now)
        guard let at = saved.tellAt, saved.toldOn != today, (at..<at + 2).contains(hour) else { return nil }
        saved.toldOn = today
        let sum = sum(.today, now: now)
        guard !sum.isEmpty else { return nil }
        // The first days would all be records.
        let before = ledger.days.filter { $0.key < today }.values
        let isRecord = before.count >= 7 && before.allSatisfy { Sum([$0]).minutes < sum.minutes }
        return ("\(hours(sum.minutes)) with AI today" + (isRecord ? ", a record" : ""), "\(money(sum.cost)) at API prices · \(counted(sum.prompts, "prompt"))")
    }
}
