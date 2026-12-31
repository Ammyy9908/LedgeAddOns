import AppKit
import Combine
import CutoutCore
import SwiftUI

/// The window where a capture is marked up. Closing it keeps the changes, as Done does; undo takes them back.
@MainActor
final class Editor: NSObject, NSWindowDelegate {
    var done: ((Drawing) -> Void)?
    private let model: EditorModel, window: EditorWindow, display: CGDirectDisplayID
    /// Gets the keyboard back when the last editor closes.
    private var before: NSRunningApplication?

    init(_ drawing: Drawing, on display: CGDirectDisplayID, looks: Looks, copy: @escaping (Drawing) -> Bool, save: @escaping (Drawing) -> Bool) {
        self.display = display
        model = EditorModel(drawing, copy: copy, save: save) { $0.isEmpty ? try? await Screen.wallpaper(display) : await Photos.full($0) }
        window = EditorWindow(model, looks: looks)
        super.init()
        window.delegate = self
        model.close = { [weak self] in self?.window.close() }
    }

    func open() {
        let front = NSWorkspace.shared.frontmostApplication
        before = front?.processIdentifier == getpid() ? nil : front
        let room = NSScreen.with(display)?.visibleFrame ?? .zero
        let size = CGSize(width: model.area.width / model.drawing.unit + 48, height: model.area.height / model.drawing.unit + 160)
        window.setContentSize(CGSize(width: min(max(size.width, 760), room.width * 0.85), height: min(max(size.height, 460), room.height * 0.85)))
        window.setFrameOrigin(CGPoint(x: room.midX - window.frame.width / 2, y: room.midY - window.frame.height / 2))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Without keeping anything: the add-on is being turned off.
    func close() {
        done = nil
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        model.endText()
        let done = done
        self.done = nil
        done?(model.drawing)
        before?.activate()
    }
}

@MainActor
final class EditorModel: ObservableObject {
    @Published var drawing: Drawing
    @Published var tool = Tool.arrow { didSet { if tool != oldValue { endText(); selected = nil } } }
    @Published var ink = Ink.orange { didSet { restyle { $0.ink = ink } } }
    @Published var size = Size.medium { didSet { restyle { $0.size = size } } }
    @Published var selected: Mark.ID?
    /// Being drawn, moved or typed, so not in the drawing yet.
    @Published var current: Mark?
    @Published var showsBackdrops = false
    /// "Copied" or "Saved", until the next change.
    @Published var said: String?
    private let copyOut, saveOut: (Drawing) -> Bool
    private let findPhoto: (String) async -> CGImage?
    /// Counts choices, so a picture that's slow to open never replaces a later one.
    private var choices = 0
    var close: () -> Void = {}
    /// Puts what's being typed into the drawing. The canvas has the text field.
    var endText: () -> Void = {}

    init(_ drawing: Drawing, copy: @escaping (Drawing) -> Bool, save: @escaping (Drawing) -> Bool, photo: @escaping (String) async -> CGImage?) {
        (self.drawing, copyOut, saveOut, findPhoto) = (drawing, copy, save, photo)
        showsBackdrops = drawing.backdrop != nil
    }

    /// The part on show. Cropping needs all of it.
    var area: CGRect { tool == .crop ? drawing.bounds : drawing.canvas }

    func fill(_ fill: Backdrop.Fill) {
        var backdrop = drawing.backdrop ?? Backdrop(fill)
        backdrop.fill = fill
        stand(on: backdrop)
    }

    func restand(continuing: Bool = false, _ change: (inout Backdrop) -> Void) {
        guard var backdrop = drawing.backdrop else { return }
        change(&backdrop)
        stand(on: backdrop, continuing: continuing)
    }

    func stand(on backdrop: Backdrop?, continuing: Bool = false) {
        endText()
        said = nil
        if tool == .crop { tool = .select }
        choices += 1
        let choice = choices
        guard let path = backdrop?.fill.photo, drawing.photos[path] == nil else { return drawing.stand(on: backdrop, continuing: continuing) }
        Task {
            let photo = await findPhoto(path)
            guard choice == choices else { return }
            guard let photo else { return said = path.isEmpty ? "Couldn't get the wallpaper" : "Couldn't open the picture" }
            drawing.photos[path] = photo
            drawing.stand(on: backdrop)
        }
    }

    private func restyle(_ change: (inout Mark) -> Void) {
        if current != nil { change(&current!) } else if var mark = drawing.marks.first(where: { $0.id == selected }) {
            change(&mark)
            drawing.put(mark)
        }
    }

    func undo() { step { $0.undo() } }
    func redo() { step { $0.redo() } }
    private func step(_ change: (inout Drawing) -> Void) {
        endText()
        change(&drawing)
        if !drawing.marks.contains(where: { $0.id == selected }) { selected = nil }
    }

    func remove() {
        guard let selected else { return }
        drawing.remove(selected)
        self.selected = nil
    }

    func copy() { endText(); said = copyOut(drawing) ? "Copied" : "Couldn't copy" }
    func save() { endText(); said = saveOut(drawing) ? "Saved" : "Couldn't save" }
}

final class EditorWindow: NSWindow {
    private let model: EditorModel

    init(_ model: EditorModel, looks: Looks) {
        self.model = model
        super.init(contentRect: CGRect(x: 0, y: 0, width: 760, height: 460), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Cutout"
        appearance = NSAppearance(named: .darkAqua)
        contentView = NSHostingView(rootView: EditorView(model: model, looks: looks))
        contentMinSize = CGSize(width: 760, height: 360)
    }

    /// An add-on has no menu bar, so the usual shortcuts are answered here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift] else { return super.performKeyEquivalent(with: event) }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? "", typing = firstResponder is NSTextView
        switch (key, flags.contains(.shift)) {
        case ("w", false), ("\r", false): close()
        case ("s", false): model.save()
        case ("c", false) where typing: return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case ("x", false) where typing: return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
        case ("v", false) where typing: return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
        case ("a", false) where typing: return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)
        case ("z", false) where typing: firstResponder?.undoManager?.undo()
        case ("z", true) where typing: firstResponder?.undoManager?.redo()
        case ("c", false): model.copy()
        case ("z", false): model.undo()
        case ("z", true): model.redo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.isDisjoint(with: [.command, .option, .control]) {
            switch event.keyCode {
            case 51, 117: return model.remove()
            case 53: return model.selected = nil
            default: break
            }
            if event.charactersIgnoringModifiers?.uppercased() == "G" { return model.showsBackdrops.toggle() }
            if let tool = Tool.allCases.first(where: { $0.key == event.charactersIgnoringModifiers?.uppercased() }) { return model.tool = tool }
        }
        super.keyDown(with: event)
    }
}

extension Tool {
    var title: String { self == .cover ? "Cover" : self == .step ? "Numbered step" : rawValue.capitalized }

    var key: String {
        switch self {
        case .select: "V"
        case .arrow: "A"
        case .line: "L"
        case .box: "R"
        case .oval: "O"
        case .pen: "P"
        case .highlighter: "H"
        case .text: "T"
        case .step: "N"
        case .blur: "B"
        case .pixelate: "X"
        case .cover: "K"
        case .crop: "C"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .box: "rectangle"
        case .oval: "oval"
        case .pen: "scribble"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .blur: "drop.halffull"
        case .pixelate: "square.grid.3x3.fill"
        case .cover: "rectangle.fill"
        case .crop: "crop"
        }
    }

    var hint: String? {
        switch self {
        case .select: "Click a mark to move, restyle or delete it"
        case .blur, .pixelate: "For passwords use Cover: blurred text can sometimes be read"
        case .crop: "Drag over the part to keep"
        case .step: "Click to number, or drag to point at something"
        default: nil
        }
    }
}

struct EditorView: View {
    @ObservedObject var model: EditorModel
    let looks: Looks

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                icon("Undo", "arrow.uturn.backward", help: "Undo (⌘Z)", action: model.undo).disabled(!model.drawing.canUndo)
                icon("Redo", "arrow.uturn.forward", help: "Redo (⇧⌘Z)", action: model.redo).disabled(!model.drawing.canRedo)
                Text(model.said ?? model.tool.hint ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                if model.tool == .crop, model.drawing.crop != nil { Button("Show all") { model.drawing.crop(to: nil) } }
                Spacer()
                Toggle("Background", isOn: $model.showsBackdrops).toggleStyle(.button).help("Background (G)")
                Button("Copy", action: model.copy).help("Copy (⌘C)")
                Button("Save", action: model.save).help("Save (⌘S)")
                Button("Done", action: model.close).help("Done (⌘↩)").buttonStyle(.borderedProminent).tint(Color(cgColor: Ink.orange.color))
            }
            .padding(10)
            HStack(spacing: 0) {
                CanvasHost(model: model)
                if model.showsBackdrops { BackdropPanel(model: model, looks: looks) }
            }
            HStack(spacing: 2) {
                ForEach(Tool.allCases, id: \.self) { tool in
                    icon(tool.title, tool.symbol, help: "\(tool.title) (\(tool.key))", on: model.tool == tool) { model.tool = tool }
                }
                Divider().frame(height: 20).padding(.horizontal, 6)
                ForEach(Ink.allCases, id: \.self) { ink in
                    Button { model.ink = ink } label: {
                        Circle().fill(Color(cgColor: ink.color)).strokeBorder(.white.opacity(0.35)).frame(width: 16, height: 16)
                            .padding(3).overlay(Circle().strokeBorder(.white, lineWidth: model.ink == ink ? 2 : 0))
                    }
                    .help(ink.rawValue.capitalized).accessibilityLabel(ink.rawValue.capitalized).accessibilityAddTraits(model.ink == ink ? .isSelected : [])
                }
                Divider().frame(height: 20).padding(.horizontal, 6)
                ForEach(CutoutCore.Size.allCases, id: \.self) { size in
                    let name = ["Small", "Medium", "Large"][size.rawValue]
                    Button { model.size = size } label: {
                        Circle().fill(.white).frame(width: [5, 9, 14][size.rawValue]).frame(width: 26, height: 28)
                            .background(.white.opacity(model.size == size ? 0.18 : 0), in: .rect(cornerRadius: 7)).contentShape(.rect)
                    }
                    .help(name).accessibilityLabel(name).accessibilityAddTraits(model.size == size ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
            .padding(10)
        }
    }

    private func icon(_ title: String, _ symbol: String, help: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).frame(width: 30, height: 28)
                .background(.white.opacity(on ? 0.18 : 0), in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CanvasHost: NSViewRepresentable {
    let model: EditorModel

    func makeNSView(context: Context) -> CanvasScroll { CanvasScroll(model) }
    func updateNSView(_ view: CanvasScroll, context: Context) {}
}

/// Pinch zooms and two fingers move around, as in Preview.
final class CanvasScroll: NSScrollView {
    private let canvas: Canvas
    private var fitted = CGSize.zero

    init(_ model: EditorModel) {
        canvas = Canvas(model)
        super.init(frame: .zero)
        contentView = CenteredClip()
        documentView = canvas
        allowsMagnification = true
        (minMagnification, maxMagnification) = (0.05, 12)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        backgroundColor = NSColor(white: 0.09, alpha: 1)
        canvas.resized = { [weak self] in self?.fit() }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        if frame.size != fitted { fit() }
    }

    /// All of it on show, never larger than it was on screen. A tall one, from scrolling, fills the width instead.
    private func fit() {
        fitted = frame.size
        guard frame.width > 48, frame.height > 48, canvas.frame.width > 0, canvas.frame.height > 0 else { return }
        let wide = (frame.width - 48) / canvas.frame.width, high = (frame.height - 48) / canvas.frame.height
        magnification = min(wide, canvas.frame.height > canvas.frame.width * 3 ? 1 : high, 1)
    }
}

private final class CenteredClip: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposed)
        guard let picture = documentView?.frame else { return bounds }
        if bounds.width > picture.width { bounds.origin.x = picture.midX - bounds.width / 2 }
        if bounds.height > picture.height { bounds.origin.y = picture.midY - bounds.height / 2 }
        return bounds
    }
}

final class Canvas: NSView, NSTextViewDelegate {
    var resized: () -> Void = {}
    private let model: EditorModel, painter = Painter()
    private var watching: AnyCancellable?
    private var shown = CGRect.zero
    /// Where a move or a crop began.
    private var from: CGPoint?
    private var cropping: CGRect?
    private var field: NSTextView?

    init(_ model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        model.endText = { [weak self] in self?.endText() }
        // The model says it's about to change, so look once it has.
        watching = model.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.refresh() } }
        refresh()
        setAccessibilityLabel("The capture")
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: model.tool == .select ? .arrow : model.tool == .text ? .iBeam : .crosshair) }

    private var unit: CGFloat { model.drawing.unit }

    private func refresh() {
        if shown != model.area {
            shown = model.area
            setFrameSize(CGSize(width: shown.width / unit, height: shown.height / unit))
            resized()
        }
        if let field, let current = model.current { style(field, current) }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.scaleBy(x: 1 / unit, y: 1 / unit)
        context.translateBy(x: -shown.minX, y: -shown.minY)
        context.interpolationQuality = .high
        var marks = model.drawing.marks
        if let current = model.current {
            // Its place among the others matters: it's what numbers the steps.
            let i = marks.firstIndex { $0.id == current.id }
            if let i { marks.remove(at: i) }
            if field == nil { marks.insert(current, at: i ?? marks.count) }
        }
        if model.tool == .crop { painter.draw(model.drawing, marks: marks, in: context) } else { painter.show(model.drawing, marks: marks, in: context) }
        if let selected = marks.first(where: { $0.id == model.selected }) {
            outline(selected.outline(unit: unit).insetBy(dx: -5 * unit, dy: -5 * unit), dashed: true, context)
        }
        if model.tool == .crop, let keep = cropping ?? model.drawing.crop {
            context.setFillColor(CGColor(gray: 0, alpha: 0.55))
            context.addRect(shown)
            context.addRect(keep)
            context.fillPath(using: .evenOdd)
            outline(keep, dashed: false, context)
        }
    }

    private func outline(_ area: CGRect, dashed: Bool, _ context: CGContext) {
        let zoom = unit / (enclosingScrollView?.magnification ?? 1)
        context.setLineWidth(1.5 * zoom)
        context.setStrokeColor(.white)
        context.stroke(area)
        context.setStrokeColor(dashed ? .black : Ink.orange.color)
        if dashed { context.setLineDash(phase: 0, lengths: [4 * zoom, 4 * zoom]) }
        context.stroke(area)
    }

    // MARK: Pointer

    private func place(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: point.x * unit + shown.minX, y: point.y * unit + shown.minY)
    }

    override func mouseDown(with event: NSEvent) {
        // A click beside what's being typed only finishes it.
        if field != nil { return endText() }
        window?.makeFirstResponder(self)
        model.said = nil
        let point = place(event)
        switch model.tool {
        case .select:
            let mark = model.drawing.mark(at: point)
            model.selected = nil
            if let mark {
                (model.ink, model.size) = (mark.ink, mark.size)
                model.selected = mark.id
                if mark.tool == .text, event.clickCount == 2 { type(mark) } else { from = point }
            }
        case .text:
            if let mark = model.drawing.mark(at: point), mark.tool == .text { type(mark) } else {
                var mark = Mark(.text, at: point, ink: model.ink, size: model.size)
                // The middle of the first line goes where the click was.
                mark.move(by: CGSize(width: 0, height: -mark.lineHeight(unit) / 2))
                type(mark)
            }
        case .crop: from = point
        default: model.current = Mark(model.tool, at: point, ink: model.ink, size: model.size)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = place(event)
        if model.tool == .crop, let from {
            cropping = Picking.area(from: from, to: point, on: model.drawing.bounds)
            needsDisplay = true
        } else if model.tool == .select, let from {
            guard var mark = model.drawing.marks.first(where: { $0.id == model.selected }) else { return }
            mark.move(by: CGSize(width: point.x - from.x, height: point.y - from.y))
            model.current = mark
        } else if field == nil {
            model.current?.drag(to: point, straight: event.modifierFlags.contains(.shift))
        }
    }

    override func mouseUp(with event: NSEvent) {
        from = nil
        guard field == nil else { return }
        if let cropping { model.drawing.crop(to: cropping) }
        cropping = nil
        if let mark = model.current, !mark.isSlip(unit: unit) { model.drawing.put(mark) }
        model.current = nil
    }

    // MARK: Typing

    private func type(_ mark: Mark) {
        (model.ink, model.size) = (mark.ink, mark.size)
        model.selected = nil
        model.current = mark
        let field = NSTextView(frame: .zero)
        field.isRichText = false
        field.drawsBackground = false
        field.allowsUndo = true
        field.isHorizontallyResizable = true
        field.textContainer?.widthTracksTextView = false
        field.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        field.textContainer?.lineFragmentPadding = 0
        field.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        field.string = mark.text
        field.delegate = self
        field.setAccessibilityLabel("Text on the capture")
        field.setFrameOrigin(CGPoint(x: (mark.points[0].x - shown.minX) / unit, y: (mark.points[0].y - shown.minY) / unit))
        style(field, mark)
        addSubview(field)
        self.field = field
        window?.makeFirstResponder(field)
        field.selectAll(nil)
    }

    private func style(_ field: NSTextView, _ mark: Mark) {
        let line = NSMutableParagraphStyle()
        line.minimumLineHeight = mark.lineHeight(1)
        line.maximumLineHeight = mark.lineHeight(1)
        let color = NSColor(cgColor: mark.ink.color) ?? .white
        let look: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: mark.size.text), .foregroundColor: color, .paragraphStyle: line]
        field.typingAttributes = look
        field.insertionPointColor = color
        field.textStorage?.setAttributes(look, range: NSRange(location: 0, length: field.string.utf16.count))
        field.minSize = CGSize(width: 20, height: mark.lineHeight(1))
        field.sizeToFit()
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation) else { return false }
        endText()
        return true
    }

    private func endText() {
        guard let field, var mark = model.current else { return }
        self.field = nil
        mark.text = field.string
        model.current = nil
        // Text emptied on purpose goes away.
        if mark.isSlip(unit: unit) { model.drawing.remove(mark.id) } else { model.drawing.put(mark) }
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
    }
}
