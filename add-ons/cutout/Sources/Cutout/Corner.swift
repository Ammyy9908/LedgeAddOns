import AppKit
import SwiftUI

/// The last capture, in the bottom right corner of its display until the person closes it.
@MainActor
final class Corner {
    struct Actions {
        var copy, save, shelf: () async -> Bool
        var edit, pin: () -> Void
    }

    private var panel: NSPanel?

    func show(_ picture: CGImage, file: @escaping () -> URL?, on display: CGDirectDisplayID, actions: Actions) {
        close()
        let view = CornerView(picture: picture, file: file, actions: actions) { [weak self] in self?.close() }
        let host = FirstClickView(rootView: view)
        let panel = NSPanel(floating: host, on: display)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

extension NSPanel {
    /// On top, on every desktop, and never taking the keyboard from the app being used.
    func float() {
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    /// As big as its view, in the bottom right corner of a display.
    convenience init(floating view: NSView, on display: CGDirectDisplayID) {
        self.init(contentRect: CGRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        float()
        contentView = view
        let room = NSScreen.with(display)?.visibleFrame ?? .zero
        setFrameOrigin(CGPoint(x: room.maxX - frame.width - 16, y: room.minY + 16))
    }
}

/// The first click on a window that isn't in front reaches its buttons.
final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct CornerView: View {
    let picture: CGImage
    let file: () -> URL?
    let actions: Corner.Actions
    let close: () -> Void
    @State private var done: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(decorative: picture, scale: 2)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 284, height: 160)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 8))
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityLabel("The capture. Drag it into an app.")
                .onDrag { file().flatMap(NSItemProvider.init(contentsOf:)) ?? NSItemProvider() }
            HStack(spacing: 6) {
                button("Copy", actions.copy)
                button("Save", actions.save)
                button("Shelf", actions.shelf)
                Button(action: actions.edit) { pill("Edit", .white) }
                Button(action: actions.pin) { pill("Pin", .white) }.help("Keep it on top of other windows")
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").frame(width: 26, height: 26).contentShape(.rect) }
                    .help("Close").accessibilityLabel("Close")
            }
            .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(10)
        .frame(width: 304)
        .background(.black, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.14)))
    }

    private func button(_ title: String, _ action: @escaping () async -> Bool) -> some View {
        Button { Task { if await action() { done = title } } } label: { pill(title, done == title ? .green : .white) }
            .accessibilityValue(done == title ? "Done" : "")
    }

    private func pill(_ title: String, _ color: Color) -> some View {
        Text(title).foregroundStyle(color).padding(.horizontal, 9).frame(height: 26).background(.white.opacity(0.12), in: .capsule)
    }
}
