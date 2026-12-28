import AppKit
import LedgelingsCore
import SwiftUI

/// The companion's card, over the pet: how it is, what to do with it, its wardrobe, and who else could be out instead.
@MainActor
final class CardPanel: NSPanel {
    private var monitors: [Any] = []
    private weak var pet: Pet?
    private var anchor = CGRect.zero
    private var page = CardView.Page.home

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        overlay()
        hasShadow = true
    }

    /// The keyboard reaches the card's buttons without Ledge or the pet becoming the front app.
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    func open(for pet: Pet, above frame: CGRect) {
        (self.pet, anchor, page) = (pet, frame, .home)
        refresh()
        place()
        makeKeyAndOrderFront(nil)
        let outside: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // Clicks in other apps; the pet's own click closes it through `toggleCard`.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: outside, handler: { [weak self] _ in self?.close() }) { monitors.append(monitor) }
    }

    private func place() {
        let frame = anchor
        guard let size = contentView?.fittingSize else { return }
        let room = (NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(frame.midX - size.width / 2, room.minX + 8), room.maxX - size.width - 8)
        // Over the pet, or under it when it was carried to the top.
        let y = frame.maxY + 8 + size.height <= room.maxY ? frame.maxY + 8 : max(room.minY, frame.minY - size.height - 8)
        setFrame(CGRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    override func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        orderOut(nil)
    }

    func refresh() {
        guard let pet else { return }
        let view = CardView(pet: pet, page: page) { [weak self] page in
            guard let self else { return }
            self.page = self.page == page ? .home : page
            refresh()
        }
        if let host = contentView as? NSHostingView<CardView> { host.rootView = view } else { contentView = NSHostingView(rootView: view) }
        if isVisible { place() }
    }
}

struct CardView: View {
    enum Page { case home, play, pets, wardrobe }

    /// Not observed: `CardPanel.refresh` sends a new view when the pet changes.
    let pet: Pet
    var page = Page.home
    var turn: (Page) -> Void = { _ in }
    /// Makes each new view differ, so SwiftUI draws it.
    let made = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case .home: home
            case .play: games
            case .pets: pets
            case .wardrobe: wardrobe
            }
            Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
            tools
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: 560)
        .background(Color.black, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.12)))
    }

    // MARK: Home

    private var home: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    SpriteImage(sprite: pet.portrait(pet.isNapping ? .sleep : .sit).snug, scale: 2)
                        .frame(width: 80, height: 82, alignment: .bottom)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pet.name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                        Text(pet.isNapping ? "Napping" : pet.care.mood().words).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    }
                }
                HStack(spacing: 8) {
                    action("Feed", "fork.knife", pet.feed)
                    action("Play", "gamecontroller.fill") { turn(.play) }
                    action(pet.isNapping ? "Wake" : "Nap", pet.isNapping ? "sun.max.fill" : "moon.zzz.fill", pet.nap)
                }
                next
                Text(claudeLine).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 300)
            VStack(alignment: .leading, spacing: 1) {
                heading("Take a break")
                ForEach(Nudge.allCases.filter { $0 != .own }, id: \.self) { nudge in line(nudge.title, nudge.symbol) { pet.take(nudge) } }
                heading("Moving about").padding(.top, 8)
                ForEach(Roaming.allCases, id: \.self) { how in line(how.title, how.symbol, on: pet.roaming == how) { pet.setRoaming(how) } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The next thing the stars open, and how far off it is.
    private var next: some View {
        Button { turn(.wardrobe) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(pet.nextUp)
                        .font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    bar(pet.next.map { Double(pet.stars) / Double($0.stars) } ?? 1)
                    Text(pet.starsToday).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                }
            }
            .padding(10)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .accessibilityHint("Opens the wardrobe")
    }

    private var claudeLine: String {
        guard pet.connected else { return "Connect Claude Code in Ledge's Settings and \(pet.name) works along." }
        return switch pet.claudeIsAt {
        case .idle: "Claude is resting."
        case .asking(let folder): ClaudeWatch.Work.needsYou(in: folder) + "."
        case .working(let step): step.map { "Claude: \($0.text)" } ?? "Claude is on it."
        }
    }

    // MARK: Play

    private var games: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("What shall we play?", detail: pet.care.wantsToPlay ? "\(pet.name) wants a game. That's worth three stars." : "\(pet.name) is always up for one.")
            HStack(spacing: 8) {
                ForEach(pet.games, id: \.self) { game in
                    Button { pet.play(game) } label: {
                        VStack(spacing: 6) {
                            SpriteImage(sprite: game.picture(for: pet.companion), scale: 4).frame(height: 56)
                            Text(game.title(for: pet.companion)).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                            Text(pet.detail(of: game)).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: 110).padding(.vertical, 10).padding(.horizontal, 3)
                        .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                    }
                    .accessibilityLabel("\(game.title(for: pet.companion)). \(pet.detail(of: game))")
                }
            }
            Text("Or pick \(pet.name) up and throw.").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65))
        }
    }

    // MARK: Pets and wardrobe

    private static let columns = [GridItem](repeating: GridItem(.flexible(), spacing: 8), count: 7)

    private var pets: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Who's out?", detail: "They share their stars.")
            LazyVGrid(columns: Self.columns, spacing: 8) {
                ForEach(Companion.allCases, id: \.self) { other in
                    let out = other == pet.companion
                    tile(pet.name(of: other), on: out, label: "\(pet.name(of: other)) the \(other.kind.lowercased())", sprite: pet.portrait(of: other)) { pet.choose(other) }
                }
            }
        }
    }

    private var wardrobe: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                title("Wardrobe", detail: "\(Wearable.allCases.filter { $0.stars <= pet.stars }.count) of \(Wearable.allCases.count) open · \(pet.starsToday)")
                Spacer()
                pill("Surprise me", "sparkles", pet.surprise).disabled(pet.stars < Wearable.bandana.stars)
            }
            LazyVGrid(columns: Self.columns, spacing: 8) {
                tile("Nothing", on: pet.care.wearing.isEmpty, state: pet.care.wearing.isEmpty ? "On" : "", label: "Nothing", sprite: pet.portrait(of: pet.companion, wearing: []), run: pet.undress)
                ForEach(Wearable.allCases, id: \.self) { one in
                    tile(one.name, on: pet.care.wearing.contains(one), needs: one.stars, state: pet.care.wearing.contains(one) ? "On" : "Yours", label: one.name,
                         sprite: pet.portrait(of: pet.companion, wearing: [one])) { pet.wear(one) }
                }
            }
        }
    }

    private func tile(_ name: String, on: Bool, needs stars: Int = 0, state: String? = nil, label: String, sprite: Sprite, run: @escaping () -> Void) -> some View {
        let left = max(0, stars - pet.stars), words = left > 0 ? "\(label), \(left) stars to go" : label
        return Button(action: run) {
            VStack(spacing: 4) {
                SpriteImage(sprite: sprite.snug, scale: 2).frame(height: 84, alignment: .bottom).opacity(left > 0 ? 0.5 : 1)
                Text(name).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(.white.opacity(left > 0 ? 0.65 : 1))
                if left > 0 { bar(Double(pet.stars) / Double(stars)).frame(width: 44, height: 11) } else if let state {
                    Text(state).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.65)).frame(height: 11)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 3)
            .background(.white.opacity(on ? 0.22 : left > 0 ? 0.05 : 0.1), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.safetyOrange : .clear, lineWidth: 1.5))
            .contentShape(.rect)
        }
        .help(words)
        .accessibilityLabel(words)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Tools

    private var tools: some View {
        HStack(spacing: 8) {
            pill("Play", "gamecontroller.fill", on: page == .play) { turn(.play) }
            pill("Pets", "pawprint.fill", on: page == .pets) { turn(.pets) }
            pill("\(pet.stars)", "tshirt.fill", trailing: "star.fill", on: page == .wardrobe) { turn(.wardrobe) }
                .help("Wardrobe").accessibilityLabel("Wardrobe, \(pet.stars) stars")
            HStack(spacing: 6) {
                ForEach(Array(pet.companion.coats.enumerated()), id: \.offset) { index, coat in
                    let on = index == pet.care.coat ?? 0
                    Button { pet.setCoat(index) } label: {
                        Circle().fill(Color(hex: coat.base)).overlay(Circle().strokeBorder(.white.opacity(on ? 1 : 0.25), lineWidth: on ? 2 : 1))
                            .frame(width: 16, height: 16).padding(4).contentShape(.circle)
                    }
                    .help(coat.name).accessibilityLabel("\(coat.name) coat").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 6)
            Spacer(minLength: 0)
            round("minus", "Smaller") { pet.setScale(pet.saved.scale - 1) }.disabled(pet.saved.scale <= 2)
            round("plus", "Bigger") { pet.setScale(pet.saved.scale + 1) }.disabled(pet.saved.scale >= 5)
            round("eye.slash", "Put away. Bring it back in Ledge's Settings, Ledgelings.") { pet.setVisible(false) }
        }
    }

    // MARK: Parts

    private func title(_ text: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.system(size: 14, weight: .bold))
            Text(detail).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.65))
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55)).padding(.leading, 8).padding(.bottom, 2)
    }

    private func bar(_ share: Double) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(Color.safetyOrange).frame(width: max(4, space.size.width * min(1, share)))
            }
            .frame(height: 4).frame(maxHeight: .infinity)
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(height: 19)
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(.white.opacity(0.12), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
    }

    private func line(_ title: String, _ symbol: String, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 18).foregroundStyle(.white.opacity(0.75))
                Text(title).font(.system(size: 12.5, weight: .medium))
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.safetyOrange) }
            }
            .padding(.horizontal, 8).frame(height: 27)
            .background(.white.opacity(on ? 0.1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pill(_ title: String, _ symbol: String, trailing: String? = nil, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
                if let trailing { Image(systemName: trailing).font(.system(size: 9)) }
            }
            .padding(.horizontal, 11).frame(height: 28)
            .foregroundStyle(on ? Color.black : .white)
            .background(on ? Color.safetyOrange : .white.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func round(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                .background(.white.opacity(0.12), in: .circle).contentShape(.circle)
        }
        .help(help).accessibilityLabel(help)
    }
}

private extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}
