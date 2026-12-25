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
    }

    func stop() { clock?.cancel() }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        switch model.handle(event) {
        case .open(let link): if !open(link) { model.couldNotOpen() }
        case .openSettings: try? await LedgeHost.openSettings()
        case nil: break
        }
        await save(since: before)
        show()
    }

    func tool(_ call: ToolCall) async throws -> ToolResult {
        defer { show() }
        return try model.run(call)
    }

    /// While someone looks, the page follows the vault.
    func visibility(_ visible: SurfaceVisibility) {
        clock?.cancel()
        clock = nil
        guard visible.isVisible(Surface.notchPage) else { return }
        clock = Task {
            while !Task.isCancelled {
                let before = model.saved
                model.refresh()
                await save(since: before)
                show()
                try? await Task.sleep(for: .seconds(3))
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
