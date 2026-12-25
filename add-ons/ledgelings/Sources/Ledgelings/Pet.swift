import AppKit
import LedgelingsCore

/// What's kept between runs.
struct Saved: Codable {
    var companion = Companion.dog
    var cares: [String: Care] = [:]
    var visible = true
    var roams = true
    /// Points to a pixel.
    var scale = 3
    /// Optional, so what was saved before there were sounds still opens.
    var sounds: Bool?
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
    private var facesLeft = false
    private var held = false
    private var frame = 0
    private var timer: Timer?
    private var asleepDisplay = false
    private var images: [String: CGImage] = [:]
    /// Kept while it plays; the next one cuts it short.
    private var sound: NSSound?

    private let view = PetView()
    private lazy var panel = PetPanel(view)
    private let speech = Speech()
    private let card = CardPanel()

    var companion: Companion { saved.companion }
    var care: Care {
        get { saved.cares[companion.rawValue] ?? Care(name: companion.defaultName) }
        set { saved.cares[companion.rawValue] = newValue }
    }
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

    // MARK: What the person asks

    func setVisible(_ on: Bool) {
        guard on != saved.visible else { return }
        saved.visible = on
        card.close()
        if on { appear() } else {
            timer?.invalidate()
            speech.clear()
            panel.orderOut(nil)
        }
        changed()
    }

    func setRoams(_ on: Bool) { saved.roams = on; goal = nil; changed() }

    func setScale(_ scale: Int) { saved.scale = min(5, max(2, scale)); changed(); draw() }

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
        (asked, napUntil, goal) = (nil, nil, nil)
        speech.say("\(name) is up!", for: 3)
        changed()
        wake()
    }

    func feed() {
        let wanted = care.mood() == .peckish
        care.feed()
        ask(.sit, for: 2.6)
        speech.show(companion.treat, for: 2.6)
        speech.say(wanted ? "Nom nom. Thanks!" : "A \(companion == .parrot ? "few" : "little") \(companion.treatName), nice.", for: 2.6)
        changed()
    }

    func play() {
        care.play()
        ask(.leap, for: 2.4)
        speech.show(Companion.heart, for: 2.4)
        changed()
    }

    func nap() {
        napUntil = isNapping ? nil : Date().addingTimeInterval(20 * 60)
        goal = nil
        changed()
        wake()
    }

    func stroked() {
        speech.show(Companion.heart, for: 1.8)
        speech.say(companion.purr, for: 1.8)
        play(.stroked)
    }

    func toggleCard() {
        if card.isVisible { card.close() } else {
            goal = nil
            card.open(for: self, above: panel.frame)
        }
    }

    private func ask(_ act: Act, for seconds: Double) {
        napUntil = nil
        goal = nil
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
            care.sawWorkDone()
            ask(.leap, for: 1.2)
            speech.show(Companion.heart, for: 5)
            speech.say("Claude is done!", symbol: "checkmark.circle.fill", for: 5)
            play(.done)
            changed()
        } else if now != before {
            switch now {
            case .asking:
                speech.say("Claude needs you", symbol: "hand.raised.fill", for: 30 * 60)
                play(.needsYou)
            case .working:
                if before == .idle { speech.say("Claude is on it…", symbol: "sparkles", for: 3) } else if before == .asking { speech.hush() }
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
        if held { return .sit }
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
        if let asked, asked.until <= now { self.asked = nil }
        if let napUntil, napUntil <= now { self.napUntil = nil }
        frame += 1
        let act = act
        let ground = ground, half = panel.frame.width / 2, step = CGFloat(saved.scale)
        var floor: CGFloat = 0
        switch act {
        case .walk:
            if let goal {
                facesLeft = goal < middle
                middle += facesLeft ? -step : step
                if abs(goal - middle) <= step { self.goal = nil }
            }
        case .leap:
            middle += facesLeft ? -step * 2 : step * 2
            if middle < ground.minX + half { facesLeft = false }
            if middle > ground.maxX - half { facesLeft = true }
            if let asked { floor = abs(sin(now.timeIntervalSince(asked.since) / 0.6 * .pi)) * 10 * step }
        case .sit where !held && !card.isVisible && saved.roams && asked == nil && claude.work() == .idle && !still:
            // Now and then it goes for a walk, and more rarely lies down.
            if Int.random(in: 0..<10) == 0 { goal = .random(in: (ground.minX + half)...max(ground.minX + half, ground.maxX - half)) }
            else if Int.random(in: 0..<120) == 0 { napUntil = now.addingTimeInterval(.random(in: 120...360)) }
        default: break
        }
        // Dropped from above, it comes down.
        let falling = !held && act != .leap && height > 0
        if !held { height = act == .leap && !still ? floor : still ? 0 : max(0, height - 8 * step) }
        middle = min(max(middle, ground.minX + half), max(ground.minX + half, ground.maxX - half))
        draw()
        var pause: Double = switch act { case .walk, .leap: 1 / 12; case .work: 0.35; case .sit: 1.1; case .sleep: 1.6 }
        if falling || held { pause = 1 / 24 }
        let next = Timer(timeInterval: pause, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        next.tolerance = pause / 10
        RunLoop.main.add(next, forMode: .common)
        timer?.invalidate()
        timer = next
    }

    private func draw() {
        let act = act, travels = act == .walk || act == .leap
        // Two frames; a leap turns with its height, the rest with time.
        let sprite = companion.sprite(act.pose, frame: frame)
        let key = "\(companion)\(act)\(frame % 2)\(travels && facesLeft)"
        let image = images[key] ?? sprite.image(flipped: travels && facesLeft)
        images[key] = image
        let size = CGSize(width: sprite.width * saved.scale, height: sprite.height * saved.scale)
        let origin = CGPoint(x: (middle - size.width / 2).rounded(), y: (ground.minY + height).rounded())
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
        view.show(image)
        var step: ClaudeWatch.Step?
        if case .working(let now) = claude.work(), act == .work { step = now }
        speech.place(over: panel.frame, on: ground, step: step, asleep: act == .sleep, scale: saved.scale)
    }

    func drag(to point: CGPoint) {
        if !held { card.close(); napUntil = nil; goal = nil }
        held = true
        middle = point.x
        if let under = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            // The panel follows the pointer between displays, so the ground is the one under it.
            panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: point.y))
            height = max(0, point.y - under.visibleFrame.minY - panel.frame.height / 2)
        }
        draw()
    }

    func drop() {
        held = false
        wake()
    }

    @objc private func screensChanged() { height = 0; wake() }
    @objc private func displaySlept() { asleepDisplay = true; timer?.invalidate() }
    @objc private func displayWoke() { asleepDisplay = false; wake() }
}

/// Above other windows on every desktop, out of the way in full screen, and never taking the keyboard.
private final class PetPanel: NSPanel {
    init(_ view: NSView) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 54, height: 51), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
    private var rubbed: (distance: CGFloat, last: Date) = (0, .distantPast)
    private var lastStroke = Date.distantPast

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.contentsGravity = .resize
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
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
        setAccessibilityHelp("Opens its card")
    }

    override func accessibilityPerformPress() -> Bool { pet?.toggleCard(); return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { pressed = NSEvent.mouseLocation }

    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        guard let pressed, dragging || hypot(point.x - pressed.x, point.y - pressed.y) > 3 else { return }
        dragging = true
        pet?.drag(to: point)
    }

    override func mouseUp(with event: NSEvent) {
        if dragging { pet?.drop() } else if pressed != nil { pet?.toggleCard() }
        (pressed, dragging) = (nil, false)
    }

    override func mouseMoved(with event: NSEvent) {
        let now = Date()
        rubbed = (now.timeIntervalSince(rubbed.last) > 0.6 ? 0 : rubbed.distance + abs(event.deltaX), now)
        guard rubbed.distance > bounds.width * 2.5, now.timeIntervalSince(lastStroke) > 4 else { return }
        (rubbed.distance, lastStroke) = (0, now)
        pet?.stroked()
    }
}

extension Care.Mood {
    var words: String { switch self { case .fine: "Doing fine"; case .peckish: "A bit peckish"; case .bored: "Up for a game" } }
}
