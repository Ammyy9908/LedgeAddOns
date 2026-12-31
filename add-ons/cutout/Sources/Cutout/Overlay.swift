import AppKit
import Combine
import CutoutCore
import SwiftUI

/// The paused screen, on every display, while the person picks. Escape or a right-click cancels.
@MainActor
final class Overlay {
    enum Choice {
        case area(CGRect, on: Paused), window(Elements.Found, on: Paused), screen(Paused), text(CGRect, on: Paused), scroll(CGRect, on: Paused), color(String)
        /// Let the person carry on for some seconds, then pause again.
        case wait(Int)
    }

    private var panels: [PausedPanel] = []
    private var done: ((Choice?) -> Void)?
    private let queue = DispatchQueue(label: "app.ledge.cutout.elements", qos: .userInteractive)

    var isOpen: Bool { !panels.isEmpty }

    /// Nil when the person cancels.
    func pick(_ model: PickModel, from paused: [Paused], elements: Elements) async -> Choice? {
        close(nil)
        return await withCheckedContinuation { waiting in
            done = { waiting.resume(returning: $0) }
            model.choose = { [weak self] in self?.close($0) }
            model.hidden = false
            for screen in paused {
                guard let place = NSScreen.screens.first(where: { $0.displayID == screen.id }) else { continue }
                let view = PausedView(model, paused: screen, elements: elements, queue: queue)
                panels.append(PausedPanel(view, on: place))
            }
            guard !panels.isEmpty else { return close(nil) }
            panels.forEach { $0.orderFrontRegardless() }
            let pointed = panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels[0]
            pointed.makeKey()
            (pointed.contentView as? PausedView)?.addToolbar(above: pointed.screen?.visibleFrame.minY ?? pointed.frame.minY)
            NSCursor.crosshair.set()
        }
    }

    func close(_ choice: Choice?) {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        NSCursor.arrow.set()
        let done = done
        self.done = nil
        done?(choice)
    }
}

extension NSScreen {
    static func with(_ display: CGDirectDisplayID) -> NSScreen? { screens.first { $0.displayID == display } ?? main }
    var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

private final class PausedPanel: NSPanel {
    init(_ view: PausedView, on screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        // Over the menu bar, the Dock and Ledge's notch.
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        contentView = view
        setFrame(screen.frame, display: true)
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
    // Here, so it also cancels while a size is being typed.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { (contentView as? PausedView)?.cancelOperation(nil) } else { super.sendEvent(event) }
    }
    // The menu bar's strip is part of the picture.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

final class PausedView: NSView {
    private let model: PickModel, paused: Paused, elements: Elements, queue: DispatchQueue
    private let shade = CAShapeLayer(), edge = CAShapeLayer(), label = CATextLayer(), pill = CALayer()
    private let loupe = CALayer(), middle = CALayer()
    private var toolbar: NSView?
    private var watching: AnyCancellable?
    private var start: CGPoint?
    private var found: Elements.Found?
    /// Where to look next. One question at a time, always about the newest place.
    private var next: CGPoint?, looking = false

    init(_ model: PickModel, paused: Paused, elements: Elements, queue: DispatchQueue) {
        (self.model, self.paused, self.elements, self.queue) = (model, paused, elements, queue)
        super.init(frame: CGRect(origin: .zero, size: paused.frame.size))
        let root = CALayer()
        root.contents = paused.picture
        layer = root
        wantsLayer = true
        shade.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        shade.fillRule = .evenOdd
        edge.fillColor = nil
        edge.strokeColor = Ink.orange.color
        edge.lineWidth = 2
        pill.backgroundColor = NSColor.black.cgColor
        pill.cornerRadius = 10
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        label.fontSize = 11
        label.alignmentMode = .center
        label.contentsScale = 2
        pill.addSublayer(label)
        loupe.frame.size = CGSize(width: 130, height: 130)
        loupe.magnificationFilter = .nearest
        (loupe.cornerRadius, loupe.masksToBounds, loupe.borderWidth, loupe.borderColor) = (20, true, 2, .white)
        let cell = loupe.frame.width / CGFloat(Loupe.reach * 2 + 1)
        middle.frame = CGRect(x: cell * CGFloat(Loupe.reach), y: cell * CGFloat(Loupe.reach), width: cell, height: cell).insetBy(dx: -1, dy: -1)
        (middle.borderWidth, middle.borderColor) = (2, Ink.orange.color)
        loupe.addSublayer(middle)
        [shade, edge, loupe, pill].forEach(root.addSublayer)
        show(nil)
        // The model says it's about to change, so look once it has.
        watching = model.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.refresh() } }
        setAccessibilityLabel("The paused screen. Escape cancels.")
    }

    required init?(coder: NSCoder) { nil }

    /// `floor` is where the Dock ends, on the desktop.
    func addToolbar(above floor: CGFloat) {
        let host = FirstClickView(rootView: ToolbarView(model: model, screen: paused))
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.centerXAnchor.constraint(equalTo: centerXAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(max(floor - (window?.frame.minY ?? 0), 0) + 24)),
        ])
        toolbar = host
    }

    private func refresh() {
        toolbar?.isHidden = model.hidden || start != nil
        window?.invalidateCursorRects(for: self)
        guard start == nil else { return }
        found = nil
        if let next { look(at: next) } else { show(nil) }
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
        if let toolbar, !toolbar.isHidden { addCursorRect(toolbar.frame, cursor: .arrow) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers?.uppercased()
        if key == " " { model.hidden.toggle() } else if let mode = Mode.allCases.first(where: { $0.letter == key }) {
            if mode == .screen { model.choose(.screen(paused)) } else { model.mode = mode }
        }
    }
    override func cancelOperation(_ sender: Any?) { model.choose(nil) }
    override func rightMouseDown(with event: NSEvent) { model.choose(nil) }

    /// Points from the top left of the main display.
    private func place(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: paused.frame.minX + point.x, y: paused.frame.minY + bounds.height - point.y)
    }

    private func isOnToolbar(_ event: NSEvent) -> Bool {
        guard let toolbar, !toolbar.isHidden else { return false }
        return toolbar.frame.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) { window?.makeKey(); mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { if isOnToolbar(event) { leave() } else { look(at: place(event)) } }
    override func mouseExited(with event: NSEvent) { leave() }
    private func leave() {
        next = nil
        if start == nil { (found, _) = (nil, show(nil)) }
    }

    private var drags: Bool { model.mode == .text || model.mode == .scroll || model.mode == .area && model.size == nil }

    private func dragged(to point: CGPoint) -> CGRect? {
        start.flatMap { Picking.area(from: $0, to: point, on: paused.frame, ratio: model.mode == .area ? model.ratio.value : nil) }
    }

    override func mouseDown(with event: NSEvent) {
        // Takes the keyboard back from a size field.
        window?.makeFirstResponder(self)
        guard drags else { return look(at: place(event)) }
        start = place(event)
        toolbar?.isHidden = true
    }

    override func mouseDragged(with event: NSEvent) { if start != nil { show(dragged(to: place(event))) } else { look(at: place(event)) } }

    override func mouseUp(with event: NSEvent) {
        let point = place(event)
        if start != nil {
            let area = dragged(to: point)
            start = nil
            guard let area else { return refresh() }
            return switch model.mode {
            case .text: model.choose(.text(area, on: paused))
            case .scroll: model.choose(.scroll(area, on: paused))
            default: model.choose(.area(area, on: paused))
            }
        }
        switch model.mode {
        case .area: if let size = model.size { model.choose(.area(Picking.area(size, around: point, on: paused.frame), on: paused)) }
        case .color: if let loupe = magnified(point) { model.choose(.color(loupe.hex)) }
        case .window: if let found { model.choose(.window(found, on: paused)) }
        case .element: if let found { model.choose(.area(found.frame, on: paused)) }
        case .screen, .text, .scroll: break
        }
    }

    private func magnified(_ point: CGPoint) -> Loupe? {
        let scale = CGFloat(paused.picture.width) / paused.frame.width
        return Loupe(CGPoint(x: (point.x - paused.frame.minX) * scale, y: (point.y - paused.frame.minY) * scale), in: paused.picture)
    }

    private func look(at point: CGPoint) {
        next = point
        let mode = model.mode
        guard mode == .element || mode == .window else {
            if mode == .color { return showColor(at: point) }
            return show(model.size.map { Picking.area($0, around: point, on: paused.frame) })
        }
        guard !looking else { return }
        looking = true
        queue.async { [weak self, elements] in
            let found = mode == .window ? elements.window(at: point) : elements.element(at: point)
            DispatchQueue.main.async { self?.looked(at: point, mode, found) }
        }
    }

    private func looked(at point: CGPoint, _ mode: Mode, _ found: Elements.Found?) {
        looking = false
        guard let next else { return }
        // The pointer or the toolbar moved on while an app was answering.
        if next != point || mode != model.mode { return look(at: next) }
        self.found = found
        show(found?.frame.intersection(paused.frame))
    }

    // MARK: Showing

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func showColor(at point: CGPoint) {
        guard let found = magnified(point) else { return show(nil) }
        quietly {
            // Not dimmed, or every colour would look darker than it is.
            shade.isHidden = true
            edge.isHidden = true
            loupe.isHidden = false
            pill.isHidden = false
            loupe.contents = found.picture
            let x = point.x - paused.frame.minX, y = bounds.height - (point.y - paused.frame.minY), side = loupe.frame.width
            // Up and right of the pointer, or on its other side at the display's edge.
            loupe.frame.origin = CGPoint(x: x + 20 + side < bounds.width ? x + 20 : x - 20 - side, y: y + 50 + side < bounds.height ? y + 50 : y - 20 - side)
            place(found.hex, x: loupe.frame.midX, y: loupe.frame.minY - 26)
        }
    }

    private func place(_ text: String, x: CGFloat, y: CGFloat) {
        label.string = text
        pill.frame = CGRect(x: min(max(x - 45, 4), bounds.width - 94), y: y, width: 90, height: 20)
        label.frame = CGRect(x: 0, y: 3, width: 90, height: 14)
    }

    private func show(_ area: CGRect?) {
        quietly {
            let path = CGMutablePath()
            path.addRect(bounds)
            shade.isHidden = model.mode == .color
            loupe.isHidden = true
            edge.isHidden = area == nil
            pill.isHidden = area == nil
            if let area {
                let local = CGRect(x: area.minX - paused.frame.minX, y: bounds.height - (area.maxY - paused.frame.minY), width: area.width, height: area.height)
                path.addRect(local)
                edge.path = CGPath(rect: local.insetBy(dx: -1, dy: -1), transform: nil)
                // Under the area, or inside its bottom when there's no room below.
                place("\(Int(area.width)) × \(Int(area.height))", x: local.midX, y: local.minY >= 28 ? local.minY - 26 : local.minY + 6)
            }
            shade.path = path
        }
    }
}
