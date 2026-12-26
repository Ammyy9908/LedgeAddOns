import AppKit
import BookmarksCore
import Foundation
import LedgeKit
import UniformTypeIdentifiers

// Bookmarks: links kept in the notch. Core holds the library and draws the pages; this program has what only a program
// can do: the file, the clipboard when Paste is pressed, the file panels, and asking each saved site for its own name and icon.

actor BookmarksAddOn {
    private var model = BookmarksModel()
    private var store: Store?
    private var fetching: Task<Void, Never>?
    /// Sites asked in this run, whatever they said, so a slow or missing one isn't asked again and again.
    private var asked: Set<String> = []
    private let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 10
        settings.timeoutIntervalForResource = 20
        settings.httpCookieStorage = nil
        settings.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", "Accept-Language": "en"]
        return URLSession(configuration: settings)
    }()

    func start() async {
        if let choices = try? await LedgeHost.value(Choices.self, forKey: "choices") { model.choices = choices }
        do {
            let store = Store(folder: try await LedgeHost.dataFolder())
            model.library = try store.load()
            self.store = store
            for host in model.hostsWithoutIcons { if let icon = store.readIcon(host) { model.icons[host] = icon } }
        } catch {
            model.isLocked = true
            AddOnSession.log("Couldn't read the bookmarks", level: .error)
        }
        show()
        fetch(unnamed: [])
    }

    func stop() { fetching?.cancel() }

    func handle(_ event: SurfaceEvent) async {
        let library = model.library, choices = model.choices
        var (effect, unnamed) = model.handle(event)
        switch effect {
        case .open(let url): do { try await LedgeHost.open(url) } catch { model.say("Couldn't open it") }
        case .copy(let text): do { try await LedgeHost.copy(text) } catch { model.say("Couldn't copy it") }
        case .paste: unnamed = model.paste(NSPasteboard.general.string(forType: .string))
        case .importFile: await importFile()
        case .exportFile: await exportFile()
        case nil: break
        }
        if model.choices != choices {
            do { try await LedgeHost.set(model.choices, forKey: "choices") } catch { AddOnSession.log("Couldn't save the settings", level: .error) }
        }
        save(since: library)
        show()
        fetch(unnamed: unnamed)
    }

    func dropped(_ links: SharedLinks) {
        let library = model.library
        let unnamed = model.save(links.links.map { ($0.url, $0.title) })
        save(since: library)
        show()
        fetch(unnamed: unnamed)
    }

    private func save(since before: Library) {
        guard model.library != before, !model.isLocked, let store else { return }
        do { try store.save(model.library) } catch {
            model.say("Couldn't save")
            AddOnSession.log("Couldn't save the bookmarks", level: .error)
        }
    }

    private func show() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(model.settingsPage())
    }

    // MARK: Files

    private func importFile() async {
        let file = await MainActor.run { () -> URL? in
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.html]
            panel.message = "Choose the bookmarks file your browser exported."
            panel.prompt = "Import"
            return Self.run(panel) ? panel.url : nil
        }
        guard let file else { return }
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 50_000_000, let data = try? Data(contentsOf: file) else {
            model.say("Couldn't read that file")
            return
        }
        model.add(BrowserFile.read(String(decoding: data, as: UTF8.self)))
        // Refused while the notch is hidden, as over a full-screen app. The bookmarks are in either way.
        do { try await LedgeHost.showPage() } catch { AddOnSession.log("Couldn't open the page", level: .info) }
    }

    private func exportFile() async {
        let html = BrowserFile.write(model.library)
        let saved = await MainActor.run { () -> Bool in
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.html]
            panel.nameFieldStringValue = "Bookmarks.html"
            guard Self.run(panel), let file = panel.url else { return true }
            return (try? Data(html.utf8).write(to: file, options: .atomic)) != nil
        }
        guard !saved else { return }
        model.say("Couldn't export")
        do { try await LedgeHost.notify(title: "Couldn't export", message: "Try another folder", symbol: "exclamationmark.triangle") } catch {
            AddOnSession.log("Couldn't say the export failed", level: .info)
        }
    }

    @MainActor private static func run(_ panel: NSSavePanel) -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK
    }

    // MARK: Names and icons

    /// Asks the sites, a few at a time, after whatever is being asked now.
    private func fetch(unnamed: [String]) {
        guard model.choices.fetchesIcons else { return }
        let before = fetching
        fetching = Task {
            await before?.value
            for id in unnamed { await self.name(id) }
            await withTaskGroup(of: Void.self) { group in
                for (index, host) in self.unasked().enumerated() {
                    if index >= 4 { await group.next() }
                    if Task.isCancelled { break }
                    group.addTask { await self.icon(for: host) }
                }
            }
            if self.isStale { self.isStale = false; self.show() }
        }
    }

    private var isStale = false

    private func unasked() -> [String] { model.hostsWithoutIcons.filter { !asked.contains($0) } }

    /// The page itself, for its name, and for its site's icon while it's here.
    private func name(_ id: String) async {
        guard model.choices.fetchesIcons, let url = model.library.bookmarks.first(where: { $0.id == id })?.url,
              let (data, response) = await get(url, limit: 1_000_000), response.mimeType?.contains("html") == true else { return }
        let page = SitePage(html: String(decoding: data, as: UTF8.self), at: response.url ?? url)
        if let name = page.name {
            let library = model.library
            model.name(id, name)
            save(since: library)
            show()
        }
        let host = Links.host(url)
        if model.icons[host] == nil, asked.insert(host).inserted { await icon(for: host, from: page.icons) }
    }

    /// The site's front page says where its icon is. The bookmark's own address isn't opened for this.
    private func icon(for host: String) async {
        guard asked.insert(host).inserted, let link = model.link(on: host), let front = URL(string: "/", relativeTo: link)?.absoluteURL else { return }
        let page = await get(front, limit: 1_000_000)
        await icon(for: host, from: SitePage(html: page.map { String(decoding: $0.data, as: UTF8.self) } ?? "", at: page?.response.url ?? front).icons)
    }

    private func icon(for host: String, from places: [URL]) async {
        var icon = Data()
        for place in places {
            guard model.choices.fetchesIcons, !Task.isCancelled else { return }
            if let data = await get(place, limit: 1_000_000)?.data, let picture = SitePage.tileIcon(data, limit: Surface.maximumTileImageBytes) {
                icon = picture
                break
            }
        }
        model.icons[host] = icon
        try? store?.saveIcon(icon, for: host)
        guard !icon.isEmpty else { return }
        // Many arrive together after an import, so they're drawn together.
        guard !isStale else { return }
        isStale = true
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if self.isStale { self.isStale = false; self.show() }
        }
    }

    /// At most `limit` bytes, or nil. A page is cut there, which is fine: its head comes first.
    private func get(_ url: URL, limit: Int) async -> (data: Data, response: URLResponse)? {
        guard Links.isWeb(url), let (bytes, response) = try? await session.bytes(from: url),
              (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= limit { break }
            }
        } catch { return nil }
        bytes.task.cancel()
        return (data, response)
    }
}

let bookmarks = BookmarksAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await bookmarks.start() }
handlers.deactivate = { await bookmarks.stop() }
handlers.onEvent = { await bookmarks.handle($0) }
handlers.onLinks = { await bookmarks.dropped($0) }
exit(await AddOnSession.run(id: "bookmarks", handlers: handlers))
