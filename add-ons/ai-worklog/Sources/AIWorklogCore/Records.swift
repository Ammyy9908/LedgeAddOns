import Foundation
import LedgeKit

/// A best or a habit, worked out from the days each time.
struct Record: Equatable {
    var id: String
    var title: String
    var value: String

    static func all(_ days: [String: Day], now: Date, calendar: Calendar = .current) -> [Record] {
        let today = Ledger.key(now)
        let past = days.filter { $0.key <= today && !$0.value.minutes.stretches.isEmpty }.sorted { $0.key < $1.key }
        let sums = past.map { (day: $0.key, sum: Sum([$0.value])) }
        guard !sums.isEmpty else { return [] }
        /// The first day with the most of something.
        func best<Value: Comparable>(_ value: (Sum) -> Value) -> (day: String, sum: Sum) {
            sums.reduce(sums[0]) { value($1.sum) > value($0.sum) ? $1 : $0 }
        }

        var weeks: [Date: Int] = [:], weekdays: [Int: Int] = [:], hoursOfDay = [Int](repeating: 0, count: 24), nights = 0
        for (key, day) in past {
            guard let date = Ledger.date(key) else { continue }
            let stretches = day.minutes.stretches, minutes = stretches.map(\.count).reduce(0, +)
            if let week = calendar.dateInterval(of: .weekOfYear, for: date)?.start { weeks[week, default: 0] += minutes }
            weekdays[calendar.component(.weekday, from: date), default: 0] += minutes
            for minute in stretches.joined() { hoursOfDay[minute / 60] += 1 }
            // Up to 5 AM is still the night before; after that it's an early start.
            if let first = stretches.first, first.lowerBound < 300 { nights += 1 }
        }

        let longest = best(\.minutes), stretch = best(\.longest), cost = best(\.cost), prompts = best(\.prompts)
        let (streaks, run) = Badge.streaks(sums, today: today)
        var records = [
            Record(id: "day", title: "Longest day", value: "\(hours(longest.sum.minutes)) · \(dayLabel(longest.day))"),
            Record(id: "stretch", title: "Longest stretch", value: "\(hours(stretch.sum.longest)) · \(dayLabel(stretch.day))"),
        ]
        if let week = weeks.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) {
            records.append(Record(id: "week", title: "Longest week", value: "\(hours(week.value)) · from \(dayLabel(Ledger.key(week.key)))"))
        }
        let most = Int(streaks.map(\.value).max() ?? 0)
        records.append(Record(id: "streak", title: "Days in a row", value: "\(Int(run)) now · best \(most)"))
        if cost.sum.cost > 0 {
            records.append(Record(id: "cost", title: "Dearest day", value: "\(money(cost.sum.cost)) · \(dayLabel(cost.day))"))
        }
        if prompts.sum.prompts > 0 {
            records.append(Record(id: "prompts", title: "Most prompts", value: "\(prompts.sum.prompts.formatted()) · \(dayLabel(prompts.day))"))
        }
        if let hour = hoursOfDay.indices.max(by: { (hoursOfDay[$0], $1) < (hoursOfDay[$1], $0) }),
           let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) {
            records.append(Record(id: "hour", title: "Busiest hour", value: "From " + time.formatted(.dateTime.hour())))
        }
        if let weekday = weekdays.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) {
            records.append(Record(id: "weekday", title: "Busiest weekday", value: "\(calendar.weekdaySymbols[weekday.key - 1]) · \(hours(weekday.value))"))
        }
        records.append(Record(id: "nights", title: "Past midnight", value: counted(nights, "night")))
        return records
    }
}
