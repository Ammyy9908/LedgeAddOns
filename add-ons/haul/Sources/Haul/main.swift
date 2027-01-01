import AppKit
import Foundation
import HaulCore
import LedgeKit

// Haul: a video's link in, the file out. Core runs yt-dlp and draws; this program reads the clipboard when Paste or the
// shortcut is pressed, keeps the unfinished files, and puts finished ones in the chosen folder and on the shelf.

actor HaulAddOn {
    private var model = HaulModel(tools: Tools.find())
    private var looking: Task<Void, Never>?
    private var downloading: Task<Void, Never>?
    private var kept = Saved()
    private var shownActivities: [LiveActivity] = []
    private var shownSettings: SettingsPage?
    /// Unfinished downloads, one folder each, inside the add-on's own.
    private var unfinished: URL?

    func start() async {
        var couldRead = true
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "haul") { model = HaulModel(saved: saved, tools: model.tools); kept = saved }
        } catch {
            couldRead = false
            AddOnSession.log("Couldn't read the settings: \(error)", level: .error)
        }
        do {
            let folder = try await LedgeHost.dataFolder().appendingPathComponent("Unfinished")
            unfinished = folder
            // Folders nothing in the list can carry on from. Left alone when the list couldn't be read.
            for name in couldRead ? (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] : [] where !model.unfinished.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        } catch { AddOnSession.log("Couldn't get a folder: \(error)", level: .error) }
        AddOnSession.show(shortcuts: [HaulModel.shortcut])
        await update()
    }

    func stop() async {
        looking?.cancel()
        downloading?.cancel()
        await looking?.value
        await downloading?.value
    }

    func handle(_ event: SurfaceEvent) async {
        let effect = model.handle(event)
        await run(effect)
        await update()
        // From the widget or the shortcut, what happens next is on the page.
        if effect == .paste, event.surface != Surface.notchPage {
            do { try await LedgeHost.showPage() } catch { AddOnSession.log("Couldn't open the page: \(error)", level: .error) }
        }
    }

    func dropped(_ links: SharedLinks) async {
        model.tools = Tools.find()
        model.notice = links.links.count > 1 ? "Took the first link" : nil
        await run(model.take(links.links.first?.url))
        await update()
    }

    func visibility(_ visible: SurfaceVisibility) async {
        // Someone who just installed yt-dlp sees it on opening the page.
        guard visible.isVisible(Surface.notchPage) || visible.isVisible(Surface.settingsPage), model.missing != nil else { return }
        model.tools = Tools.find()
        await update()
    }

    private func run(_ effect: Effect?) async {
        switch effect {
        case .paste:
            model.tools = Tools.find()
            await run(model.take(Link.find(in: NSPasteboard.general.string(forType: .string))))
        case .copy(let command):
            do {
                try await LedgeHost.copy(command)
                model.notice = "Copied"
            } catch { model.notice = "Ledge didn't allow copying" }
        case .chooseFolder: await chooseFolder()
        case .lookUp(let url): lookUp(url)
        case .stopLooking: looking?.cancel()
        case .cancel(let download):
            let old = downloading
            old?.cancel()
            // Only once yt-dlp has gone, or it could write the folder again.
            Task { await old?.value; discard(download) }
        case .discard(let download): discard(download)
        case .open(let file):
            if !isThere(file) { model.notice = "It isn't there any more" }
            else if await !MainActor.run(body: { NSWorkspace.shared.open(file) }) { model.notice = "Couldn't open it" }
        case .show(let file):
            if isThere(file) { await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
            else { model.notice = "It isn't there any more" }
        case nil: break
        }
    }

    private func isThere(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    private func discard(_ download: Download) {
        if let unfinished { try? FileManager.default.removeItem(at: unfinished.appendingPathComponent(download.id)) }
    }

    private func chooseFolder() async {
        let start = model.folder
        let folder = await MainActor.run { () -> URL? in
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.directoryURL = start
            panel.message = "Choose where Haul saves videos."
            panel.prompt = "Choose"
            NSApplication.shared.setActivationPolicy(.accessory)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return panel.runModal() == .OK ? panel.url : nil
        }
        if let folder { model.saved.folder = folder.path }
    }

    private func lookUp(_ url: URL) {
        looking?.cancel()
        guard case .success(let tools) = model.tools else { return }
        looking = Task {
            let result: Result<Video, Problem>
            do { result = .success(try await Downloader(tools: tools).lookUp(url)) } catch { result = .failure(error as? Problem ?? .unreadable([])) }
            guard !Task.isCancelled else { return }
            model.found(result, for: url)
            await update()
        }
    }

    private func start(_ download: Download) {
        guard case .success(let tools) = model.tools, let unfinished else {
            model.finished(download.id, .failure(.cannotSave), now: Date())
            return
        }
        let job = unfinished.appendingPathComponent(download.id)
        try? FileManager.default.createDirectory(at: unfinished, withIntermediateDirectories: true)
        if let obstacle = Files.obstacle(to: download.choice, job: job, folder: model.folder) {
            model.finished(download.id, .failure(obstacle), now: Date())
            return
        }
        downloading = Task {
            let (news, tell) = AsyncStream<Headway>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let watch = Task { for await headway in news { model.got(headway, for: download.id); await update() } }
            let result: Result<(file: URL, plays: Bool), Problem>
            do {
                let file = try await Downloader(tools: tools).download(download.video.url, download.choice, into: job) { tell.yield($0) }
                result = await keep(file)
            } catch { result = .failure(error as? Problem ?? .unreadable([])) }
            tell.finish()
            await watch.value
            guard !Task.isCancelled else { return }
            if case .success = result { discard(download) }
            model.finished(download.id, result, now: Date())
            await update()
        }
    }

    private func keep(_ file: URL) async -> Result<(file: URL, plays: Bool), Problem> {
        let plays = await Downloader.plays(file), folder = model.folder
        // Cancelled at the last moment: `start` drops this answer.
        guard !Task.isCancelled else { return .failure(.cannotSave) }
        do {
            // Off this actor: onto another disk it's a copy, and the page should still answer.
            let saved = try await Task.detached { try Files.move(file, into: folder) }.value
            // The file is saved either way, so a shelf that's off isn't a failure.
            if model.saved.usesShelf {
                do { try await LedgeHost.addToShelf([saved]) } catch { AddOnSession.log("Couldn't add to the shelf: \(error)", level: .error) }
            }
            return .success((saved, plays))
        } catch {
            AddOnSession.log("Couldn't save the file: \((error as NSError).domain) \((error as NSError).code)", level: .error)
            return .failure((error as? CocoaError)?.code == .fileWriteOutOfSpace ? .full : .cannotSave)
        }
    }

    /// Starts the next download when none is running, keeps what changed, and draws.
    private func update() async {
        while let download = model.next() { start(download) }
        show()
        guard model.toKeep != kept else { return }
        kept = model.toKeep
        do { try await LedgeHost.set(kept, forKey: "haul") } catch { AddOnSession.log("Couldn't save the settings: \(error)", level: .error) }
    }

    private func show() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(widgets: [model.widget()])
        // Progress comes twice a second, and Settings doesn't show it.
        let settings = model.settingsPage()
        if settings != shownSettings { AddOnSession.show(settings) }
        shownSettings = settings
        // Sent again, one that lasts a few seconds would start over.
        let activities = model.activities()
        if activities != shownActivities { AddOnSession.show(activities: activities) }
        shownActivities = activities
    }
}

let haul = HaulAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await haul.start() }
handlers.deactivate = { await haul.stop() }
handlers.onEvent = { await haul.handle($0) }
handlers.onLinks = { await haul.dropped($0) }
handlers.onVisibilityChange = { await haul.visibility($0) }
exit(await AddOnSession.run(id: "haul", handlers: handlers))
