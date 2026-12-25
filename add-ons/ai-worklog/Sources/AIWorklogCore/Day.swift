import Foundation

/// The minutes of a day something happened in. Kept as marks, so sessions running side by side count once, and
/// reading the same line twice changes nothing.
struct Minutes: Codable, Sendable, Equatable {
    /// A longer silence than this is a break.
    static let breakAfter = 15

    private var bits = [UInt64](repeating: 0, count: 23)

    init() {}
    init(from decoder: any Decoder) throws {
        let saved = try decoder.singleValueContainer().decode([UInt64].self)
        if saved.count == bits.count { bits = saved }
    }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bits)
    }

    mutating func mark(_ minute: Int) {
        guard (0..<1440).contains(minute) else { return }
        bits[minute / 64] |= 1 << UInt64(minute % 64)
    }

    /// The stretches without a break, first and last minute included.
    var stretches: [ClosedRange<Int>] {
        var found: [ClosedRange<Int>] = []
        for minute in 0..<1440 where bits[minute / 64] & (1 << UInt64(minute % 64)) != 0 {
            if let last = found.last, minute - last.upperBound <= Self.breakAfter {
                found[found.count - 1] = last.lowerBound...minute
            } else {
                found.append(minute...minute)
            }
        }
        return found
    }
}

/// One day's counts, and nothing anyone wrote.
struct Day: Codable, Sendable, Equatable {
    var minutes = Minutes()
    var prompts = 0
    /// By ``Rate/key``.
    var tokens: [String: Tokens] = [:]
    var added = 0
    var removed = 0
    var commits = 0
    var commitsWithAI = 0

    var isEmpty: Bool { self == Day() }
}

/// A day, a week or everything, added up.
struct Sum: Equatable {
    var minutes = 0
    var longest = 0
    var prompts = 0
    var tokens = 0
    /// Those read from the cache, and those the models wrote.
    var cached = 0
    var written = 0
    var added = 0
    var removed = 0
    var commits = 0
    var commitsWithAI = 0
    var cost = 0.0
    /// The model that wrote the most.
    var topModel: String?
    var topWritten = 0
    /// Models with no price in this version, by name.
    var unpriced: [String] = []

    var isEmpty: Bool { minutes == 0 && prompts == 0 && tokens == 0 && commits == 0 }

    init(_ days: some Sequence<Day>) {
        var byModel: [String: Int] = [:], unknown = Set<String>()
        for day in days {
            let lengths = day.minutes.stretches.map(\.count)
            minutes += lengths.reduce(0, +)
            longest = max(longest, lengths.max() ?? 0)
            prompts += day.prompts
            added += day.added
            removed += day.removed
            commits += day.commits
            commitsWithAI += day.commitsWithAI
            for (key, used) in day.tokens {
                let rate = Rate(key: key)
                tokens += used.total
                cached += used.cacheRead
                written += used.output
                byModel[rate.name, default: 0] += used.output
                if let dollars = rate.cost(used) { cost += dollars } else if used.total > 0 { unknown.insert(rate.name) }
            }
        }
        if let top = byModel.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { (topModel, topWritten) = (top.key, top.value) }
        unpriced = unknown.sorted()
    }
}
