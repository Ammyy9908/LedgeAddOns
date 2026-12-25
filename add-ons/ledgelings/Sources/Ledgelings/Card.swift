import AppKit
import LedgelingsCore
import SwiftUI

/// The companion's card, over the pet: how it is, what to do with it, and who else could be out instead.
@MainActor
final class CardPanel: NSPanel {
    private var monitors: [Any] = []
    private weak var pet: Pet?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        overlay()
        hasShadow = true
    }

    /// The keyboard reaches the card's buttons without Ledge or the pet becoming the front app.
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    func open(for pet: Pet, above frame: CGRect) {
        self.pet = pet
        refresh()
        guard let size = contentView?.fittingSize else { return }
        let room = (NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(frame.midX - size.width / 2, room.minX + 8), room.maxX - size.width - 8)
        // Over the pet, or under it when it was carried to the top.
        let y = frame.maxY + 8 + size.height <= room.maxY ? frame.maxY + 8 : max(room.minY, frame.minY - size.height - 8)
        setFrame(CGRect(x: x, y: y, width: size.width, height: size.height), display: true)
        makeKeyAndOrderFront(nil)
        let outside: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // Clicks in other apps; the pet's own click closes it through `toggleCard`.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: outside, handler: { [weak self] _ in self?.close() }) { monitors.append(monitor) }
    }

    override func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        orderOut(nil)
    }

    func refresh() {
        guard let pet else { return }
        if let host = contentView as? NSHostingView<CardView> { host.rootView = CardView(pet: pet) } else {
            contentView = NSHostingView(rootView: CardView(pet: pet))
        }
    }
}

struct CardView: View {
    /// Not observed: `CardPanel.refresh` sends a new view when the pet changes.
    let pet: Pet
    /// Makes each new view differ, so SwiftUI draws it.
    let made = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SpriteImage(sprite: pet.companion.sprite(pet.isNapping ? .sleep : .sit), scale: 2)
                    .frame(width: 40, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(pet.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    HStack(spacing: 4) {
                        Text("\(pet.isNapping ? "Napping" : pet.care.mood().words) · \(pet.care.stars)")
                        Image(systemName: "star.fill").font(.system(size: 9))
                    }
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    .accessibilityElement().accessibilityLabel("\(pet.care.mood().words), \(pet.care.stars) stars")
                }
                Spacer(minLength: 0)
                Button { pet.setVisible(false) } label: {
                    Image(systemName: "eye.slash").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26)
                        .background(.white.opacity(0.1), in: .circle)
                }
                .help("Put away. Bring it back in Ledge's Settings, Ledgelings.")
                .accessibilityLabel("Put away")
            }
            HStack(spacing: 8) {
                action("Feed", "fork.knife", pet.feed)
                action("Play", "tennisball.fill", pet.play)
                action(pet.isNapping ? "Wake" : "Nap", pet.isNapping ? "sun.max.fill" : "moon.zzz.fill", pet.nap)
            }
            HStack(spacing: 8) { ForEach(Companion.allCases, id: \.self, content: friend) }
            if let line = claudeLine {
                Text(line).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: 252)
        .background(Color.black, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.12)))
    }

    private var claudeLine: String? {
        guard pet.connected else { return "Connect Claude Code in Ledge's Settings and \(pet.name) works along." }
        return switch pet.claudeIsAt {
        case .idle: nil
        case .asking: "Claude needs you."
        case .working(let step): step.map { "Claude: \($0.text)" } ?? "Claude is on it."
        }
    }

    private func action(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(height: 18)
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(.white.opacity(0.1), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
    }

    private func friend(_ other: Companion) -> some View {
        let out = other == pet.companion
        return Button { pet.choose(other) } label: {
            VStack(spacing: 4) {
                SpriteImage(sprite: other.sprite(.sit), scale: 2)
                Text(pet.name(of: other)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(.white.opacity(out ? 0.16 : 0.06), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(out ? Color.safetyOrange : .clear, lineWidth: 1.5))
            .contentShape(.rect)
        }
        .accessibilityLabel("\(pet.name(of: other)) the \(other.kind.lowercased())")
        .accessibilityAddTraits(out ? .isSelected : [])
    }
}
