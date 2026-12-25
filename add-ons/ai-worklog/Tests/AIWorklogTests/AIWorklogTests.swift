import AppKit
import Foundation
import LedgeKit
import Testing
@testable import AIWorklogCore

// MARK: Sessions made up for the tests

private let noon = Ledger.calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
private func at(_ minutes: Int) -> String { noon.addingTimeInterval(Double(minutes) * 60).formatted(.iso8601).replacing("Z", with: ".123Z") }

private func reply(_ id: String, at minutes: Int = 0, model: String = "claude-opus-5-5", input: Int = 0, output: Int = 0, read: Int = 0,
                   write: Int = 0, hourWrite: Int = 0, speed: String = "standard") -> [String: Any] {
    ["type": "assistant", "timestamp": at(minutes), "requestId": "r" + id, "cwd": "/work", "message": ["id": id, "model": model, "usage": [
        "input_tokens": input, "output_tokens": output, "cache_read_input_tokens": read, "cache_creation_input_tokens": write + hourWrite,
        "cache_creation": ["ephemeral_5m_input_tokens": write, "ephemeral_1h_input_tokens": hourWrite], "speed": speed, "inference_geo": "global"]]]
}

private func user(_ id: String, at minutes: Int = 0, _ text: String = "Fix it", _ more: [String: Any] = [:]) -> [String: Any] {
    ["type": "user", "uuid": id, "timestamp": at(minutes), "message": ["content": text]].merging(more) { $1 }
}

private func codex(_ type: String, _ payload: [String: Any], at minutes: Int = 0) -> [String: Any] {
    ["type": type, "timestamp": at(minutes), "payload": payload]
}

private func ledger(_ lines: [String: Any]...) -> Ledger {
    var ledger = Ledger()
    for line in lines { ledger.addClaude(line) }
    return ledger
}

private let day = "2026-12-23"

/// A folder that goes away with the test.
private final class Folder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("worklog-" + UUID().uuidString)
    init() throws { try FileManager.default.createDirectory(at: url.appendingPathComponent("project"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func write(_ lines: [[String: Any]], to name: String, end: String = "\n") throws {
        let text = try lines.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined(separator: "\n") + end
        let file = url.appendingPathComponent("project/" + name + ".jsonl")
        if let handle = try? FileHandle(forWritingTo: file) { try handle.seekToEnd(); try handle.write(contentsOf: Data(text.utf8)); try handle.close() }
        else { try Data(text.utf8).write(to: file) }
    }
}

// MARK: Prices

@Test func aRequestCostsWhatTheAPIWouldCharge() throws {
    // Anthropic's worked example: 10,000 fresh, 40,000 cached and 15,000 written cost 34.8 cents on Opus 5.6.
    let opus = try #require(Rate(model: "claude-opus-5-6").cost(Tokens(input: 10_000, output: 15_000, cacheRead: 40_000)))
    #expect(abs(opus - 0.348) < 1e-9)
    let writes = try #require(Rate(model: "claude-opus-5-6").cost(Tokens(cacheWrite: 1_000_000, cacheWriteLong: 1_000_000)))
    #expect(abs(writes - 13) < 1e-9)
    #expect(Rate(model: "claude-opus-5-6", fast: true).cost(Tokens(output: 1_000_000)) == 40)
    #expect(try abs(#require(Rate(model: "claude-opus-5-6", us: true).cost(Tokens(output: 1_000_000))) - 22) < 1e-9)
}

@Test func longPromptsCostMoreWhereTheyDo() {
    let million = Tokens(input: 1_000_000, output: 1_000_000)
    #expect(Rate(model: "claude-haiku-5-5", prompt: 100_000).cost(million) == 0.6)
    #expect(Rate(model: "claude-haiku-5-5", prompt: 100_001).cost(million) == 3)
    #expect(Rate(model: "gpt-6-astra", prompt: 272_001).cost(million) == 95)
    #expect(Rate(model: "claude-opus-5-5", prompt: 900_000).long == false)
}

@Test func modelNamesAreReadHoweverTheyreWritten() {
    #expect(Rate.clean("claude-opus-4-5-20251101") == "claude-opus-4-5")
    #expect(Rate.clean("us.anthropic.claude-opus-4-5-20251101-v1:0") == "claude-opus-4-5")
    #expect(Rate.clean("claude-opus-5-6[1m]") == "claude-opus-5-6")
    #expect(Rate(model: "claude-opus-5-5").name == "Opus 5.5")
    #expect(Rate(model: "gpt-6.2-astra").name == "GPT-6.2 Astra")
    let rate = Rate(model: "gpt-6-astra", fast: true, us: true, prompt: 300_000)
    #expect(Rate(key: rate.key) == rate)
}

@Test func aModelWithoutAPriceIsNamedNotFree() {
    let sum = Sum(ledger(reply("a", output: 1_000_000), reply("b", model: "claude-next-9", output: 5)).days.values)
    #expect(sum.cost == 20)
    #expect(sum.unpriced == ["Next 9"])
}

// MARK: Claude Code

@Test func aReplyLoggedTwiceCountsOnce() {
    let ledger = ledger(reply("a", output: 10), reply("a", at: 1, output: 10), reply("b", output: 5))
    #expect(Sum(ledger.days.values).tokens == 15)
}

@Test func anEmptyCountDoesntHideTheRealOne() {
    #expect(Sum(ledger(reply("a"), reply("a", output: 10)).days.values).tokens == 10)
}

@Test func onlyWhatAPersonSentIsAPrompt() {
    let human = ["origin": ["kind": "human"]]
    let sum = Sum(ledger(user("1"), user("2", "<system-reminder>…", human), user("1"),
                         user("3", "<command-name>/clear"), user("4", "Continue", ["isMeta": true]), user("5", "Look here", ["isSidechain": true]),
                         user("6", "Done", ["origin": ["kind": "task-notification"]]), user("7", "", ["toolUseResult": ["stdout": "ok"]])).days.values)
    #expect(sum.prompts == 2)
}

@Test func linesComeFromEditsAndNewFiles() {
    let edit = ["toolUseResult": ["structuredPatch": [["lines": [" same", "-old", "+new", "+newer"]]]]]
    let create = ["toolUseResult": ["type": "create", "content": "one\ntwo\n", "structuredPatch": [[String: Any]]()] as [String: Any]]
    let sum = Sum(ledger(user("1", "", edit), user("1", "", edit), user("2", "", create)).days.values)
    #expect(sum.added == 4)
    #expect(sum.removed == 1)
}

@Test func brokenLinesAreSkipped() {
    let ledger = ledger([:], ["type": "assistant"], ["type": "user", "timestamp": "yesterday", "message": [:] as [String: Any]],
                        reply("a", model: "<synthetic>", output: 9), reply("b", output: -4))
    #expect(Sum(ledger.days.values).tokens == 0)
}

// MARK: Time

@Test func sessionsSideBySideCountOnceAndBreaksDont() {
    // 12:00 to 12:20 in two sessions, then a break, then one minute at 13:00.
    let sum = Sum(ledger(reply("a"), user("1", at: 1), reply("b", at: 10), user("2", at: 10), reply("c", at: 20), reply("d", at: 60)).days.values)
    #expect(sum.minutes == 22)
    #expect(sum.longest == 21)
    #expect(hours(42) == "42 min")
    #expect(hours(408) == "6.8 h")
}

// MARK: Codex

@Test func codexCountsTurnsItRanNotImportedOnes() {
    func used(_ id: String) -> [String: Any] { ["response_id": id, "usage": ["input_tokens": 100, "cached_input_tokens": 60, "cache_write_input_tokens": 10, "output_tokens": 5]] }
    func older(_ total: Int) -> [String: Any] {
        ["type": "token_count", "info": ["last_token_usage": ["input_tokens": 100, "cached_input_tokens": 60, "output_tokens": 5], "total_token_usage": ["total_tokens": total]]]
    }
    var ledger = Ledger(), place = Ledger.Place()
    ledger.addCodex(codex("response_item", ["type": "message", "role": "user"]), at: &place)
    ledger.addCodex(codex("event_msg", older(9)), at: &place)
    #expect(ledger.days.isEmpty)
    // Newer versions write each count twice, in two ways.
    ledger.addCodex(codex("turn_context", ["turn_id": "t", "model": "gpt-6-astra", "cwd": "/work"]), at: &place)
    ledger.addCodex(codex("token_usage_record", used("x")), at: &place)
    ledger.addCodex(codex("event_msg", older(105)), at: &place)
    #expect(ledger.days[day]?.prompts == 1)
    #expect(ledger.days[day]?.tokens["gpt-6-astra"] == Tokens(input: 30, output: 5, cacheRead: 60, cacheWrite: 10))

    var old = Ledger(), start = Ledger.Place()
    old.addCodex(codex("turn_context", ["turn_id": "t", "model": "gpt-6-astra"]), at: &start)
    for total in [105, 105, 210] { old.addCodex(codex("event_msg", older(total)), at: &start) }
    #expect(Sum(old.days.values).tokens == 210)
}

// MARK: Files

@Test func filesAreReadOnFromWhereTheyWere() throws {
    let folder = try Folder()
    var ledger = Ledger()
    func tokens() -> Int { ledger.read(claude: [folder.url], codex: [], now: noon); return Sum(ledger.days.values).tokens }
    try folder.write([reply("a", output: 1), ["type": "attachment"]], to: "one")
    // Still being written: its line has no end yet.
    try folder.write([reply("b", output: 10)], to: "one", end: "")
    #expect(tokens() == 1)
    try folder.write([], to: "one", end: "\n")
    #expect(tokens() == 11)
    #expect(tokens() == 11)
    // A resumed session starts with a copy of the old one.
    try folder.write([reply("a", output: 1), reply("b", output: 10), reply("c", output: 100)], to: "two")
    #expect(tokens() == 111)
    // Rewritten shorter, then deleted.
    try FileManager.default.removeItem(at: folder.url.appendingPathComponent("project/two.jsonl"))
    try folder.write([reply("c", output: 100)], to: "two")
    #expect(tokens() == 111)
    try FileManager.default.removeItem(at: folder.url)
    #expect(tokens() == 111)
    #expect(ledger.places.isEmpty)
}

@Test func aLineLongerThanAReadIsWhole() throws {
    let folder = try Folder()
    try folder.write([user("1", String(repeating: "x", count: 9 << 20)), reply("a", output: 7)], to: "long")
    var ledger = Ledger()
    ledger.read(claude: [folder.url], codex: [], now: noon)
    #expect(Sum(ledger.days.values).tokens == 7)
    #expect(Sum(ledger.days.values).prompts == 1)
}

@Test func theLedgerSurvivesSavingAndHoldsNoWords() throws {
    let made = ledger(user("1", "My secret plan"), reply("a", output: 3))
    let data = try JSONEncoder().encode(made)
    #expect(try JSONDecoder().decode(Ledger.self, from: data) == made)
    #expect(!String(decoding: data, as: UTF8.self).contains("secret"))
}

// MARK: Git

@Test func commitsCountOnceAndNeverGoDown() {
    let time = Int(noon.timeIntervalSince1970), s = "\u{1f}"
    let commits = GitLog.commits("""
        a\(s)\(time)\(s)me@x.com\(s)Claude Opus <noreply@anthropic.com>
        b\(s)\(time)\(s)me@x.com\(s)
        c\(s)\(time)\(s)noreply@github.com\(s)Claude <noreply@anthropic.com>
        a\(s)\(time)\(s)me@x.com\(s)Claude Opus <noreply@anthropic.com>
        nonsense
        """)
    var ledger = Ledger()
    ledger.addCommits(commits)
    ledger.addCommits([])
    ledger.addCommits(Array(commits.prefix(1)))
    #expect(ledger.days[day]?.commits == 2)
    #expect(ledger.days[day]?.commitsWithAI == 1)
}

// MARK: The model and what it draws

private func press(_ control: String, item: String? = nil) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.notchPage, control: control, action: .pressed, item: item)
}

private func words<Value: Encodable>(_ surface: Value) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    return String(decoding: try encoder.encode(surface), as: UTF8.self)
}

private func used() -> WorklogModel {
    var model = WorklogModel(ledger: ledger(user("1"), reply("a", at: 5, output: 1_000_000), reply("b", at: -3 * 1440, output: 500_000), reply("c", at: -40 * 1440, output: 500_000)))
    model.readAt = noon
    return model
}

@Test func periodsAddUpTheirDays() {
    let model = used()
    #expect(model.sum(.today, now: noon).cost == 20)
    #expect(model.sum(.all, now: noon).cost == 40)
    #expect(model.days(in: .today, now: noon).count == 1)
    #expect(model.days(in: .all, now: noon).count == 41)
}

@Test func thePlanIsSetAgainstTheCost() throws {
    var model = used()
    #expect(try !words(model.page(now: noon)).contains("Your plan"))
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "plan", action: .edited("$200")))
    #expect(model.saved.planPrice == 200)
    #expect(try words(model.page(now: noon)).contains("Saved $13.42"))
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "plan", action: .edited("lots")))
    #expect(model.saved.planPrice == 200)
    #expect(model.problem != nil)
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "plan", action: .edited("")))
    #expect(model.saved.planPrice == nil)
}

@Test func daysOpenAndClose() {
    var model = used()
    #expect(model.page(now: noon).screen.depth == 0)
    _ = model.handle(press("days"))
    #expect(model.page(now: noon).screen.id == "days")
    _ = model.handle(press("days", item: day))
    #expect(model.page(now: noon).screen.id == "day-" + day)
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page(now: noon).screen.id == "days")
    _ = model.handle(press(PageScreen.backControl))
    _ = model.handle(press("week"))
    #expect(model.page(now: noon).screen.id == "worklog-week")
}

/// Days back from ``day``, each with its minutes, prompts and output tokens at $20 a million.
private func days(_ list: [(back: Int, minutes: Int, prompts: Int, output: Int)]) -> [String: Day] {
    Dictionary(uniqueKeysWithValues: list.map { item in
        var made = Day()
        for minute in 0..<item.minutes { made.minutes.mark(minute) }
        made.prompts = item.prompts
        made.tokens = ["claude-opus-5-5": Tokens(output: item.output)]
        return (Ledger.key(noon.addingTimeInterval(Double(-item.back) * 86_400)), made)
    })
}

private func badge(_ id: String, _ days: [String: Day], plan: Double? = nil, commits: Bool = false, now: Date = noon) -> Badge {
    Badge.all(days, planPrice: plan, countsCommits: commits, now: now).first { $0.id == id }!
}

@Test func tiersCarryTheDayTheyWereReached() {
    let made = days([(9, 300, 100, 0), (2, 299, 5, 5_000_000), (1, 1, 5, 0), (0, 60, 5, 0)])
    #expect(badge("hours", made).steps[0].earned == "2026-12-22")
    #expect(badge("hours", made).progress == "11 h of 50 h")
    #expect(badge("hours", made).tier == .bronze)
    #expect(badge("prompts", made).steps[1].earned == "2026-12-14")
    #expect(badge("cost", made).steps[1].earned == "2026-12-21")
    #expect(badge("cost", days([(0, 1, 1, 4_999_999)])).tier == .bronze)
    #expect(badge("day", days([(0, 239, 0, 0)])).progress == "3.9 h of 4 h")
    #expect(badge("nights", made).steps[0].earned == "2026-12-14")
    #expect(badge("hours", days([(0, 1440, 0, 0), (1, 1440, 0, 0)])).tier == .bronze)
}

@Test func aStreakNeedsEveryDayAndLastsUntilTheDayIsOver() {
    let made = days([(9, 5, 0, 0), (8, 5, 0, 0), (7, 5, 0, 0), (5, 5, 0, 0), (2, 5, 0, 0), (1, 5, 0, 0)])
    #expect(badge("streak", made).steps[0].earned == "2026-12-16")
    #expect(badge("streak", made).progress == "2 days of 7 days")
    #expect(badge("streak", made, now: noon.addingTimeInterval(86_400)).have == "0 days")
}

@Test func thePlanIsPaidOffWithinOneMonth() {
    // $60 on November 30 and $60 on December 1 don't pay off $100; $40 more in December does.
    let split = days([(23, 1, 0, 3_000_000), (22, 1, 0, 3_000_000)])
    #expect(badge("plan", split, plan: 100).tier == nil)
    #expect(badge("plan", split, plan: 100).progress == "0.6× of 1×")
    #expect(badge("plan", split.merging(days([(3, 1, 0, 2_000_000)])) { $1 }, plan: 100).steps[0].earned == "2026-12-20")
    #expect(badge("plan", split).hint != nil)
    #expect(badge("commits", split).hint != nil)
    #expect(badge("commits", split, commits: true).hint == nil)
}

@Test func onlyNewTiersAreTold() {
    var model = WorklogModel(ledger: Ledger())
    model.ledger.days = days([(1, 700, 30, 0)])
    #expect(model.newBadges(now: noon) == nil)
    #expect(model.newBadges(now: noon) == nil)
    model.ledger.days = days([(1, 700, 30, 0), (0, 5, 100, 0)])
    // Not shown yet, so it comes again.
    #expect(model.newBadges(now: noon)?.title == "Silver badge: Chatty day")
    let news = model.newBadges(now: noon)!
    #expect(news.ids == ["prompts-2"])
    #expect((1...Surface.maximumPageImageBytes).contains(news.picture.count))
    model.shown(news)
    #expect(model.newBadges(now: noon) == nil)
    // A platinum among several is the one pictured.
    model.ledger.days = days([(1, 700, 30, 0), (0, 5, 100, 25_000_000)])
    #expect(model.newBadges(now: noon)?.title == "4 new badge tiers")
    #expect(model.newBadges(now: noon)?.tint == .blue)
}

@Test func medalsFitInAPage() {
    for back in [0, 3, 40] {
        let made = days((0..<back).map { ($0, 700, 150, 40_000_000) })
        for badge in Badge.all(made, planPrice: 20, countsCommits: true, now: noon) {
            let bytes = Medal.image(badge).count
            #expect((1...Surface.maximumPageImageBytes).contains(bytes), "\(badge.id) is \(bytes) bytes")
        }
    }
}

private var badgeSymbols: [String] { Badge.all([:], planPrice: nil, countsCommits: false, now: noon).map(\.symbol) }

@Test func recordsNameTheirDay() {
    // `days` starts each at midnight. December 23, 2026 is a Wednesday.
    var made = days([(9, 120, 1, 0), (2, 30, 1, 0), (1, 120, 1, 0), (0, 10, 1, 0)])
    var morning = Day()
    for minute in 540..<700 { morning.minutes.mark(minute) }
    made["2026-12-15"] = morning
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    let records = Dictionary(uniqueKeysWithValues: Record.all(made, now: noon, calendar: calendar).map { ($0.id, $0) })
    #expect(records["day"]?.value == "2.7 h · " + dayLabel("2026-12-15"))
    #expect(records["stretch"]?.value.hasPrefix("2.7 h") == true)
    #expect(records["week"]?.value.hasPrefix("4.7 h") == true)
    #expect(records["streak"]?.value == "3 now · best 3")
    #expect(records["prompts"]?.value == "1 · " + dayLabel("2026-12-14"))
    #expect(records["weekday"]?.value == "Tuesday · 4.7 h")
    #expect(records["nights"]?.value == "4 nights")
    #expect(Record.all([:], now: noon).isEmpty)

    var model = WorklogModel(ledger: Ledger())
    model.ledger.days = made
    model.readAt = noon
    _ = model.handle(press("open-2026-12-15"))
    #expect(model.page(now: noon).screen.id == "day-2026-12-15")
    _ = model.handle(press(PageScreen.backControl))
    _ = model.handle(press("badges"))
    #expect(model.page(now: noon).screen.id == "badges")
    _ = model.handle(press("badge-hours"))
    #expect(model.page(now: noon).screen.id == "badge-hours")
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page(now: noon).screen.id == "badges")
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page(now: noon).screen.id == "worklog-today")
    #expect(model.page(now: noon).screen.actions.count == 2)
}

@Test func lastWeekStopsAtTheSameWeekday() {
    var model = WorklogModel(ledger: Ledger())
    let start = Calendar.current.dateInterval(of: .weekOfYear, for: noon)!.start
    func key(_ days: Int) -> String { Ledger.key(Calendar.current.date(byAdding: .day, value: days, to: start)!) }
    let hour = days([(0, 60, 1, 0)])[day]!
    let into = Calendar.current.dateComponents([.day], from: start, to: noon).day!
    model.ledger.days = [key(-8): hour, key(-7): hour, key(into - 7): hour, key(into - 6): hour, key(0): hour]
    #expect(model.lastWeek(now: noon).minutes == 120)
}

@Test func aRecordDayIsToldAsOne() {
    var model = WorklogModel(ledger: Ledger())
    let six = Calendar.current.date(bySettingHour: 18, minute: 5, second: 0, of: noon)!
    func title(_ list: [(back: Int, minutes: Int, prompts: Int, output: Int)]) -> String? {
        (model.saved.tellAt, model.saved.toldOn, model.ledger.days) = (18, nil, days(list))
        return model.tell(now: six)?.title
    }
    let week = (1...7).map { (back: $0, minutes: 60, prompts: 1, output: 0) }
    #expect(title(week + [(0, 120, 1, 0)]) == "2.0 h with AI today, a record")
    #expect(title(week + [(0, 60, 1, 0)]) == "1.0 h with AI today")
    #expect(title([(1, 60, 1, 0), (0, 120, 1, 0)]) == "2.0 h with AI today")
}

@Test func theDaysSummaryIsToldOnce() {
    var model = used()
    let six = Calendar.current.date(bySettingHour: 18, minute: 5, second: 0, of: noon)!
    #expect(model.tell(now: six) == nil)
    model.saved.tellAt = 18
    #expect(model.tell(now: noon) == nil)
    #expect(model.nextTell(now: noon)! < six)
    #expect(model.tell(now: six.addingTimeInterval(3 * 3600)) == nil)
    #expect(model.tell(now: six)?.message == "$20.00 at API prices · 1 prompt")
    #expect(model.tell(now: six) == nil)
    #expect(model.nextTell(now: six)! > six)
}

@Test func everyStateIsAValidSurface() throws {
    var empty = WorklogModel()
    empty.readAt = noon
    var full = used()
    full.saved.planPrice = 200
    full.saved.countsCommits = true
    full.ledger.addClaude(reply("n", model: "claude-next-9", output: 5))
    var days = full, open = full, week = full
    days.showsDays = true
    (open.showsDays, open.openDay) = (true, day)
    week.period = .week
    var badges = full, first = used(), badge = full
    (badges.showsBadges, first.showsBadges, badge.openBadge) = (true, true, "plan")
    badges.ledger.days = AIWorklogTests.days((0..<40).map { ($0, 900, 200, 9_000_000) })
    for model in [WorklogModel(), empty, used(), full, days, open, week, badges, first, badge] {
        try model.page(now: noon).validate()
        try model.widget(now: noon).validate()
        try model.settingsPage().validate()
    }
    for symbol in [WorklogModel.symbol, "calendar", "arrow.clockwise", "star.fill"] + badgeSymbols {
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
    }
}
