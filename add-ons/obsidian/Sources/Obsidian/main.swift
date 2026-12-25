import Foundation
import LedgeKit
import ObsidianCore

// Obsidian: the notes of an Obsidian vault in the notch. They're the vault's own Markdown files, read and written in place,
// so there's nothing to sync. Core does the work; this program holds the choices, the clock and what only a program can do.

actor ObsidianAddOn {
    private var model = ObsidianModel()
    private var clock: Task<Void, Never>?

    func start() async {
        do { if let saved = try await LedgeHost.value(Saved.self, forKey: "saved") { model.saved = saved } } catch {
            AddOnSession.log("Couldn't read the settings", level: .error)
        }
        // Only the list of vaults: macOS may ask before the vault itself is read, which should wait for the page.
        model.findVaults()
        show()
        AddOnSession.show(tools: ObsidianModel.tools)
        AddOnSession.show(shortcuts: ObsidianModel.shortcuts)
        follow(isSeen: false)
    }

    func stop() { clock?.cancel() }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        var showsPage = false
        switch model.handle(event) {
        case .open(let link): if !open(link) { model.couldNotOpen() }
        case .openSettings: try? await LedgeHost.openSettings()
        case .showPage: showsPage = true
        case .copy(let text):
            do { try await LedgeHost.copy(text) } catch { model.couldNotCopy() }
        case nil: break
        }
        await save(since: before)
        show()
        if showsPage {
            // Refused while the notch is hidden, as over a full-screen app.
            do { try await LedgeHost.showPage() } catch { AddOnSession.log("Couldn't open the page", level: .info) }
        }
    }

    func tool(_ call: ToolCall) async throws -> ToolResult {
        defer { show() }
        return try model.run(call)
    }

    func visibility(_ visible: SurfaceVisibility) {
        follow(isSeen: visible.isVisible(Surface.notchPage) || visible.isVisible(Surface.widget))
    }

    /// Reads the vault every 3 seconds while someone looks, else every 5 minutes, for the lock screen and the iPhone.
    private func follow(isSeen: Bool) {
        clock?.cancel()
        clock = nil
        guard isSeen || model.saved.hasRead else { return }
        clock = Task {
            while !Task.isCancelled {
                let before = model.saved
                model.refresh()
                await save(since: before)
                show()
                try? await Task.sleep(for: .seconds(isSeen ? 3 : 300))
            }
        }
    }

    private func save(since before: Saved) async {
        guard model.saved != before else { return }
        do { try await LedgeHost.set(model.saved, forKey: "saved") } catch { AddOnSession.log("Couldn't save the settings", level: .error) }
    }

    /// Ledge opens only web and mail links for an add-on, so Obsidian's own go through macOS.
    private func open(_ link: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [link.absoluteString]
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private func show() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(lockScreenRow: model.lockScreenRow())
        AddOnSession.show(model.settingsPage())
    }
}

let obsidian = ObsidianAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await obsidian.start() }
handlers.deactivate = { await obsidian.stop() }
handlers.onEvent = { await obsidian.handle($0) }
handlers.onVisibilityChange = { await obsidian.visibility($0) }
handlers.onTool = { try await obsidian.tool($0) }
exit(await AddOnSession.run(id: "obsidian", handlers: handlers))
