import AppKit
import CoreAudio
import IOKit.ps
import LedgeKit
import LedgelingsCore

/// What's kept between runs.
struct Saved: Codable {
    var companion = Companion.dog
    var cares: [String: Care] = [:]
    var visible = true
    var roams = true
    /// 2 is small, 5 is extra large: `Pet.pixel` says how big that makes a pixel.
    var scale = 3
    /// Optional, so what was saved before there were sounds still opens.
    var sounds: Bool?
    var today: StarDay?
    var follows: Bool?
    /// What it doesn't say, of `Remark`.
    var unsaid: Set<String>?
    var quietInCalls: Bool?
    /// What the person's own reminder says.
    var reminder: String?
    /// Minutes between each kind of break; none when it's off.
    var nudges: [String: Int]?
}

/// What it does with itself.
enum Roaming: String, CaseIterable {
    case walks, follows, stays

    var title: String { switch self { case .walks: "Walks about"; case .follows: "Follows the pointer"; case .stays: "Stays put" } }
    var symbol: String { switch self { case .walks: "pawprint.fill"; case .follows: "cursorarrow.rays"; case .stays: "pin.fill" } }
}

/// The companion on the desktop: where it is, what it's doing, and the windows it's drawn in.
@MainActor
final class Pet: NSObject {
    static let shared = Pet()

    private(set) var saved = Saved()
    private(set) var connected = false
    /// Called when something the settings page shows, or something to save, changed.
    var onChange: () -> Void = {}

    private var claude = ClaudeWatch()
    private var asked: (act: Act, since: Date, until: Date)?
    private var napUntil: Date?
    /// Where it's walking to, as the middle of the pet.
    private var goal: CGFloat?
    private var middle: CGFloat = 0
    private var height: CGFloat = 0
    /// Let go of in mid-air, and when it last moved.
    private var flight: (now: Flight, at: Date)?
    /// In the air on its own, for those that can.
    private var wings: Wings?
    /// Where the pointer was a moment ago, for a throw and to see whether it's still.
    private var trail = Trail()
    private var pointer: (at: CGPoint, moved: Date) = (.zero, .distantPast)
    /// A file is held over it.
    private var expecting = false
    /// The game it's playing.
    private var round: Round? { didSet { if round == nil, oldValue != nil { toy.orderOut(nil) } } }
    private var chat = (now: Chat(), checked: Date.distantPast)
    private var microphone = (inUse: false, checked: Date.distantPast)
    private var wasQuiet = false
    private var breaks: [Nudge: Break] = [:]
    /// The one it's doing with the person now.
    private var doing: Nudge?
    private var lastLine: String?
    private var battery: (checked: Date, told: Bool) = (.distantPast, false)
    private var facesLeft = false
    private var held = false
    private var frame = 0
    private var lastFrame = Date.distantPast
    private var lastTick = Date.distantPast
    private var timer: Timer?
    private var asleepDisplay = false
    private var images: [String: CGImage] = [:]
    /// Kept while it plays; the next one cuts it short.
    private var sound: NSSound?

    private let view = PetView()
    private lazy var panel = PetPanel(view)
    private let speech = Speech()
    private lazy var toy = ToyPanel(ToyView(self))
    private let card = CardPanel()

    var companion: Companion { saved.companion }
    var care: Care {
        get { saved.cares[companion.rawValue] ?? Care(name: companion.defaultName) }
        set { saved.cares[companion.rawValue] = newValue }
    }
    /// All of theirs together: what's in the wardrobe is for everyone.
    var stars: Int { saved.cares.values.reduce(0) { $0 + $1.stars } }
    var earnedToday: Int { (saved.today ?? StarDay()).earned(on: Date()) }
    var daysInARow: Int { (saved.today ?? StarDay()).inARow(on: Date()) }
    var isNapping: Bool { napUntil.map { $0 > Date() } ?? false }
    var claudeIsAt: ClaudeWatch.Work { claude.work() }
    var name: String { name(of: companion) }
    func name(of other: Companion) -> String {
        let name = saved.cares[other.rawValue]?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? other.defaultName : name
    }

    // MARK: Starting and stopping

    func start(_ saved: Saved, connected: Bool) {
        self.saved = saved
        self.connected = connected
        for one in Companion.allCases where self.saved.cares[one.rawValue] == nil { self.saved.cares[one.rawValue] = Care(name: one.defaultName) }
        // One saved before it could tire starts wide awake.
        for one in Companion.allCases { self.saved.cares[one.rawValue]?.doze(0) }
        view.pet = self
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        if let ground = NSScreen.main?.visibleFrame { middle = ground.minX + ground.width * 0.7 }
        if self.saved.visible { appear() }
        onChange()
    }

    private func appear() {
        draw()
        panel.orderFrontRegardless()
        speech.say("\(name) is up!", for: 3)
        tick()
    }

    func setConnected(_ on: Bool) {
        connected = on
        if !on { claude = ClaudeWatch() }
        changed()
    }

    // MARK: How it's doing, for the card and the notch

    /// The next thing the stars open.
    var next: Wearable? { Wearable.allCases.first { $0.stars > stars } }
    var nextUp: String { next.map { "\($0.stars - stars) more for the \($0.name.lowercased())" } ?? "The whole wardrobe is yours" }
    var starsToday: String { "\(earnedToday) of \(StarDay.most) stars today" + (daysInARow > 1 ? " · \(daysInARow) days in a row" : "") }

    // MARK: What the person asks

    func setVisible(_ on: Bool) {
        guard on != saved.visible else { return }
        saved.visible = on
        card.close()
        if on { appear() } else {
            timer?.invalidate()
            speech.clear()
            round = nil
            panel.orderOut(nil)
        }
        changed()
    }

    var roaming: Roaming { saved.follows == true ? .follows : saved.roams ? .walks : .stays }

    func setRoaming(_ how: Roaming) {
        (saved.roams, saved.follows, goal, round) = (how != .stays, how == .follows, nil, nil)
        changed()
        wake()
    }

    func says(_ remark: Remark) -> Bool { saved.unsaid?.contains(remark.rawValue) != true }
    func setSays(_ remark: Remark, _ on: Bool) {
        var unsaid = saved.unsaid ?? []
        if on { unsaid.remove(remark.rawValue) } else { unsaid.insert(remark.rawValue) }
        saved.unsaid = unsaid
        changed()
    }

    var quietInCalls: Bool { saved.quietInCalls ?? true }
    func setQuietInCalls(_ on: Bool) { saved.quietInCalls = on; changed() }

    var reminder: String { saved.reminder ?? "" }
    func setReminder(_ text: String) { saved.reminder = String(text.prefix(60)); changed() }
    private func question(_ nudge: Nudge) -> String {
        let own = reminder.trimmingCharacters(in: .whitespacesAndNewlines)
        return nudge == .own && !own.isEmpty ? own : nudge.question
    }

    /// Minutes between them, or nil when it doesn't ask.
    func every(_ nudge: Nudge) -> Int? { saved.nudges?[nudge.rawValue] }

    func setNudge(_ nudge: Nudge, every minutes: Int?) {
        if breaks[nudge]?.asked != nil { speech.hush() }
        saved.nudges = (saved.nudges ?? [:]).filter { $0.key != nudge.rawValue }
        if let minutes { saved.nudges?[nudge.rawValue] = minutes }
        breaks[nudge] = Break()
        changed()
    }

    func setCoat(_ coat: Int) { care.coat = coat; changed(); wake() }

    func setScale(_ scale: Int) {
        saved.scale = min(5, max(2, scale))
        if saved.visible { draw() }
        changed()
    }

    /// Points to a pixel, in whole pixels of the screen it's on so they stay square.
    private var pixel: CGFloat {
        let wanted: CGFloat = switch saved.scale { case ...2: 1.5; case 3: 2; case 4: 3; default: 4 }
        let density = (screen ?? NSScreen.main)?.backingScaleFactor ?? 2
        return max(1, (wanted * density).rounded(.down)) / density
    }

    var hasSounds: Bool { saved.sounds ?? true }

    func setSounds(_ on: Bool) {
        saved.sounds = on
        // So it's clear what was turned on.
        if on { play(.stroked) } else { sound?.stop() }
        changed()
    }

    private func play(_ moment: Voice.Moment) {
        guard hasSounds else { return }
        sound?.stop()
        sound = NSSound(data: Voice.wav(companion, moment))
        sound?.volume = 0.35
        sound?.play()
    }

    func rename(_ name: String) {
        // As typed, so a space or an empty field isn't undone while someone is still writing.
        care.name = String(name.prefix(20))
        changed()
    }

    func choose(_ companion: Companion) {
        guard companion != self.companion else { return }
        saved.companion = companion
        (asked, napUntil, goal, round, wings) = (nil, nil, nil, nil, nil)
        speech.say("\(name) is up!", for: 3)
        changed()
        wake()
    }

    func feed() {
        let wanted = care.mood() == .peckish
        ask(.sit, for: 2.6)
        speech.show(companion.treat.picture, for: 2.6)
        speech.say(wanted ? "Nom nom. Thanks!" : companion.treat.words, for: 2.6)
        earn(.fed) { $0.feed(today: &$1) }
        changed()
    }

    /// With Reduce Motion on nothing runs about, so only its toy is left.
    var games: [Game] { still ? [.toy] : Game.allCases }
    func detail(of game: Game) -> String { still ? "Without the throwing" : game.detail }

    func play(_ game: Game) {
        card.close()
        ask(.sit, for: 2.4)
        earn(.played) { $0.play(today: &$1) }
        if still {
            speech.show(game.picture(for: companion), for: 2.4)
        } else {
            (asked, height, flight, wings, trail) = (nil, 0, nil, nil, Trail())
            round = Round(game, x: middle, size: panel.frame.width, flies: companion.canFly)
            toy.show(game.hasToy ? game.picture(for: companion) : nil)
            speech.say(game.opening, symbol: game.hasToy ? "hand.draw.fill" : nil, for: 2.5)
            wake()
        }
        changed()
    }

    private func play(on now: Date) {
        guard var playing = round else { return }
        let pointer = NSEvent.mouseLocation, isHere = screen?.frame.contains(pointer) == true, held = playing.isHeld
        trail.add(pointer, at: now)
        playing.step(now.timeIntervalSince(lastTick), between: walls, under: ceiling, edge: hidingPlace, pointer: isHere ? CGPoint(x: pointer.x, y: pointer.y - ground.minY) : nil)
        (middle, height, facesLeft) = (playing.x, playing.hop, playing.facesLeft)
        if playing.isHeld, !held { speech.say(playing.goes == Round.throwsEach - 1 ? "Last one." : "Again!", for: 1.5) }
        if let ending = playing.ending {
            (round, asked) = (nil, (.sit, now, now.addingTimeInterval(2)))
            speech.show(Companion.heart, for: 2)
            speech.say(ending, for: 2.5)
        } else { round = playing }
    }

    /// The person let go of the toy, or put it away.
    func throwToy() {
        guard var playing = round, playing.isHeld else { return }
        trail.add(NSEvent.mouseLocation, at: Date())
        playing.letGo(trail.speed, between: walls)
        round = playing
        speech.hush()
        wake()
    }
    func putToyAway() { if round?.isHeld == true { round = nil; speech.say("Later, then.", for: 2); wake() } }

    /// Where the middle of it can be, and how high.
    private var walls: ClosedRange<CGFloat> {
        let half = panel.frame.width / 2
        return (ground.minX + half)...max(ground.minX + half, ground.maxX - half)
    }
    private var ceiling: CGFloat { max(0, ground.height - panel.frame.height) }

    /// The nearer edge of its screen without another screen past it.
    private var hidingPlace: CGFloat {
        guard let frame = screen?.frame else { return middle }
        let edges = [frame.minX, frame.maxX].sorted { abs($0 - middle) < abs($1 - middle) }
        return edges.first { edge in
            let past = CGPoint(x: edge == frame.minX ? edge - 2 : edge + 2, y: panel.frame.midY)
            return !NSScreen.screens.contains { $0.frame.contains(past) }
        } ?? edges[0]
    }

    /// Comes to under the pointer, from wherever it is, and off another screen if need be.
    func come() {
        let pointer = NSEvent.mouseLocation
        guard let there = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return }
        card.close()
        (asked, napUntil, doing, round, flight, wings, height) = (nil, nil, nil, nil, nil, nil, 0)
        if there != screen {
            middle = middle < there.frame.midX ? there.frame.minX + 1 : there.frame.maxX - 1
            panel.setFrameOrigin(CGPoint(x: middle - panel.frame.width / 2, y: there.visibleFrame.minY))
        }
        middle = min(max(middle, walls.lowerBound), walls.upperBound)
        let spot = min(max(pointer.x, walls.lowerBound), walls.upperBound)
        asked = (.sit, Date(), Date().addingTimeInterval(15))
        if still { middle = spot } else if companion.canFly { wings = Wings(x: middle, to: CGPoint(x: spot, y: 0)) } else if abs(spot - middle) > 30 {
            (goal, asked) = (spot, (.walk, Date(), Date().addingTimeInterval(60)))
        }
        speech.say("Coming!", for: 2)
        changed()
        wake()
    }

    func nap() {
        napUntil = isNapping ? nil : Date().addingTimeInterval(20 * 60)
        (goal, round) = (nil, nil)
        changed()
        wake()
    }

    func stroked() {
        speech.show(Companion.heart, for: 1.8)
        speech.say(companion.purr, for: 1.8)
        play(.stroked)
        earn(.stroked) { $0.earn(for: .stroke, today: &$1) }
        changed()
    }

    func wear(_ one: Wearable) {
        guard one.stars <= stars else { return speech.say("\(one.stars - stars) more stars for the \(one.name.lowercased()).", symbol: "star.fill", for: 3) }
        care.toggle(one)
        changed()
        wake()
    }

    func undress() { dress([]) }
    func surprise() { dress(Wearable.surprise(stars: stars)) }
    private func dress(_ outfit: [Wearable]) { care.wear(only: outfit); changed(); wake() }

    /// Does something that may earn a star, and says so when that opens something in the wardrobe.
    private func earn(_ moment: Diary.Moment, _ deed: (inout Care, inout StarDay) -> Void) {
        let before = stars
        var today = saved.today ?? StarDay()
        deed(&care, &today)
        care.note(moment)
        saved.today = today
        if let new = Wearable.unlocked(from: before, to: stars) {
            speech.say("New in the wardrobe: \(new.name)", symbol: "tshirt.fill", for: 6)
        }
    }

    // MARK: Files

    /// A file is over it, or has gone again.
    func expect(_ files: Bool) {
        guard files != expecting else { return }
        expecting = files
        if files { (goal, round) = (nil, nil); card.close(); speech.say("For the shelf? Drop it.", symbol: "tray.and.arrow.down.fill", for: 60) } else { speech.hush() }
        wake()
    }

    func carry(_ files: [URL]) {
        expecting = false
        speech.hush()
        inSession {
            let line: (String, String)
            do {
                try await LedgeHost.addToShelf(files)
                line = (files.count == 1 ? "On the shelf." : "All \(files.count) on the shelf.", "tray.full.fill")
            } catch {
                AddOnSession.log("Not on the shelf: \(error)", level: .error)
                line = ("That didn't fit on the shelf.", "exclamationmark.triangle.fill")
            }
            await MainActor.run { Pet.shared.report(line.0, symbol: line.1, carried: line.1 == "tray.full.fill") }
        }
        ask(.leap, for: 0.6)
    }

    private func report(_ text: String, symbol: String, carried: Bool) {
        speech.say(text, symbol: symbol, for: 3.5)
        guard carried else { return }
        earn(.carried) { $0.earn(for: .carry, today: &$1) }
        changed()
    }

    // MARK: Breaks

    /// Does one with the person, whether it asked or they did.
    func take(_ nudge: Nudge) {
        card.close()
        ask(nudge == .stretch ? .stretch : .sit, for: nudge.lasts)
        (breaks[nudge], doing, lastLine) = (Break(), nudge, nil)
        if nudge == .water { speech.show(Companion.glass, for: nudge.lasts) }
        considerBreaks(at: Date())
    }

    /// The one it's waiting for an answer to.
    private var offered: Nudge? { Nudge.allCases.first { breaks[$0]?.asked != nil } }

    /// How long since the person last touched the Mac.
    private var idle: TimeInterval { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    private func considerBreaks(at now: Date) {
        if let doing, let asked {
            // Only when it changes, so it doesn't talk over Claude.
            let line = doing.line(after: now.timeIntervalSince(asked.since))
            if line != lastLine { speech.say(line, symbol: doing.symbol, for: 8); lastLine = line }
            return
        }
        for nudge in Nudge.allCases {
            guard let minutes = every(nudge), nudge != .own || !reminder.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let busy = claude.work().isAsking || isNapping || held || flight != nil || wings != nil || round != nil || isQuiet || (offered ?? nudge) != nudge
            switch breaks[nudge, default: Break()].check(at: now, every: Double(minutes) * 60, idle: idle, busy: busy) {
            case .ask: speech.say(question(nudge), symbol: nudge.symbol, for: Break.waits)
            case .letGo: speech.hush()
            case .none: break
            }
        }
    }

    /// Once each time it runs low, not again until it has charged.
    private func considerBattery(at now: Date) {
        guard says(.battery), !isQuiet, now.timeIntervalSince(battery.checked) > 60 else { return }
        battery.checked = now
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let about = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  about[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let level = about[kIOPSCurrentCapacityKey] as? Int else { continue }
            let low = level <= 20 && about[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            if low, !battery.told { speech.say("\(level)% left. Plug me in?", symbol: "battery.25percent", for: 12) }
            battery.told = low
        }
    }

    /// Whether someone may be listening or watching: a microphone is on, so what it says and does for Claude can wait.
    private var isQuiet: Bool {
        guard quietInCalls else { return false }
        if Date().timeIntervalSince(microphone.checked) > 3 { microphone = (Microphone.isInUse, Date()) }
        return microphone.inUse
    }

    private func considerChatting(at now: Date) {
        if isQuiet != wasQuiet {
            wasQuiet.toggle()
            // A call began over what it was saying, or ended with Claude still waiting.
            if wasQuiet { speech.hush() } else if claude.work().isAsking { sayClaudeNeedsYou() }
        }
        guard now.timeIntervalSince(chat.checked) > 5, !isQuiet, !isNapping, !card.isVisible, round == nil, asked == nil, offered == nil, !claude.work().isAsking else { return }
        chat.checked = now
        let mood = care.mood(at: now), heat = ProcessInfo.processInfo.thermalState
        guard let remark = chat.now.check(at: now, idle: idle, mood: mood, hot: heat == .serious || heat == .critical), says(remark) else { return }
        let (line, symbol): (String, String?) = switch remark {
        case .itself: mood == .peckish ? ("A snack would be nice.", "fork.knife") : ("Play with me?", "gamecontroller.fill")
        case .morning: ("Good morning.", "sun.max.fill")
        case .back: ("There you are.", nil)
        case .late: ("It's late. Bed soon?", "moon.fill")
        case .hot: ("Your Mac is running hot.", "thermometer.high")
        case .battery: ("", nil)
        }
        speech.say(line, symbol: symbol, for: 5)
    }

    private func sayClaudeNeedsYou() {
        guard case .asking(let folder) = claude.work() else { return }
        speech.say(ClaudeWatch.Work.needsYou(in: folder), symbol: "hand.raised.fill", for: 30 * 60)
    }

    /// Its click: part of a game, yes to a break it just offered, else its card.
    func pressed() {
        if round?.click() == true { return wake() }
        round = nil
        if let offered { take(offered) } else { toggleCard() }
    }

    func toggleCard() {
        if card.isVisible { card.close() } else {
            goal = nil
            card.open(for: self, above: panel.frame)
        }
    }

    private func ask(_ act: Act, for seconds: Double) {
        (napUntil, goal, doing, round) = (nil, nil, nil, nil)
        asked = (act, Date(), Date().addingTimeInterval(seconds))
        wake()
    }

    private func changed() {
        card.refresh()
        view.describe()
        onChange()
    }

    // MARK: Claude

    func hear(_ event: [String: Any]) {
        let before = claude.work()
        let finished = claude.apply(event)
        let now = claude.work()
        guard saved.visible else { return }
        if finished {
            // A break is worth finishing.
            if doing == nil { ask(.leap, for: 1.2) }
            speech.show(Companion.heart, for: 5)
            if !isQuiet { speech.say("Claude is done!", symbol: "checkmark.circle.fill", for: 5) }
            earn(.worked) { $0.earn(for: .work, today: &$1) }
            if !isQuiet { play(.done) }
            changed()
        } else if now != before {
            switch now {
            case .asking:
                if !isQuiet { sayClaudeNeedsYou(); play(.needsYou) }
            case .working:
                if before == .idle { if !isQuiet { speech.say("Claude is on it…", symbol: "sparkles", for: 3) } } else if before.isAsking { speech.hush() }
            case .idle: speech.hush()
            }
            card.refresh()
            wake()
        }
    }

    // MARK: Moving

    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var ground: CGRect { (screen ?? NSScreen.main)?.visibleFrame ?? .zero }
    private var screen: NSScreen? { NSScreen.screens.first { $0.frame.contains(CGPoint(x: middle, y: panel.frame.midY)) } ?? panel.screen }

    private var act: Act {
        if held || expecting { return .sit }
        if flight != nil || wings != nil { return .leap }
        if let round { return round.hop > 0 ? .leap : round.isMoving ? .walk : .sit }
        return .choose(asked: asked?.act, claude: claude.work(), napping: isNapping, wandering: goal != nil, still: still)
    }

    /// Draws at once, rather than when the last pose's frame would have ended.
    private func wake() {
        timer?.invalidate()
        if saved.visible { tick() }
    }

    private func tick() {
        guard saved.visible, !asleepDisplay else { return }
        let now = Date()
        if let asked, asked.until <= now {
            self.asked = nil
            if let doing {
                self.doing = nil
                speech.say(doing.thanks, for: 3)
                speech.show(Companion.heart, for: 3)
                earn(.rested) { $0.earn(for: doing.deed, today: &$1) }
                changed()
            }
        }
        if let napUntil {
            care.doze(now.timeIntervalSince(lastTick), at: now)
            if napUntil <= now { self.napUntil = nil; changed() }
        }
        considerBreaks(at: now)
        considerBattery(at: now)
        considerChatting(at: now)
        play(on: now)
        // Let go of above the ground, it falls; with Reduce Motion on it's simply down.
        if !held, flight == nil, wings == nil, round == nil, height > 0, asked?.act != .leap, !still { fall(.zero) }
        fly(on: now)
        lastTick = now
        if flight == nil && round == nil && wings == nil || now.timeIntervalSince(lastFrame) > 0.1 { frame += 1; lastFrame = now }
        let act = act
        let ground = ground, half = panel.frame.width / 2, walls = walls, ceiling = ceiling, step = CGFloat(saved.scale) * (asked?.act == .walk ? 5 : roaming == .follows ? 1.6 : 1)
        var floor: CGFloat = 0
        switch act {
        case _ where round != nil || wings != nil: break
        case .walk:
            if roaming == .follows, asked == nil { follow() }
            if let goal {
                facesLeft = goal < middle
                middle += facesLeft ? -step : step
                if abs(goal - middle) <= step {
                    self.goal = nil
                    // Called over, it stays a while.
                    if asked?.act == .walk { asked = (.sit, now, now.addingTimeInterval(12)) }
                }
            }
        case .leap where flight == nil:
            middle += facesLeft ? -step * 2 : step * 2
            if middle < ground.minX + half { facesLeft = false }
            if middle > ground.maxX - half { facesLeft = true }
            if let asked { floor = abs(sin(now.timeIntervalSince(asked.since) / 0.6 * .pi)) * 10 * step }
        case .sit where !held && !expecting && offered == nil && !card.isVisible && saved.roams && asked == nil && claude.work() == .idle && !still:
            if roaming == .follows { follow(); break }
            // Now and then it goes for a walk, and more rarely lies down.
            if Int.random(in: 0..<10) == 0 {
                let spot = CGFloat.random(in: walls)
                if companion.canFly, abs(spot - middle) > panel.frame.width * 2, Bool.random() {
                    wings = Wings(x: middle, to: CGPoint(x: spot, y: 0), cruise: .random(in: 80...min(300, max(80, ceiling))))
                } else { goal = spot }
            }
            else if Int.random(in: 0..<(care.energy(at: now) < 0.3 ? 30 : 120)) == 0 { napUntil = now.addingTimeInterval(.random(in: 120...360)) }
        default: break
        }
        if case (var flying, let last)? = flight {
            let landed = flying.step(now.timeIntervalSince(last), between: walls, under: ceiling)
            (middle, height) = (flying.x, flying.height)
            if flying.velocity.dx != 0 { facesLeft = flying.velocity.dx < 0 }
            flight = landed ? nil : (flying, now)
        } else if !held, round == nil, wings == nil { height = act == .leap && !still ? floor : 0 }
        if round == nil { middle = min(max(middle, walls.lowerBound), walls.upperBound) }
        draw()
        var pause: Double = switch act { case .walk, .leap: 1 / 12; case .work: 0.35; case .sit: companion.blinks(at: frame) ? 0.2 : roaming == .follows ? 0.5 : 1.1; case .sleep: 1.6; case .stretch: 0.9 }
        if held { pause = 1 / 24 }
        if let round { pause = round.isHidden ? 0.25 : round.isHeld ? 1 / 60 : 1 / 30 }
        if wings != nil { pause = 1 / 30 }
        if flight != nil { pause = 1 / 60 }
        let next = Timer(timeInterval: pause, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        next.tolerance = pause / 10
        RunLoop.main.add(next, forMode: .common)
        timer?.invalidate()
        timer = next
    }

    /// It as it is now, in any pose.
    func portrait(_ pose: Companion.Pose, frame: Int = 0) -> Sprite { portrait(of: companion, pose, frame: frame) }
    func portrait(of other: Companion, _ pose: Companion.Pose = .sit, frame: Int = 0, wearing: [Wearable]? = nil) -> Sprite {
        let care = saved.cares[other.rawValue]
        return other.sprite(pose, frame: frame, coat: care?.coat ?? 0, wearing: wearing ?? care?.wearing ?? [])
    }

    /// Heads for a spot beside the pointer, when that's on its screen and not already near.
    private func follow() {
        let pointer = NSEvent.mouseLocation, near = panel.frame.width
        guard let frame = screen?.frame, frame.contains(pointer), abs(pointer.x - middle) > near * 1.3 else { goal = nil; return }
        let spot = min(max(pointer.x + (pointer.x > middle ? -near : near), walls.lowerBound), walls.upperBound)
        if companion.canFly { wings = Wings(x: middle, to: CGPoint(x: spot, y: 0)) } else { goal = spot }
    }

    /// One step in the air. Following, it keeps beside the pointer until that rests; then it comes down.
    private func fly(on now: Date) {
        guard var flying = wings, !held, round == nil else { return }
        let spot = NSEvent.mouseLocation
        if hypot(spot.x - pointer.at.x, spot.y - pointer.at.y) > 4 { pointer = (spot, now) }
        if roaming == .follows {
            let free = asked == nil && !isNapping && claude.work() == .idle && !card.isVisible && !expecting
            if free, now.timeIntervalSince(pointer.moved) < 2, screen?.frame.contains(spot) == true {
                let near = panel.frame.width
                flying.goal = CGPoint(x: spot.x + (spot.x > middle ? -near : near), y: max(0, spot.y - ground.minY - panel.frame.height / 2))
            } else if flying.goal.y > 0 { flying.goal = CGPoint(x: middle, y: 0) }
        }
        let landed = flying.step(now.timeIntervalSince(lastTick), between: walls, under: ceiling)
        (middle, height) = (flying.x, flying.height)
        if abs(flying.velocity.dx) > 30 { facesLeft = flying.velocity.dx < 0 }
        wings = landed ? nil : flying
    }

    /// Let go of in the air: those that can, catch themselves and flutter down.
    private func fall(_ velocity: CGVector) {
        if companion.canFly {
            wings = Wings(x: middle, height: height, velocity: velocity, to: CGPoint(x: middle + velocity.dx * 0.4, y: 0), fastest: 260)
        } else { flight = (Flight(x: middle, height: height, velocity: velocity), Date()) }
    }

    private func draw() {
        let act = act, travels = act == .walk || act == .leap || act == .stretch
        let key = "\(companion)\(care.coat ?? 0)\(act)\(frame % act.pose.frames)\(travels && facesLeft)\(care.wearing.map(\.rawValue))"
        if images.count > 80 { images = [:] }
        guard let image = images[key] ?? portrait(act.pose, frame: frame).image(flipped: travels && facesLeft) else { return }
        images[key] = image
        let size = CGSize(width: CGFloat(image.width) * pixel, height: CGFloat(image.height) * pixel)
        let origin = CGPoint(x: (middle - size.width / 2).rounded(), y: (ground.minY + height).rounded())
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        view.show(image)
        var step: ClaudeWatch.Step?
        if case .working(let now) = claude.work(), act == .work, !isQuiet { step = now }
        if let round {
            if let spot = round.toy {
                toy.place(at: CGPoint(x: spot.x, y: ground.minY + spot.y), pixel: pixel, turned: !round.isHeld && Int(spot.x / 30) % 2 != 0, held: round.isHeld)
            } else { toy.orderOut(nil) }
        }
        speech.place(over: panel.frame, on: ground, step: step, asleep: act == .sleep, pixel: pixel)
    }

    func drag(to point: CGPoint) {
        if !held { card.close(); (napUntil, goal, flight, wings, round) = (nil, nil, nil, nil, nil) }
        held = true
        middle = point.x
        if let under = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            // The panel follows the pointer between displays, so the ground is the one under it.
            panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: point.y))
            height = max(0, point.y - under.visibleFrame.minY - panel.frame.height / 2)
        }
        draw()
    }

    /// Let go, at the pointer's speed.
    func drop(_ velocity: CGVector) {
        held = false
        if !still {
            fall(velocity)
            if hypot(velocity.dx, velocity.dy) > 700 {
                speech.say("Wheee!", for: 1.5)
                earn(.played) { $0.play(today: &$1) }
                changed()
            }
        }
        wake()
    }

    @objc private func screensChanged() { (height, flight, wings, round) = (0, nil, nil, nil); wake() }
    @objc private func displaySlept() { asleepDisplay = true; timer?.invalidate() }
    @objc private func displayWoke() { asleepDisplay = false; breaks = [:]; wake() }
}

/// Where the pointer has been in the last tenth of a second.
private struct Trail {
    private var points: [(point: CGPoint, at: Date)] = []

    mutating func add(_ point: CGPoint, at now: Date) { points = points.filter { now.timeIntervalSince($0.at) < 0.1 } + [(point, now)] }

    /// Points a second. None when the pointer stopped before letting go.
    var speed: CGVector {
        let now = Date(), recent = points.filter { now.timeIntervalSince($0.at) < 0.1 }
        guard let first = recent.first, let last = recent.last, last.at.timeIntervalSince(first.at) > 0.01 else { return .zero }
        let time = last.at.timeIntervalSince(first.at)
        return CGVector(dx: (last.point.x - first.point.x) / time, dy: (last.point.y - first.point.y) / time)
    }
}

/// The toy while the pointer has it: let go of the button to throw it, or press the other one to put it away.
private final class ToyView: NSView {
    private weak var pet: Pet?
    init(_ pet: Pet) { self.pet = pet; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { pet?.throwToy() }
    override func rightMouseDown(with event: NSEvent) { pet?.putToyAway() }
}

/// Above other windows on every desktop, out of the way in full screen, and never taking the keyboard.
private final class PetPanel: NSPanel {
    init(_ view: NSView) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 92, height: 70), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlay()
        contentView = view
        acceptsMouseMovedEvents = true
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

extension NSPanel {
    func overlay() {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
}

/// The pet itself: click for its card, drag it anywhere, or stroke it by moving the pointer back and forth over it.
private final class PetView: NSView {
    weak var pet: Pet?
    private var pressed: CGPoint?
    private var dragging = false
    private var trail = Trail()
    private var rubbed: (distance: CGFloat, last: Date) = (0, .distantPast)
    private var lastStroke = Date.distantPast

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.contentsGravity = .resize
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = image
        CATransaction.commit()
    }

    func describe() {
        guard let pet else { return }
        setAccessibilityLabel("\(pet.name) the \(pet.companion.kind.lowercased()), \(pet.care.mood().words.lowercased())")
        setAccessibilityHelp("Opens its card. Drop files on it for Ledge's shelf.")
    }

    override func accessibilityPerformPress() -> Bool { pet?.pressed(); return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { pressed = NSEvent.mouseLocation }

    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        guard let pressed, dragging || hypot(point.x - pressed.x, point.y - pressed.y) > 3 else { return }
        dragging = true
        trail.add(point, at: Date())
        pet?.drag(to: point)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging { pet?.drop(trail.speed) } else if pressed != nil { pet?.pressed() }
        (pressed, dragging, trail) = (nil, false, Trail())
    }

    // MARK: Files dropped on it

    private func files(_ sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !files(sender).isEmpty else { return [] }
        pet?.expect(true)
        // The file stays where it is.
        return sender.draggingSourceOperationMask.contains(.link) ? .link : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { pet?.expect(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = files(sender)
        guard !files.isEmpty else { pet?.expect(false); return false }
        pet?.carry(files)
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        let now = Date()
        rubbed = (now.timeIntervalSince(rubbed.last) > 0.6 ? 0 : rubbed.distance + abs(event.deltaX), now)
        guard rubbed.distance > bounds.width * 1.6, now.timeIntervalSince(lastStroke) > 4 else { return }
        (rubbed.distance, lastStroke) = (0, now)
        pet?.stroked()
    }
}

enum Microphone {
    /// Whether any app is listening through the Mac's input, which needs no permission to ask.
    static var isInUse: Bool {
        func read(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            _ = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
            return value
        }
        let input = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
        return input != kAudioObjectUnknown && read(input, kAudioDevicePropertyDeviceIsRunningSomewhere) != 0
    }
}

extension Care.Mood {
    var words: String { switch self { case .fine: "Doing fine"; case .peckish: "A bit peckish"; case .bored: "Up for a game" } }
}
