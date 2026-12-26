import AppKit
import ClackCore
import SwiftUI

/// The little keyboard that types a line while a sound plays, so it's heard as typing. It never takes the keyboard or
/// the pointer, and goes away by itself.
@MainActor
final class Preview {
    static let shared = Preview()
    private static let line = "Hi, I'm Clack"

    private let state = Typing()
    private var panel: NSPanel?
    private var typing: Task<Void, Never>?

    func play(_ sound: Sound, on player: Player) {
        typing?.cancel()
        state.typed = ""
        state.pressed = nil
        state.colour = Color(nsColor: Keycap.colour(sound))
        state.letter = Color(nsColor: Keycap.letter(sound))
        state.name = sound.name
        show()
        typing = Task {
            do {
                try await Task.sleep(for: .milliseconds(250))
                for (index, letter) in (Self.line + "\n").enumerated() {
                    let clip = letter == " " ? "space" : letter == "\n" ? "return" : String(index * 5 % Clip.letters)
                    state.pressed = letter.lowercased()
                    player.play(clip + ".down", of: sound)
                    if letter != "\n" { state.typed.append(letter) }
                    try await Task.sleep(for: .milliseconds(70))
                    state.pressed = nil
                    player.play(clip + ".up", of: sound)
                    try await Task.sleep(for: .milliseconds(letter == " " ? 110 : 60))
                }
                try await Task.sleep(for: .seconds(1))
                panel?.orderOut(nil)
            } catch {}  // Another preview took over.
        }
    }

    private func show() {
        let panel = panel ?? {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = NSHostingView(rootView: Keyboard(state: state))
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = panel
            return panel
        }()
        let size = panel.contentView?.fittingSize ?? .zero
        // The screen the pointer is on, where the button was just pressed.
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 48, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

@MainActor
final class Typing: ObservableObject {
    @Published var typed = ""
    @Published var pressed: String?
    @Published var colour = Color.white
    @Published var letter = Color.white
    @Published var name = ""
}

struct Keyboard: View {
    @ObservedObject var state: Typing

    var body: some View {
        VStack(spacing: 6) {
            Text(state.typed + "|").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).frame(height: 20)
            Text(state.name).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).padding(.bottom, 4)
            ForEach(["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,."], id: \.self) { row in
                HStack(spacing: 5) { ForEach(row.map(String.init), id: \.self) { key($0, label: $0.uppercased(), width: 22) } }
            }
            HStack(spacing: 5) {
                key(" ", label: "space", width: 130)
                key("\n", label: "return", width: 49)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .accessibilityHidden(true)
    }

    private func key(_ key: String, label: String, width: CGFloat) -> some View {
        let down = state.pressed == key
        return Text(label)
            .font(.system(size: 10, weight: .medium)).foregroundStyle(down ? state.letter : .white)
            .frame(width: width, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(down ? state.colour : Color(white: 0.17)))
            .offset(y: down ? 1.5 : 0)
    }
}
