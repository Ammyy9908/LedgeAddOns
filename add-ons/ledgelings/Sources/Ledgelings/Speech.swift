import AppKit
import LedgelingsCore
import SwiftUI

extension Color {
    // Ledge's Ink, Paper and Safety orange.
    static let ink = Color(red: 0x12 / 255, green: 0x12 / 255, blue: 0x12 / 255)
    static let paper = Color(red: 0xEF / 255, green: 0xEB / 255, blue: 0xE3 / 255)
    static let safetyOrange = Color(red: 1, green: 0x5B / 255, blue: 0x1F / 255)
}

/// What's drawn around the pet: a bubble over it, what Claude is doing beside it, and hearts, treats and Zs. It takes no
/// clicks, so whatever is under it still works.
@MainActor
final class Speech {
    private let model = SpeechModel()
    private let panel: NSPanel
    private var bubbleEnds: Task<Void, Never>?
    private var propEnds: Task<Void, Never>?
    static let width: CGFloat = 440

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.overlay()
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: SpeechView(model: model))
    }

    func say(_ text: String, symbol: String? = nil, for seconds: Double) {
        model.bubble = .init(text: text, symbol: symbol)
        bubbleEnds?.cancel()
        bubbleEnds = after(seconds) { $0.model.bubble = nil }
        update()
    }

    func hush() { bubbleEnds?.cancel(); model.bubble = nil; update() }

    func show(_ sprite: Sprite, for seconds: Double) {
        model.prop = sprite
        propEnds?.cancel()
        propEnds = after(seconds) { $0.model.prop = nil }
        update()
    }

    func clear() {
        propEnds?.cancel()
        model.prop = nil
        model.step = nil
        model.asleep = false
        hush()
    }

    private func after(_ seconds: Double, _ change: @escaping @MainActor (Speech) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            change(self)
            update()
        }
    }

    func place(over pet: CGRect, on ground: CGRect, step: ClaudeWatch.Step?, asleep: Bool, scale: Int) {
        // Setting only what changed: each set redraws.
        if model.step != step { model.step = step }
        if model.asleep != asleep { model.asleep = asleep }
        if model.pet != pet.size { model.pet = pet.size }
        if model.scale != scale { model.scale = scale }
        let left = min(max(pet.midX - Self.width / 2, ground.minX), max(ground.minX, ground.maxX - Self.width))
        if model.middle != pet.midX - left { model.middle = pet.midX - left }
        panel.setFrame(CGRect(x: left, y: pet.minY, width: Self.width, height: pet.height + 100), display: true)
        update()
    }

    private func update() {
        let empty = model.bubble == nil && model.prop == nil && model.step == nil && !model.asleep
        if empty { panel.orderOut(nil) } else if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

@MainActor
private final class SpeechModel: ObservableObject {
    struct Bubble: Equatable { var text: String; var symbol: String? }
    @Published var bubble: Bubble?
    @Published var step: ClaudeWatch.Step?
    @Published var prop: Sprite?
    @Published var asleep = false
    @Published var middle = Speech.width / 2
    @Published var pet = CGSize(width: 54, height: 51)
    @Published var scale = 3
}

struct SpriteImage: View {
    let sprite: Sprite
    let scale: CGFloat

    var body: some View {
        if let image = sprite.image() {
            Image(decorative: image, scale: 1).interpolation(.none).resizable()
                .frame(width: CGFloat(sprite.width) * scale, height: CGFloat(sprite.height) * scale)
        }
    }
}

private struct SpeechView: View {
    @ObservedObject var model: SpeechModel

    private var prop: Sprite? { model.prop ?? (model.asleep ? Companion.snooze : nil) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if let step = model.step { tag(step) }
            VStack(spacing: 5) {
                if let bubble = model.bubble { self.bubble(bubble) }
                if let prop { SpriteImage(sprite: prop, scale: CGFloat(model.scale) * 0.7).offset(x: tailOffset) }
            }
            .frame(width: Self.room, alignment: alignment)
            .offset(x: roomLeft, y: -model.pet.height - 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The bubble's room is centred on the pet, except near the screen's edge, where it stays inside.
    private static let room: CGFloat = 260
    private var roomLeft: CGFloat { min(max(model.middle - Self.room / 2, 4), Speech.width - Self.room - 4) }
    private var alignment: Alignment {
        let offset = model.middle - roomLeft - Self.room / 2
        return offset < -20 ? .leading : offset > 20 ? .trailing : .center
    }
    /// How far the pet is from the middle of what's drawn over it, when that's pinned to an edge.
    private var tailOffset: CGFloat {
        guard alignment != .center, model.bubble == nil else { return 0 }
        return alignment == .leading ? max(0, model.middle - roomLeft - 12) : min(0, model.middle - roomLeft - Self.room + 12)
    }

    private func bubble(_ bubble: SpeechModel.Bubble) -> some View {
        HStack(spacing: 6) {
            if let symbol = bubble.symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
            Text(bubble.text).font(.system(size: 12.5, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Color.paper, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ink, lineWidth: 2))
    }

    private func tag(_ step: ClaudeWatch.Step) -> some View {
        let label = HStack(spacing: 5) {
            Image(systemName: step.symbol).font(.system(size: 9, weight: .bold))
            Text(step.text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(Color.paper)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Color.ink.opacity(0.88), in: .capsule)
        // On the side with room for it.
        let left = model.middle >= Speech.width / 2 - 1
        let room = left ? model.middle - model.pet.width / 2 - 3 : Speech.width - model.middle - model.pet.width / 2 - 3
        return label.frame(width: max(0, room), alignment: left ? .trailing : .leading)
            .offset(x: left ? 0 : model.middle + model.pet.width / 2 + 3, y: -CGFloat(model.scale) * 3)
    }
}
