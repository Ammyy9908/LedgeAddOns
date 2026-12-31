import AppKit
import CutoutCore

/// Captures kept on top of everything, to look at while working. Drag to move, drag an edge to resize.
@MainActor
final class Pins {
    struct Actions {
        var copy, save, edit: () -> Void
    }

    private var panels: [NSPanel] = []

    func add(_ picture: CGImage, unit: CGFloat, on display: CGDirectDisplayID, actions: Actions) {
        let room = NSScreen.with(display)?.visibleFrame ?? .zero
        let full = CGSize(width: CGFloat(picture.width) / unit, height: CGFloat(picture.height) / unit)
        // As big as it was on screen, unless that would hide everything else.
        let scale = min(1, room.width * 0.6 / full.width, room.height * 0.6 / full.height)
        let size = CGSize(width: full.width * scale, height: full.height * scale)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.float()
        panel.contentAspectRatio = size
        let smallest = min(1, 48 / min(size.width, size.height))
        panel.contentMinSize = CGSize(width: size.width * smallest, height: size.height * smallest)
        let view = PinView(picture, actions: actions)
        view.close = { [weak self, weak panel] in
            panel?.orderOut(nil)
            self?.panels.removeAll { $0 === panel }
        }
        view.closeAll = { [weak self] in self?.closeAll() }
        panel.contentView = view
        // Each a little lower than the last, so none hides another.
        let step = CGFloat(panels.count % 8) * 24
        panel.setFrameOrigin(CGPoint(x: room.midX - size.width / 2 + step, y: room.midY - size.height / 2 - step))
        panel.orderFrontRegardless()
        panels.append(panel)
    }

    func closeAll() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

final class PinView: NSView {
    var close: () -> Void = {}, closeAll: () -> Void = {}
    private let actions: Pins.Actions
    private let button = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")!, target: nil, action: nil)

    init(_ picture: CGImage, actions: Pins.Actions) {
        self.actions = actions
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contents = picture
        layer?.contentsGravity = .resize
        button.isBordered = false
        button.target = self
        button.action = #selector(shut)
        button.symbolConfiguration = .init(pointSize: 18, weight: .semibold).applying(.init(paletteColors: [.white, .black]))
        // Unseen until the pointer comes, but always there for VoiceOver.
        button.alphaValue = 0
        button.frame = CGRect(x: 4, y: 4, width: 24, height: 24)
        addSubview(button)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Pinned capture")
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { button.alphaValue = 1 }
    override func mouseExited(with event: NSEvent) { button.alphaValue = 0 }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Copy", #selector(copyIt)), ("Save", #selector(saveIt)), ("Edit", #selector(editIt)), ("", nil), ("Close", #selector(shut)), ("Close all pins", #selector(shutAll))] {
            guard let action else { menu.addItem(.separator()); continue }
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        return menu
    }

    @objc private func copyIt() { actions.copy() }
    @objc private func saveIt() { actions.save() }
    @objc private func editIt() { close(); actions.edit() }
    @objc private func shut() { close() }
    @objc private func shutAll() { closeAll() }
}
