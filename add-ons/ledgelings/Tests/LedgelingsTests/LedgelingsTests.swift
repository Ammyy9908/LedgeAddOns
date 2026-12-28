import CoreGraphics
import Foundation
import Testing
@testable import LedgelingsCore

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Test(arguments: Companion.allCases) func everyPoseMovesAndIsAllThere(companion: Companion) {
    #expect(companion.coats.count == 3 && Set(companion.coats.map(\.name)).count == 3)
    for pose in Companion.Pose.allCases {
        let frames = (0..<pose.frames).map { companion.sprite(pose, frame: $0) }
        // The small ones hop in one shape; the height is the movement.
        if pose != .leap { #expect(Set(frames).count > 1, "\(pose) doesn't move") }
        #expect(companion.sprite(pose, frame: pose.frames) == frames[0], "\(pose) doesn't come round again")
        #expect(Set(frames.map(\.height)).count == 1, "\(pose) would bob")
        for sprite in frames {
            #expect(pose == .leap || sprite.pixels.last?.contains { $0 != nil } == true, "\(pose) isn't on the ground")
            #expect(sprite.pixels.allSatisfy { $0.first == .some(nil) && $0.last == .some(nil) }, "\(pose) is cut off at a side")
        }
    }
    #expect(Set((0..<3).map { companion.sprite(.sit, coat: $0) }).count == 3)
    #expect(companion.sprite(.sit, coat: 9) == companion.sprite(.sit))
}

@Test(arguments: Companion.allCases) func aHeadIsSquareAndShowsWhatItWears(companion: Companion) {
    for one in Wearable.allCases {
        let bare = companion.sprite(.sit).head(toNeck: one.place != .head), dressed = companion.sprite(.sit, wearing: [one]).head(toNeck: one.place != .head)
        #expect(dressed.width == 28 && dressed.height == 28 && dressed != bare, "\(one)")
    }
}

@Test func theOutlineGoesRoundThePictureOnly() {
    let grid = Sprite(rows: ["x"], palette: ["x": 1]).pixels
    #expect(grid == [[nil, Sprite.ink, nil], [Sprite.ink, 1, Sprite.ink], [nil, Sprite.ink, nil]])
}

@Test func itFollowsClaudeThroughATurn() {
    var claude = ClaudeWatch()
    func send(_ name: String, _ more: [String: Any] = [:], session: String = "a", after: Double = 0) -> Bool {
        claude.apply(more.merging(["session_id": session, "hook_event_name": name]) { $1 }, at: start.addingTimeInterval(after))
    }
    #expect(claude.work(at: start) == .idle)
    #expect(!send("UserPromptSubmit"))
    #expect(claude.work(at: start) == .working(nil))
    _ = send("PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/x/ContentView.swift"]], after: 1)
    #expect(claude.work(at: start) == .working(.init(text: "Editing ContentView.swift", symbol: "pencil")))
    _ = send("PermissionRequest", ["tool_name": "Bash"], after: 2)
    _ = send("UserPromptSubmit", session: "b", after: 3)
    #expect(claude.work(at: start) == .asking(nil), "one that needs you comes before one at work")
    #expect(send("Stop", after: 4))
    #expect(claude.work(at: start) == .working(nil))
    #expect(claude.work(at: start.addingTimeInterval(3600)) == .idle, "a session that went quiet is over")
    #expect(!send("Stop", session: "never seen"))
}

@Test func itSaysWhichSessionNeedsYouUntilItDoesnt() {
    var claude = ClaudeWatch()
    func send(_ name: String, _ session: String, tool: String = "Bash", after: Double) -> Bool {
        claude.apply(["session_id": session, "hook_event_name": name, "tool_name": tool, "cwd": "/Users/x/\(session)"], at: start.addingTimeInterval(after))
    }
    _ = send("PermissionRequest", "droplet", after: 0)
    _ = send("PreToolUse", "website", tool: "AskUserQuestion", after: 1)
    #expect(claude.work(at: start) == .asking("website"))
    #expect(!send("Interrupt", "website", after: 2), "Escape isn't a finished turn, so no star")
    #expect(claude.work(at: start) == .asking("droplet"), "the other one still waits")
    _ = send("PostToolUseFailure", "droplet", after: 3)
    #expect(claude.work(at: start) == .working(nil), "allowed, and then it failed")
    #expect(ClaudeWatch.Work.needsYou(in: "droplet") == "Claude needs you in droplet" && ClaudeWatch.Work.needsYou(in: nil) == "Claude needs you")
}

@Test func anEarlierConnectionGetsTheNewHooksOnce() throws {
    let command = ClaudeHooks.command(socket: "/a/hooks.sock")
    let old = try ClaudeHooks.connect(Data(#"{"model":"opus"}"#.utf8), command: command, interrupt: false)
    #expect(try ClaudeHooks.refreshed(old, interrupt: false) == nil)
    let new = try #require(try ClaudeHooks.refreshed(old, interrupt: true))
    #expect(try new == ClaudeHooks.connect(old, command: command, interrupt: true) && ClaudeHooks.refreshed(new, interrupt: true) == nil)
    #expect(String(decoding: new, as: UTF8.self).contains("Interrupt") && !String(decoding: old, as: UTF8.self).contains("Interrupt"))
    #expect(try ClaudeHooks.refreshed(Data("{}".utf8), interrupt: true) == nil, "not connected stays that way")
}

@Test func onlyAClaudeCodeThatKnowsInterruptIsAskedForIt() {
    #expect(ClaudeHooks.knowsInterrupt("/Users/x/.local/share/claude/versions/2.1.351"))
    #expect(ClaudeHooks.knowsInterrupt("/opt/homebrew/Caskroom/claude-code/2.2.0/claude"))
    #expect(!ClaudeHooks.knowsInterrupt("/Users/x/.local/share/claude/versions/2.1.334"))
    #expect(!ClaudeHooks.knowsInterrupt("/usr/local/lib/node_modules/@anthropic-ai/claude-code/cli.js"))
}

@Test func commandsShowNoSecrets() {
    #expect(ClaudeWatch.commandName("cd /x && FOO=1 swift build -c release") == "swift build")
    #expect(ClaudeWatch.commandName("curl -H 'Authorization: Bearer abc'") == "curl")
    #expect(ClaudeWatch.commandName("TOKEN=abc ./deploy.sh") == "a command")
    #expect(ClaudeWatch.commandName("mysql -psecret") == "mysql")
    #expect(ClaudeWatch.commandName("") == "a command")
}

@Test func careEarnsStarsOnlyWhenItWasWanted() {
    var care = Care(name: "Biscuit", now: start), today = StarDay()
    care.feed(at: start.addingTimeInterval(60), today: &today)
    care.play(at: start.addingTimeInterval(60), today: &today)
    #expect(care.stars == 0)
    let later = start.addingTimeInterval(6 * 3600)
    #expect(care.mood(at: later) == .peckish)
    care.feed(at: later, today: &today)
    #expect(care.mood(at: later) == .bored)
    care.play(at: later, today: &today)
    #expect(care.stars == 6 && care.mood(at: later) == .fine)
}

@Test func starsStopForTheDayAndStartAgainTheNext() {
    var care = Care(name: "Biscuit", now: start), today = StarDay()
    for _ in 0..<9 { care.earn(for: .stroke, at: start, today: &today) }
    #expect(care.stars == 5, "only the first strokes count")
    care.earn(for: .stretch, at: start, today: &today)
    care.earn(for: .stretch, at: start.addingTimeInterval(60), today: &today)
    #expect(care.stars == 7, "one stretch at a time")
    for _ in 0..<50 { care.earn(for: .work, at: start, today: &today) }
    #expect(care.stars == StarDay.most && today.earned(on: start) == StarDay.most)
    let tomorrow = start.addingTimeInterval(24 * 3600)
    #expect(today.earned(on: tomorrow) == 0)
    care.earn(for: .stroke, at: tomorrow, today: &today)
    #expect(care.stars == StarDay.most + 2, "one for the stroke, one for the second day")
}

@Test func daysInARowCountUntilOneIsMissed() {
    var care = Care(name: "Biscuit", now: start), today = StarDay()
    func day(_ number: Double) -> Date { start.addingTimeInterval(number * 24 * 3600) }
    for number in 0..<9 { care.earn(for: .stroke, at: day(Double(number)), today: &today) }
    #expect(today.inARow(on: day(8)) == 9 && today.inARow(on: day(9)) == 9, "today can still be the tenth")
    #expect(care.stars == 9 + 1 + 2 + 3 + 4 + 5 * 4)
    #expect(today.inARow(on: day(10)) == 0)
    care.earn(for: .stroke, at: day(10), today: &today)
    #expect(today.inARow(on: day(10)) == 1)
}

@Test func whatWasSavedBeforeTheWardrobeStillOpens() throws {
    let old = Data(#"{"name":"Miso","stars":13,"fed":0,"played":0}"#.utf8)
    let care = try JSONDecoder().decode(Care.self, from: old)
    #expect(care.stars == 13 && care.wearing.isEmpty && care.coat == nil)
    var today = try JSONDecoder().decode(StarDay.self, from: Data(#"{"day":800000000,"earned":4}"#.utf8))
    #expect(today.earned(on: start) == 4 && today.inARow(on: start) == 0)
    var other = care
    other.earn(for: .stroke, at: start.addingTimeInterval(24 * 3600), today: &today)
    #expect(other.stars == 15)
}

@Test func itWearsOneThingInEachPlace() {
    var care = Care(name: "Pip", now: start)
    for one in [Wearable.woollyHat, .sunglasses, .topHat] { care.toggle(one) }
    #expect(care.wearing == [.sunglasses, .topHat])
    care.toggle(.sunglasses)
    #expect(care.wearing == [.topHat])
    #expect(Wearable.unlocked(from: 4, to: 5) == .bandana)
    #expect(Wearable.unlocked(from: 5, to: 6) == nil)
    #expect(Wearable.surprise(stars: 4).isEmpty)
    for _ in 0..<30 {
        let outfit = Wearable.surprise(stars: 100)
        #expect(!outfit.isEmpty && outfit.allSatisfy { $0.stars <= 100 } && Set(outfit.map(\.place)).count == outfit.count)
    }
    #expect(Wearable.allCases.map(\.stars) == Wearable.allCases.map(\.stars).sorted(), "the card shows them in order")
}

@Test(arguments: Companion.allCases) func everythingFitsInEveryPose(companion: Companion) {
    for one in Wearable.allCases { for pose in Companion.Pose.allCases { for frame in 0..<2 {
        let bare = companion.sprite(pose, frame: frame), dressed = companion.sprite(pose, frame: frame, wearing: [one])
        #expect(dressed.width == bare.width && dressed.height >= bare.height)
        // Eyes shut, there's nowhere for glasses, and lying down hides the neck.
        if one.place == .head || pose == .sit || pose == .walk || pose == .work && one.place == .face { #expect(dressed != bare, "\(one) on \(pose)") }
        #expect(dressed.pixels.allSatisfy { $0.first == .some(nil) && $0.last == .some(nil) }, "\(one) is cut off on \(pose)")
        // The top row is empty but for an outline, or a hat was cut off.
        if one.place == .head { #expect(dressed.height < 34 + Canvas.above || dressed.pixels[0].allSatisfy { $0 == nil || $0.map(isDark) == true }, "\(one) is cut off on \(pose)") }
    } } }
}

private func isDark(_ colour: UInt32) -> Bool { (colour >> 16 & 255) + (colour >> 8 & 255) + (colour & 255) < 330 }

@Test func aThrowStaysOnTheScreenAndLands() {
    var flight = Flight(x: 300, height: 200, velocity: CGVector(dx: 9000, dy: 9000)), highest: CGFloat = 0, seconds = 0.0
    while !flight.step(1 / 60, between: 27...1000, under: 800) {
        #expect((27...1000).contains(flight.x) && (0...800).contains(flight.height))
        highest = max(highest, flight.height)
        seconds += 1 / 60
        guard seconds < 10 else { Issue.record("never lands"); return }
    }
    #expect(highest > 400 && flight.height == 0 && seconds > 1)
    var dropped = Flight(x: 50, height: 0)
    let landed = dropped.step(1 / 60, between: 0...100, under: 800)
    #expect(landed, "put down, it stays put")
}

@Test func aBreakIsOfferedOnceEachTimeAtTheMac() {
    var rest = Break(now: start)
    func check(_ minutes: Double, idle: Double = 0, busy: Bool = false) -> Break.News { rest.check(at: start.addingTimeInterval(minutes * 60), every: 3600, idle: idle, busy: busy) }
    #expect(check(59) == .none)
    #expect(check(61, busy: true) == .none, "it waits until Claude has its answer")
    #expect(check(62) == .ask)
    #expect(check(63) == .none && check(64.5) == .letGo)
    #expect(check(65) == .none)
    #expect(check(110, idle: 400) == .none, "away was a break")
    #expect(check(125) == .none)
    #expect(check(171) == .ask)
    var short = Break(now: start)
    #expect(short.check(at: start.addingTimeInterval(20 * 60), every: 20 * 60, idle: 0, busy: false) == .ask)
    for nudge in Nudge.allCases { #expect(!nudge.line(after: 0).isEmpty && nudge.line(after: 999) == nudge.line(after: nudge.lasts)) }
}

@Test func whatItDoesFollowsWhatsAsked() {
    func act(asked: Act? = nil, _ claude: ClaudeWatch.Work = .idle, napping: Bool = false, wandering: Bool = false, still: Bool = false) -> Act {
        .choose(asked: asked, claude: claude, napping: napping, wandering: wandering, still: still)
    }
    #expect(act(asked: .leap, .working(nil)) == .leap)
    #expect(act(.working(nil), napping: true) == .work)
    #expect(act(.asking(nil), napping: true, wandering: true) == .sit)
    #expect(act(napping: true, wandering: true) == .sleep)
    #expect(act(wandering: true) == .walk)
    #expect(act(asked: .leap, still: true) == .sit && act(wandering: true, still: true) == .sit)
}

@Test func connectingLeavesTheAgentsAddOnsHooksAlone() throws {
    let agents = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"nc x # ledge-agents"}]}]}}"#
    let command = ClaudeHooks.command(socket: "/a b/hooks.sock")
    let on = try ClaudeHooks.connect(Data(agents.utf8), command: command, interrupt: true)
    #expect(ClaudeHooks.isConnected(on) && !ClaudeHooks.isConnected(Data(agents.utf8)))
    #expect(try ClaudeHooks.connect(on, command: command, interrupt: true) == on, "connecting twice adds nothing")
    // The Agents add-on finds its own by the end of the command, so neither may end like the other.
    #expect(!command.hasSuffix("# ledge-agents"))
    let off = try JSONSerialization.jsonObject(with: ClaudeHooks.disconnect(on)) as? NSDictionary
    #expect(off == (try JSONSerialization.jsonObject(with: Data(agents.utf8)) as? NSDictionary))
}

@Test func aSettingsFileItCantReadIsLeftAlone() {
    #expect(throws: ClaudeHooks.Unreadable.self) { try ClaudeHooks.connect(Data("not json".utf8), command: "x", interrupt: true) }
}

@Test(arguments: Companion.allCases) func everySoundIsShortCleanAndItsOwn(companion: Companion) {
    let sounds = Voice.Moment.allCases.map { Voice.samples(companion, $0) }
    for sound in sounds {
        #expect(sound.count < Int(Voice.rate * 1.3))
        #expect(sound.allSatisfy { abs($0) <= 0.81 })
        #expect(abs(sound.first ?? 1) < 0.01 && abs(sound.last ?? 1) < 0.01, "it would click")
    }
    #expect(Set(sounds).count == sounds.count)
}

/// Plays one to its end, as often as the screen redraws, throwing whenever it has the toy.
private func play(_ game: Game, from x: CGFloat = 800, flies: Bool = false, throwing speed: CGVector? = .zero, pointer: (Double) -> CGPoint? = { _ in CGPoint(x: 900, y: 400) },
                  each: (inout Round) -> Void = { _ in }) -> (round: Round, seconds: Double) {
    let walls: ClosedRange<CGFloat> = 46...1874
    var round = Round(game, x: x, size: 92, flies: flies), seconds = 0.0, strays = 0
    while round.ending == nil, seconds < 120 {
        round.step(1 / 30, between: walls, under: 900, edge: 1920, pointer: pointer(seconds))
        if round.isHeld, let speed { round.letGo(speed, between: walls) }
        each(&round)
        seconds += 1 / 30
        if let toy = round.toy, !(0...900).contains(toy.y) || !(0...1920).contains(toy.x) { strays += 1 }
        if !(0...900).contains(round.hop) || game != .hide && !walls.contains(round.x) { strays += 1 }
    }
    #expect(strays == 0, "\(game) from \(x) left the screen")
    return (round, seconds)
}

@Test(arguments: [false, true]) func everyThrowComesBack(flies: Bool) {
    for x: CGFloat in [46, 800, 1874] { for speed in [CGVector.zero, CGVector(dx: 1500, dy: 700), CGVector(dx: -9000, dy: 9000), CGVector(dx: 300, dy: -900)] {
        for (game, ending) in [(Game.fetch, "Good arm."), (.yarn, "All wound up.")] {
            let (round, seconds) = play(game, from: x, flies: flies, throwing: speed)
            #expect(round.ending == ending && seconds < 45, "\(game) from \(x) at \(speed), \(seconds) s")
        }
        let toy = play(.toy, from: x, flies: flies, throwing: speed)
        #expect(toy.round.ending?.contains("ut of ") == true || toy.round.ending == "I'll get it next time.", "\(toy.round.ending ?? "") from \(x) at \(speed)")
        #expect(toy.round.goes == Round.throwsEach)
    } }
    #expect(play(.toy, flies: flies, throwing: CGVector(dx: 200, dy: 900)).round.ending == "Three out of three.", "an easy one")
}

@Test func theToyWaitsInTheHand() {
    var round = Round(.fetch, x: 800, size: 92)
    round.step(1 / 30, between: 46...1874, under: 900, edge: 1920, pointer: CGPoint(x: 300, y: 500))
    #expect(round.isHeld && round.toy == CGPoint(x: 300, y: 500) && round.facesLeft && round.x == 800)
    round.step(1 / 30, between: 46...1874, under: 900, edge: 1920, pointer: nil)
    #expect(round.toy == nil, "the pointer took it to another screen")
    round.letGo(.zero, between: 46...1874)
    #expect(round.isHeld)
    #expect(play(.fetch, throwing: nil).round.ending == "Maybe later.")
}

@Test func birdsCatchItUpInTheAir() {
    var highest: CGFloat = 0
    _ = play(.toy, flies: true, throwing: CGVector(dx: 200, dy: 1200), each: { highest = max(highest, $0.hop) })
    #expect(highest > 300)
    #expect(play(.pointer, flies: true, pointer: { _ in CGPoint(x: 1200, y: 700) }).round.ending == "Got you!")
}

@Test func aFlightLandsWhereItsGoing() {
    for velocity in [CGVector.zero, CGVector(dx: 2400, dy: 2400), CGVector(dx: -2400, dy: -500)] {
        var wings = Wings(x: 300, height: 200, velocity: velocity, to: CGPoint(x: 1200, y: 0), cruise: 200), seconds = 0.0
        while !wings.step(1 / 30, between: 46...1874, under: 900) {
            #expect((46...1874).contains(wings.x) && (0...900).contains(wings.height))
            seconds += 1 / 30
            guard seconds < 15 else { Issue.record("never lands from \(velocity)"); return }
        }
        #expect(abs(wings.x - 1200) < 5 && wings.height == 0)
    }
    #expect(Companion.allCases.filter(\.canFly) == [.parrot, .duck, .owl])
}

@Test(arguments: [false, true]) func hideAndSeekWaitsForAClick(flies: Bool) {
    #expect(play(.hide, flies: flies).round.ending == "I win.")
    let found = play(.hide, flies: flies, each: { if $0.isHidden { #expect(abs($0.x - 1920) < 1); _ = $0.click() } })
    #expect(found.round.ending == "You found me!" && found.round.x <= 1875 && found.seconds < 12)
    var early = Round(.hide, x: 800, size: 92)
    early.step(1 / 30, between: 46...1874, under: 900, edge: 1920, pointer: nil)
    let counted = early.click()
    #expect(!counted && early.ending == nil && !early.isHidden, "clicking it on the way isn't finding it")
}

@Test func thePointerCanBeCaughtAndCanGetAway() {
    #expect(play(.pointer, pointer: { _ in CGPoint(x: 1200, y: 60) }).round.ending == "Got you!")
    #expect(play(.pointer, pointer: { _ in CGPoint(x: 1200, y: 900) }).round.ending == "Too quick for me.")
    #expect(play(.pointer, pointer: { _ in nil }).round.ending == "Too quick for me.", "it's on another screen")
    var clicked = Round(.pointer, x: 800, size: 92)
    let counted = clicked.click()
    #expect(counted && clicked.ending == "Got you!")
}

@Test func everyPetHasAToyOfItsOwn() {
    #expect(Set(Companion.allCases.map(\.toy)).count == Companion.allCases.count)
    #expect(Set(Companion.allCases.map(\.toyName)).count == Companion.allCases.count)
}

@Test func itSpeaksUpOnceForEachReason() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
    var chat = Chat()
    func check(_ hour: Double, idle: Double = 0, mood: Care.Mood = .fine, hot: Bool = false) -> Remark? {
        chat.check(at: day.addingTimeInterval(hour * 3600), idle: idle, mood: mood, hot: hot, calendar: calendar)
    }
    #expect(check(8) == .morning && check(8.1) == nil)
    #expect(check(10, idle: 1200) == nil && check(10.1) == .back && check(10.2) == nil)
    #expect(check(13, mood: .bored) == .itself && check(13.1, mood: .bored) == nil && check(13.2, mood: .peckish) == .itself)
    #expect(check(14, hot: true) == .hot && check(14.1, hot: true) == nil)
    #expect(check(23.6) == .late && check(24.5) == nil && check(27) == nil, "one night, either side of midnight")
    #expect(check(32) == .morning && check(47.7) == .late)
}

@Test func ringsRunDownAndFillAgain() {
    var care = Care(name: "Biscuit", now: start), today = StarDay()
    func later(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
    #expect(care.food(at: start) == 1 && care.fun(at: start) == 1 && care.energy(at: start) == 1)
    #expect(abs(care.food(at: later(5)) - 1 / 3) < 0.001 && abs(care.fun(at: later(3)) - 1 / 3) < 0.001, "a third left when it asks")
    #expect(care.energy(at: later(100)) == 0.05, "never quite empty")
    care.feed(at: later(100), today: &today)
    #expect(care.food(at: later(100)) == 1)
    care.doze(10 * 60, at: later(100))
    #expect(abs(care.energy(at: later(100)) - 0.5) < 0.001)
    care.doze(3600, at: later(100))
    #expect(care.energy(at: later(100)) == 1, "no fuller than full")
}

@Test func theDiaryStartsTodayAgainEachDay() throws {
    var care = Care(name: "Biscuit", now: start)
    care.note(.stroked, at: start)
    care.note(.stroked, at: start.addingTimeInterval(1))
    care.note(.fed, at: start.addingTimeInterval(2))
    let diary = try #require(try JSONDecoder().decode(Care.self, from: JSONEncoder().encode(care)).diary)
    #expect(diary.today(at: start.addingTimeInterval(3)).map(\.moment) == [.fed, .stroked] && diary.today(at: start.addingTimeInterval(3))[1].times == 2)
    let tomorrow = start.addingTimeInterval(24 * 3600)
    #expect(diary.today(at: tomorrow).isEmpty)
    care.note(.stroked, at: tomorrow)
    #expect(care.diary?.total(.stroked) == 3 && care.diary?.today(at: tomorrow).first?.times == 1)
}
