import AppKit
import LedgeKit
import LedgelingsCore

/// The companion's page in the open notch: how it is, what it did today, and everything to do with it.
@MainActor
enum NotchCard {
    private enum Screen: String { case home, play, pets, wardrobe, breaks }
    private static var screen = Screen.home
    private static var last: NotchPage?
    private static var timer: Timer?

    /// While it's looked at it keeps up with the pet; otherwise it's sent only when something changed.
    static func seen(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        // Opened again, it starts from the top.
        if on { timer = .scheduledTimer(withTimeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { show() } } } else { screen = .home }
        show()
    }

    static func show() {
        let page = page()
        guard page != last else { return }
        last = page
        inSession { AddOnSession.show(notchPage: page) }
    }

    static func handle(_ event: SurfaceEvent) {
        guard event.action == .pressed else { return }
        let pet = Pet.shared
        /// Whatever it's asked to do, it has to be out for.
        func out(_ run: () -> Void) { if !pet.saved.visible { pet.setVisible(true) }; run() }
        switch (event.control, event.item) {
        case (PageScreen.backControl, _): screen = .home
        case ("food", _): out(pet.feed)
        case ("energy", _): out(pet.nap)
        case ("come", _): out(pet.come)
        case ("visible", _): pet.setVisible(!pet.saved.visible)
        case ("surprise", _): pet.surprise()
        case ("game", let id?): if let game = pet.games.first(where: { "\($0)" == id }) { screen = .home; out { pet.play(game) } }
        case ("pet", let id?): if let other = Companion(rawValue: id) { screen = .home; pet.choose(other) }
        case ("wear", "nothing"): pet.undress()
        case ("wear", let id?): if let one = Wearable(rawValue: id) { pet.wear(one) }
        case ("break", let id?): if let nudge = Nudge(rawValue: id) { screen = .home; out { pet.take(nudge) } }
        case (let id, _):
            if id.hasPrefix("coat-"), let coat = Int(id.dropFirst(5)) { pet.setCoat(coat) } else if let next = Screen(rawValue: id) { screen = next }
        }
        show()
    }

    // MARK: Screens

    private static func page() -> NotchPage {
        let pet = Pet.shared
        let shown = switch screen {
        case .home: home(pet)
        case .play: inner("Play", caption: pet.care.wantsToPlay ? "It wants a game: three stars" : nil, .tiles(id: "game", columns: 3, tiles: pet.games.map {
            PageTile("\($0)", title: $0.title(for: pet.companion), image: Ledgelings.png($0.picture(for: pet.companion)), detail: pet.detail(of: $0))
        }, emptyNote: nil))
        case .pets: inner("Pets", caption: "They share their stars", .tiles(id: "pet", columns: 5, tiles: Companion.allCases.map { other in
            PageTile(other.rawValue, title: (other == pet.companion ? "✓ " : "") + pet.name(of: other), image: Ledgelings.picture(pet.portrait(of: other)), detail: other.kind)
        }, emptyNote: nil))
        case .wardrobe: wardrobe(pet)
        case .breaks: inner("Take a break", .list(id: "break", rows: Nudge.allCases.filter { $0 != .own }.map {
            ListRow($0.rawValue, title: $0.title, subtitle: Ledgelings.detail(of: $0), symbol: $0.symbol)
        }))
        }
        return NotchPage(title: "Ledgelings", symbol: "pawprint.fill", size: screen == .wardrobe ? .large : .medium, preferredWidth: 520, screen: shown)
    }

    private static func inner(_ title: String, caption: String? = nil, actions: [PageAction] = [], _ content: PageNode) -> PageScreen {
        PageScreen(screen.rawValue, depth: 1, title: title, caption: caption, back: true, actions: actions, content: content)
    }

    private static func home(_ pet: Pet) -> PageScreen {
        let care = pet.care, diary = care.diary ?? Diary(), today = diary.today()
        func ring(_ id: String, _ title: String, _ verb: String, _ symbol: String, _ value: Double, _ tint: PageTint) -> PageNode {
            // Whole hundredths, so the page is sent when a ring has visibly moved.
            let share = (value * 100).rounded() / 100
            return .ring(PageRing(id: id, value: share, symbol: symbol, title: title, caption: verb, tint: tint, accessibilityLabel: "\(title), \(Int(share * 100))%. \(verb)"))
        }
        let counts: [(Diary.Moment, String)] = Diary.Moment.allCases.filter { diary.total($0) > 0 }.map { ($0, "\(diary.total($0))") }
        return PageScreen("home", title: pet.name, actions: [
            PageAction("pets", symbol: "pawprint.fill", label: "Pets"),
            PageAction("wardrobe", symbol: "tshirt.fill", label: "Wardrobe"),
            PageAction("breaks", symbol: "cup.and.saucer.fill", label: "Take a break"),
        ], content: .vstack(spacing: 7, children: [
            .hstack(spacing: 12, children: [
                .image(portrait(pet), size: 52, motion: nil),
                .vstack(spacing: 3, children: [
                    .text(words(pet), style: .title),
                    .label(PageLabel("\(pet.stars) · \(pet.nextUp)", symbol: "star.fill", tint: .yellow, tintsText: false, style: .caption)),
                ] + (counts.isEmpty ? [] : [.hstack(spacing: 10, children: counts.map { .label(PageLabel($0.1, symbol: $0.0.symbol, style: .caption)) } + [.spacer])])),
                .spacer,
            ]),
            .hstack(spacing: 28, children: [
                .hstack(spacing: 8, children: [
                    ring("food", "Food", "Feed", "fork.knife", care.food(), .green),
                    ring("energy", "Energy", pet.isNapping ? "Wake" : "Nap", pet.isNapping ? "moon.zzz.fill" : "bolt.fill", care.energy(), .yellow),
                    ring("play", "Fun", "Play", "gamecontroller.fill", care.fun(), .pink),
                ]),
                .vstack(spacing: 4, children: [.text("Today", style: .body)] + (today.isEmpty ? [.text("Nothing yet.", style: .secondary)] : today.prefix(3).map {
                    .label(PageLabel($0.moment.words + ($0.times > 1 ? " ×\($0.times)" : "") + " · " + ago($0.last), symbol: $0.moment.symbol, style: .caption))
                })),
            ]),
            .hstack(spacing: 8, children: [
                .text(pet.starsToday, style: .secondary),
                .spacer,
                .control(PageButton("visible", title: pet.saved.visible ? "Put away" : "Let out", role: .secondary)),
                .control(PageButton("come", title: "Come here", role: .accent)),
            ]),
        ]))
    }

    private static func wardrobe(_ pet: Pet) -> PageScreen {
        let wearing = pet.care.wearing, coat = pet.care.coat ?? 0
        return inner("Wardrobe", caption: "\(pet.stars) stars", actions: [PageAction("surprise", symbol: "sparkles", label: "Surprise me")], .vstack(spacing: 6, children: [
            .hstack(spacing: 6, children: [.text("Coat", style: .caption)] + pet.companion.coats.enumerated().map {
                .control(PageButton("coat-\($0.offset)", title: $0.element.name, role: $0.offset == coat ? .selected : .secondary))
            }),
            .tiles(id: "wear", columns: 5, tiles: [PageTile("nothing", title: (wearing.isEmpty ? "✓ " : "") + "Nothing", image: Ledgelings.picture(pet.portrait(of: pet.companion, wearing: [])))]
                + Wearable.allCases.map { one in
                    let left = one.stars - pet.stars
                    return PageTile(one.rawValue, title: left > 0 ? "★ \(one.stars)" : (wearing.contains(one) ? "✓ " : "") + one.name,
                                    image: Ledgelings.picture(pet.portrait(of: pet.companion, wearing: [one]), toNeck: one.place != .head),
                                    detail: left > 0 ? "\(one.name), \(left) stars to go" : one.name)
                }, emptyNote: nil),
        ]))
    }

    // MARK: Words and pictures

    private static func words(_ pet: Pet) -> String {
        guard pet.saved.visible else { return "Put away" }
        switch pet.claudeIsAt {
        case .asking(let folder): return ClaudeWatch.Work.needsYou(in: folder)
        case .working(let step): return step?.text ?? "Working with Claude"
        case .idle: return pet.isNapping ? "Napping" : pet.care.mood().words
        }
    }

    private static func ago(_ then: Date) -> String {
        let minutes = Int(Date().timeIntervalSince(then) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : "\(minutes / 60) h ago"
    }

    /// The last one drawn, since the page is made again every two seconds.
    private static var drawn: (sprite: Sprite, data: Data)?
    private static func portrait(_ pet: Pet) -> Data {
        let sprite = pet.portrait(pet.isNapping ? .sleep : .sit).snug
        if let drawn, drawn.sprite == sprite { return drawn.data }
        let data = Ledgelings.png(sprite) ?? Data()
        drawn = (sprite, data)
        return data
    }
}

private extension Diary.Moment {
    var words: String {
        switch self { case .fed: "Fed"; case .played: "Played"; case .stroked: "Stroked"; case .rested: "Took a break"; case .carried: "Carried files"; case .worked: "Claude finished" }
    }
    var symbol: String {
        switch self {
        case .fed: "fork.knife"
        case .played: "gamecontroller.fill"
        case .stroked: "hand.raised.fill"
        case .rested: "cup.and.saucer.fill"
        case .carried: "tray.full.fill"
        case .worked: "sparkles"
        }
    }
}
