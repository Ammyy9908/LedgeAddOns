import AppKit
import CutoutCore
import SwiftUI

/// What the toolbar is set to, shared by the paused screen on every display.
@MainActor
final class PickModel: ObservableObject {
    @Published var mode: Mode
    @Published var ratio = Backdrop.Ratio.auto
    /// In points, as typed.
    @Published var width = ""
    @Published var height = ""
    /// Out of the way of what's under it, with Space.
    @Published var hidden = false
    var choose: (Overlay.Choice?) -> Void = { _ in }

    init(_ mode: Mode) { self.mode = mode }

    /// The exact size to capture, when both numbers are typed.
    var size: CGSize? { mode == .area ? Picking.size(width, height) : nil }
}

/// At the bottom of the paused screen. No menus: they'd open behind it.
struct ToolbarView: View {
    @ObservedObject var model: PickModel
    let screen: Paused
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 8) {
            if model.mode == .area { sizes }
            HStack(spacing: 4) {
                ForEach(Mode.captures + [.scroll, .text, .color], id: \.self) { mode in
                    Button { pick(mode) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: mode.symbol).font(.system(size: 16)).frame(height: 20)
                            Text(mode.title).font(.system(size: 10, weight: .medium))
                        }
                        .frame(width: 66, height: 44).modifier(Lit(on: model.mode == mode))
                    }
                    .help("\(mode.title) (\(mode.letter))").accessibilityLabel(mode.title).accessibilityAddTraits(model.mode == mode ? .isSelected : [])
                }
                Divider().frame(height: 32).padding(.horizontal, 4)
                VStack(spacing: 3) {
                    HStack(spacing: 2) {
                        ForEach([3, 5, 10], id: \.self) { seconds in
                            Button("\(seconds)s") { model.choose(.wait(seconds)) }
                                .frame(width: 28, height: 20).modifier(Lit(on: false))
                                .help("Carry on for \(seconds) seconds, then pause again").accessibilityLabel("Wait \(seconds) seconds, then pause again")
                        }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    Text("Timer").font(.system(size: 10, weight: .medium))
                }
                Divider().frame(height: 32).padding(.horizontal, 4)
                Button { model.choose(nil) } label: { Image(systemName: "xmark").frame(width: 30, height: 44).contentShape(.rect) }
                    .help("Cancel (Escape)").accessibilityLabel("Cancel")
            }
            .padding(6).modifier(Bar())
            Text(hint).font(.system(size: 11)).padding(.horizontal, 10).frame(height: 22).background(.black.opacity(0.75), in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var sizes: some View {
        HStack(spacing: 4) {
            ForEach([Backdrop.Ratio.auto, .square, .standard, .wide, .portrait, .tall], id: \.self) { ratio in
                Button(ratio == .auto ? "Any" : ratio.rawValue) { (model.ratio, model.width, model.height, typing) = (ratio, "", "", false) }
                    .frame(width: 40, height: 26).modifier(Lit(on: model.ratio == ratio && model.size == nil))
                    .accessibilityAddTraits(model.ratio == ratio && model.size == nil ? .isSelected : [])
            }
            Divider().frame(height: 18).padding(.horizontal, 4)
            field("Width", $model.width)
            Text("×")
            field("Height", $model.height)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(6).modifier(Bar())
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text).textFieldStyle(.plain).multilineTextAlignment(.center).focused($typing)
            .frame(width: 58, height: 26).background(.white.opacity(0.12), in: .rect(cornerRadius: 7)).accessibilityLabel("\(title) in points")
    }

    private func pick(_ mode: Mode) {
        typing = false
        if mode == .screen { model.choose(.screen(screen)) } else { model.mode = mode }
    }

    private var hint: String {
        let what = switch model.mode {
        case .element: "Click an element"
        case .area where model.size != nil: "Click where it goes"
        case .area: "Drag over an area"
        case .window: "Click a window"
        case .screen: ""
        case .scroll: "Drag over the part that scrolls"
        case .text: "Drag over the text to copy"
        case .color: "Click to copy the colour"
        }
        return "\(what)  ·  Space hides this  ·  Esc cancels"
    }
}

private struct Lit: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { content.background(.white.opacity(on ? 0.2 : 0.06), in: .rect(cornerRadius: 8)).contentShape(.rect) }
}

private struct Bar: ViewModifier {
    func body(content: Content) -> some View {
        content.background(.black, in: .rect(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.14)))
    }
}

/// Counts down in a corner without taking the keyboard, so open menus stay open. A click on it cancels.
@MainActor
final class Countdown {
    private var panel: NSPanel?
    private var counting: Task<Bool, Never>?

    var isRunning: Bool { counting != nil }
    func cancel() { counting?.cancel() }

    /// False when it was cancelled.
    func run(_ seconds: Int, on display: CGDirectDisplayID) async -> Bool {
        let counting = Task {
            for left in stride(from: seconds, to: 0, by: -1) {
                show(left, on: display)
                do { try await Task.sleep(for: .seconds(1)) } catch { return false }
            }
            return true
        }
        self.counting = counting
        let finished = await counting.value
        self.counting = nil
        panel?.orderOut(nil)
        panel = nil
        return finished
    }

    private func show(_ left: Int, on display: CGDirectDisplayID) {
        let view = CountdownView(left: left) { [weak self] in self?.cancel() }
        if let host = panel?.contentView as? NSHostingView<CountdownView> { return host.rootView = view }
        panel = NSPanel(floating: FirstClickView(rootView: view), on: display)
        panel?.level = .statusBar
        panel?.orderFrontRegardless()
    }
}

struct CountdownView: View {
    let left: Int
    let cancel: () -> Void

    var body: some View {
        Button(action: cancel) {
            VStack(spacing: 2) {
                Text("\(left)").font(.system(size: 34, weight: .bold)).monospacedDigit()
                Text("Cancel").font(.system(size: 10, weight: .medium)).opacity(0.7)
            }
            .frame(width: 84, height: 84).background(.black, in: .rect(cornerRadius: 20)).contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel("Pausing the screen in \(left) seconds. Cancel.")
    }
}
