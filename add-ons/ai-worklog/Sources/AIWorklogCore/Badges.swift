import Foundation
import LedgeKit

enum Tier: Int, CaseIterable {
    case bronze = 1, silver, gold, platinum
    var name: String { ["Bronze", "Silver", "Gold", "Platinum"][rawValue - 1] }
    /// The nearest colour Ledge has; nil is white.
    var tint: PageTint? { [.orange, nil, .yellow, .blue][rawValue - 1] }
}

/// One thing to be good at, in four tiers. Worked out from the days each time, so past days count and nothing extra
/// is saved.
struct Badge: Equatable {
    struct Step: Equatable {
        var tier: Tier
        /// "10 h".
        var goal: String
        /// The day it was reached; nil until it is.
        var earned: String?
        /// How far along, 0 to 1.
        var share: Double
    }

    var id: String
    var title: String
    var symbol: String
    /// What it's for, in a sentence.
    var detail: String
    /// What there is so far: "8.6 h".
    var have: String
    var steps: [Step]
    /// Counted only with a setting on: what to do about it.
    var hint: String?

    var tier: Tier? { steps.last { $0.earned != nil }?.tier }
    var next: Step? { steps.first { $0.earned == nil } }
    /// "8.6 h of 12 h", or that there's nothing left.
    var progress: String { hint ?? next.map { "\(have) of \($0.goal)" } ?? "All four tiers" }

    /// The same, short enough to go under a medal: "8.6/12 h".
    var short: String { hint != nil ? "In Settings" : next.map { "\(have.prefix { $0 != " " })/\($0.goal)" } ?? have }

    /// Every badge. One that needs a setting is there without it, locked.
    static func all(_ days: [String: Day], planPrice: Double?, countsCommits: Bool, now: Date) -> [Badge] {
        let today = Ledger.key(now)
        let past = days.filter { $0.key <= today }.sorted { $0.key < $1.key }
        let sums = past.map { (day: $0.key, sum: Sum([$0.value])) }

        /// `values` is what was reached by each day, `have` what counts towards the next tier.
        func badge(_ id: String, _ title: String, _ symbol: String, _ detail: String, _ goals: [Double], values: [(day: String, value: Double)],
                   have: Double? = nil, hint: String? = nil, text: (Double) -> String) -> Badge {
            let have = have ?? values.map(\.value).max() ?? 0
            return Badge(id: id, title: title, symbol: symbol, detail: detail, have: text(have), steps: zip(Tier.allCases, goals).map { tier, goal in
                Step(tier: tier, goal: text(goal), earned: values.first { $0.value >= goal }?.day, share: min(max(have / goal, 0), 1))
            }, hint: hint)
        }
        func each(_ value: (Sum) -> Double) -> [(day: String, value: Double)] { sums.map { ($0.day, value($0.sum)) } }
        func running(_ value: (Sum) -> Double) -> [(day: String, value: Double)] {
            var total = 0.0
            return sums.map { total += value($0.sum); return ($0.day, total) }
        }
        /// Rounded down, so 9.96 hours never reads as the 10 it isn't.
        func number(_ value: Double) -> String {
            (value < 10 ? (value * 10).rounded(.down) / 10 : value.rounded(.down)).formatted(.number.locale(american))
        }
        func inHours(_ value: Double) -> String { number(value) + " h" }

        let (streaks, run) = streaks(sums, today: today)
        var worked = 0.0
        // Up to 5 AM is still the night before; after that it's an early start.
        let nights = past.map { key, day -> (day: String, value: Double) in
            if let first = day.minutes.stretches.first, first.lowerBound < 300 { worked += 1 }
            return (key, worked)
        }
        var month = "", spent = 0.0
        let months = sums.map { day, sum -> (day: String, value: Double) in
            if month != day.prefix(7) { (month, spent) = (String(day.prefix(7)), 0) }
            spent += sum.cost
            return (day, spent / max(planPrice ?? .infinity, 1))
        }
        // This month's share: the plan is paid again every month.
        let share = months.last.map { today.hasPrefix($0.day.prefix(7)) ? $0.value : 0 } ?? 0

        return [
            badge("hours", "Clocked in", "clock.fill", "Hours with AI, all together.", [10, 50, 100, 500], values: running { Double($0.minutes) / 60 }, text: inHours),
            badge("streak", "On a roll", "flame.fill", "Days in a row with AI.", [3, 7, 14, 30], values: streaks, have: run) { number($0) + " days" },
            badge("day", "Long day", "sun.max.fill", "The most hours in one day.", [4, 6, 8, 12], values: each { Double($0.minutes) / 60 }, text: inHours),
            badge("stretch", "No breaks", "bolt.fill", "The longest stretch without 15 quiet minutes.", [1, 2, 4, 6], values: each { Double($0.longest) / 60 }, text: inHours),
            badge("nights", "Past midnight", "moon.stars.fill", "Nights you were still at it after midnight.", [1, 5, 20, 50], values: nights) {
                number($0) + ($0 == 1 ? " night" : " nights")
            },
            badge("cost", "Pricey day", "dollarsign", "The dearest day at API prices.", [25, 100, 250, 500], values: each(\.cost)) { "$" + number($0) },
            badge("prompts", "Chatty day", "text.bubble.fill", "The most prompts in one day.", [25, 100, 200, 400], values: each { Double($0.prompts) }, text: number),
            badge("lines", "Rewrites", "plus.forwardslash.minus", "Lines added and removed, all together.", [1_000, 10_000, 50_000, 100_000],
                  values: running { Double($0.added + $0.removed) }, text: number),
            badge("commits", "Co-written", "arrow.triangle.branch", "Commits written with AI.", [10, 100, 500, 1_000], values: countsCommits ? running { Double($0.commitsWithAI) } : [],
                  hint: countsCommits ? nil : "Turn on Count commits", text: number),
            badge("plan", "Paid off", "creditcard.fill", "One month's work at API prices, against your plan.", [1, 2, 5, 10], values: planPrice == nil ? [] : months,
                  have: planPrice == nil ? 0 : share, hint: planPrice == nil ? "Set your plan's price" : nil) { number($0) + "×" },
        ]
    }

    /// How many days in a row each day made it, and the run still going.
    static func streaks(_ sums: [(day: String, sum: Sum)], today: String) -> (days: [(day: String, value: Double)], run: Double) {
        var streaks: [(day: String, value: Double)] = []
        for (day, sum) in sums where sum.minutes > 0 {
            let follows = streaks.last.map { dayAfter($0.day) == day } ?? false
            streaks.append((day, follows ? streaks[streaks.count - 1].value + 1 : 1))
        }
        // Today still has time, so a run that reached yesterday isn't over.
        return (streaks, streaks.last.map { $0.day == today || dayAfter($0.day) == today ? $0.value : 0 } ?? 0)
    }

    private static func dayAfter(_ key: String) -> String? {
        Ledger.date(key).flatMap { Ledger.calendar.date(byAdding: .day, value: 1, to: $0) }.map { Ledger.key($0) }
    }
}
