import AppKit
import LedgeKit
import CutoutCore
import UniformTypeIdentifiers

// Cutout: capture an element, an area, a window or the screen. The screen is captured first and shown paused, so
// what you pick is what was there. Ledge has no surface for the desktop, so the add-on opens its own windows
// (Overlay, Corner), which needs AppKit on the main thread; the session with Ledge runs beside it.

/// Runs work that starts in a window inside the session: LedgeKit finds its session through a task-local value, which
/// only tasks started from the session's own tasks inherit.
private let (sessionJobs, sessionQueue) = AsyncStream<@Sendable () async -> Void>.makeStream()

@MainActor
final class Cutout {
    static let shared = Cutout()

    private var model = GrabModel()
    private let overlay = Overlay(), corner = Corner(), countdown = Countdown(), scroller = Scroller(), pins = Pins()
    private var editors: [Editor] = []
    private let looks = Looks()
    private var busy = false

    func start() async {
        Task { for await job in sessionJobs { await job() } }
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "grab") { model = GrabModel(saved: saved) }
        } catch { AddOnSession.log("Couldn't read the settings: \(error)", level: .error) }
        looks.load(model.saved.looks)
        looks.changed = { all in
            self.model.saved.looks = all
            self.inSession { await self.store() }
        }
        AddOnSession.show(shortcuts: GrabModel.shortcuts)
        show()
    }

    func stop() {
        overlay.close(nil)
        countdown.cancel()
        scroller.stop(keeping: false)
        corner.close()
        pins.closeAll()
        editors.forEach { $0.close() }
        editors = []
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        let command = model.handle(event)
        switch command {
        // Not awaited: picking takes as long as the person does, and other events keep coming.
        case .capture(let mode): Task { await capture(mode, fromNotch: event.surface == Surface.widget) }
        // Each shows macOS's own question the first time, and its place in System Settings after that.
        case .allowScreen: if !CGRequestScreenCaptureAccess() { openPrivacy("ScreenCapture") }
        case .allowElements: if !askForAccessibility() { openPrivacy("Accessibility") }
        case nil: break
        }
        show()
        if model.saved != before { await store() }
    }

    private func store() async {
        do { try await LedgeHost.set(model.saved, forKey: "grab") } catch {
            AddOnSession.log("Couldn't save the settings: \(error)", level: .error)
        }
    }

    private func show() {
        model.seesScreen = CGPreflightScreenCaptureAccess()
        model.findsElements = AXIsProcessTrusted()
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(widgets: [model.widget()])
    }

    private func say(_ text: String, _ symbol: String = "camera.viewfinder", lasts: Double = 3) {
        // Through the session: said from a window's button, it would never reach Ledge.
        inSession { AddOnSession.show(activities: [LiveActivity("grab", symbol: symbol, text: text, lasts: lasts)]) }
    }

    private func askForAccessibility() -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }

    private func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
    }

    // MARK: Capturing

    private func capture(_ mode: Mode, fromNotch: Bool) async {
        // The shortcut again, while picking, puts it away.
        if overlay.isOpen { return overlay.close(nil) }
        if countdown.isRunning { return countdown.cancel() }
        if scroller.isRunning { return scroller.stop(keeping: true) }
        guard !busy else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            show()
            return say("Allow Screen Recording for Ledge", "exclamationmark.triangle.fill")
        }
        busy = true
        defer { busy = false }
        do {
            // Ledge started this add-on, so it's the parent process.
            var ledge = fromNotch ? getppid() : nil
            let pointed = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?.displayID ?? CGMainDisplayID()
            if mode == .screen {
                let screen = try await Screen.pause(pointed, without: ledge)[0]
                return show(Capture(screen.picture, on: screen))
            }
            let model = PickModel(mode)
            while true {
                let elements = Elements(without: ledge)
                let paused = try await Screen.pause(without: ledge)
                switch await overlay.pick(model, from: paused, elements: elements) {
                case .area(let area, let screen): try show(Capture(cut(area, from: screen), on: screen))
                case .window(let found, let screen):
                    // The window may have closed since; its place in the paused picture is still there.
                    if let alone = try? await Screen.window(found.window) { show(Capture(alone, on: screen)) } else {
                        try show(Capture(cut(found.frame, from: screen), on: screen))
                    }
                case .screen(let screen): show(Capture(screen.picture, on: screen))
                case .text(let area, let screen): try read(cut(area, from: screen))
                case .scroll(let area, let screen):
                    corner.close()
                    if let tall = try await scroller.run(area, on: screen) { show(Capture(tall, on: screen)) }
                case .color(let hex):
                    copy(hex)
                    say("Copied \(hex)", "eyedropper")
                case .wait(let seconds):
                    guard await countdown.run(seconds, on: pointed) else { return }
                    // The notch has closed by now, unless it's what the person wants.
                    ledge = nil
                    continue
                case nil: break
                }
                return
            }
        } catch {
            AddOnSession.log("Couldn't capture: \(error)", level: .error)
            say("Couldn't capture the screen", "exclamationmark.triangle.fill")
        }
    }

    private func cut(_ area: CGRect, from screen: Paused) throws -> CGImage {
        guard let pixels = Picking.pixels(area, on: screen.frame, picture: CGSize(width: screen.picture.width, height: screen.picture.height)),
              let cut = screen.picture.cropping(to: pixels) else { throw Screen.Failure() }
        return cut
    }

    private func read(_ picture: CGImage) {
        // The first time, macOS takes about half a minute to get ready. Nothing else waits for it.
        say("Reading text…", "text.viewfinder", lasts: 60)
        Task {
            do {
                let text = try await Reader.text(in: picture)
                guard !text.isEmpty else { return say("No text found", "text.viewfinder") }
                copy(text)
                say("Text copied", "text.viewfinder")
            } catch {
                inSession { AddOnSession.log("Couldn't read text: \(error)", level: .error) }
                say("Couldn't read the text", "exclamationmark.triangle.fill")
            }
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Puts a capture, new or just edited, in the corner.
    private func show(_ capture: Capture) {
        guard let picture = capture.picture else { return say("Couldn't make the picture", "exclamationmark.triangle.fill") }
        if model.saved.copies { copy(capture) }
        if model.saved.saves { _ = save(capture) }
        corner.show(picture, file: { capture.png.flatMap { try? Self.draggable($0, taken: capture.taken) } }, on: capture.display, actions: .init(
            copy: { self.copy(capture) },
            save: { self.save(capture) != nil },
            shelf: {
                guard let file = self.save(capture) else { return false }
                return await withCheckedContinuation { answer in
                    self.inSession {
                        do { try await LedgeHost.addToShelf([file]); answer.resume(returning: true) } catch {
                            AddOnSession.log("Not on the shelf: \(error)", level: .error)
                            await self.say("Saved, but not on the shelf", "exclamationmark.triangle.fill")
                            answer.resume(returning: false)
                        }
                    }
                }
            },
            edit: { self.edit(capture) },
            pin: { self.pin(capture) }))
    }

    private func pin(_ capture: Capture) {
        guard let picture = capture.picture else { return }
        corner.close()
        pins.add(picture, unit: capture.drawing.unit, on: capture.display, actions: .init(
            copy: { self.copy(capture) }, save: { _ = self.save(capture) }, edit: { self.edit(capture) }))
    }

    private func edit(_ capture: Capture) {
        corner.close()
        let editor = Editor(capture.drawing, on: capture.display, looks: looks, copy: { self.copy(capture.with($0)) }, save: { self.save(capture.with($0)) != nil })
        editor.done = { [weak self, weak editor] drawing in
            self?.editors.removeAll { $0 === editor }
            self?.show(drawing.isSame(as: capture.drawing) ? capture : capture.with(drawing))
        }
        editors.append(editor)
        editor.open()
    }

    /// Saves once, however many buttons ask.
    private func save(_ capture: Capture) -> URL? {
        if let saved = capture.saved, FileManager.default.fileExists(atPath: saved.path) { return saved }
        do {
            guard let png = capture.png else { throw Screen.Failure() }
            capture.saved = try write(png, taken: capture.taken)
        } catch {
            inSession { AddOnSession.log("Couldn't save: \(error)", level: .error) }
            say("Couldn't save the picture", "exclamationmark.triangle.fill")
            return nil
        }
        return capture.saved
    }

    private nonisolated func inSession(_ work: @escaping @Sendable () async -> Void) { sessionQueue.yield(work) }

    @discardableResult
    private func copy(_ capture: Capture) -> Bool {
        guard let png = capture.png else { return false }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setData(png, forType: .png)
    }

    private func write(_ png: Data, taken: Date) throws -> URL {
        let place: FileManager.SearchPathDirectory = switch model.saved.folder {
        case .desktop: .desktopDirectory
        case .downloads: .downloadsDirectory
        case .pictures: .picturesDirectory
        }
        return try Self.write(png, taken: taken, to: FileManager.default.url(for: place, in: .userDomainMask, appropriateFor: nil, create: false))
    }

    private static func write(_ png: Data, taken: Date, to folder: URL) throws -> URL {
        let name = FileName.make(taken) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        let file = folder.appendingPathComponent(name)
        try png.write(to: file, options: .withoutOverwriting)
        return file
    }

    /// A copy for the app it's dropped on. macOS clears the temporary folder.
    private static func draggable(_ png: Data, taken: Date) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cutout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try write(png, taken: taken, to: folder)
    }
}

/// A capture as it now is. An edit makes another, so what was saved before stays as it was.
@MainActor
final class Capture {
    let drawing: Drawing, display: CGDirectDisplayID, taken: Date
    var saved: URL?
    private(set) lazy var picture = Painter().finish(drawing)
    private(set) lazy var png = picture.flatMap(Self.png)

    private init(_ drawing: Drawing, display: CGDirectDisplayID, taken: Date) { (self.drawing, self.display, self.taken) = (drawing, display, taken) }

    convenience init(_ picture: CGImage, on screen: Paused) {
        let unit = CGFloat(screen.picture.width) / max(screen.frame.width, 1)
        self.init(Drawing(picture, unit: unit), display: screen.id, taken: Date())
    }

    func with(_ drawing: Drawing) -> Capture { Capture(drawing, display: display, taken: taken) }

    private static func png(_ picture: CGImage) -> Data? {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, picture, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}

var handlers = AddOnHandlers()
handlers.activate = { await Cutout.shared.start() }
handlers.deactivate = { await Cutout.shared.stop() }
handlers.onEvent = { await Cutout.shared.handle($0) }
Task.detached { [handlers] in exit(await AddOnSession.run(id: "cutout", handlers: handlers)) }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
