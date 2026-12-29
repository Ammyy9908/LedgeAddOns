import Foundation
import LedgeKit
import ReadAloudCore

// Read Aloud: files, articles and text read to you from the notch. Core holds the queue and draws it; this program keeps
// the texts, fetches the links the person pastes, and asks Ledge to do the talking. Ledge makes the voice on this Mac.

actor ReadAloudAddOn {
    private var model = ReaderModel()
    private var folder: URL?
    private var poll: Task<Void, Never>?

    func start() async {
        do {
            let folder = try await LedgeHost.dataFolder().appendingPathComponent("Texts", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let saved = try await LedgeHost.value(Saved.self, forKey: "queue") { model.saved = saved }
            self.folder = folder
        } catch {
            model.isLocked = true
            AddOnSession.log("Couldn't read the queue", level: .error)
        }
        if let id = model.saved.current, let text = text(id) { model.load(id, text) }
        AddOnSession.show(shareTarget: model.shareTarget())
        await updateVoices()
        show()
    }

    func stop() { poll?.cancel() }

    func handle(_ event: SurfaceEvent) async { await change { $0.handle(event) } }
    func heard(_ event: Speech.Event) async { await change { $0.heard(event) } }

    /// The voices can be deleted or added in System Settings while Ledge runs.
    func visibility(_ visibility: SurfaceVisibility) async {
        guard visibility.isVisible(Surface.settingsPage) || visibility.isVisible(Surface.notchPage) else { return }
        await updateVoices()
        show()
    }

    // MARK: Adding

    func add(_ files: [URL]) async {
        for file in files { await add(file.lastPathComponent) { try Extract.file(file) } }
    }

    private func add(_ text: String) async {
        guard let link = Self.link(text) else { return await add("the text") { try Extract.pasted(text) } }
        await add(link.host() ?? "the page") { try await Self.fetch(link) }
    }

    private func add(_ name: String, _ read: @escaping @Sendable () async throws -> Reading) async {
        guard let folder, !model.isLocked else { return }
        guard !model.isFull else { model.say("The queue is full"); return show() }
        model.say("Opening \(name.count > 30 ? name.prefix(29) + "…" : name)")
        show()
        do {
            // Off this actor, so a long PDF doesn't hold up Pause.
            let reading = try await Task.detached { try await read() }.value
            let id = UUID().uuidString
            try JSONEncoder().encode(reading.sentences).write(to: folder.appendingPathComponent(id), options: .atomic)
            await change { $0.add(id, reading) }
        } catch {
            model.say(String((error is ReadingProblem ? error.localizedDescription : "Couldn't open \(name)").prefix(80)))
            show()
        }
    }

    /// The whole text as one web address, or nil when it's something to read.
    static func link(_ text: String) -> URL? {
        let all = NSRange(text.startIndex..., in: text)
        guard let match = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue).firstMatch(in: text, range: all),
              match.range == all, let url = match.url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return text.lowercased().hasPrefix("http") ? url : URL(string: "https://" + text)
    }

    private static func fetch(_ url: URL) async throws -> Reading {
        // Nothing kept: no cookies, no cache.
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 40
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Extract.page(data, type: http.mimeType, encoding: http.textEncodingName, url: http.url ?? url)
    }

    // MARK: Changes

    /// Applies a change, saves and shows it, then does what it asks.
    private func change(_ body: (inout ReaderModel) -> [Effect]) async {
        guard !model.isLocked else { return }
        let before = model.saved
        let effects = body(&model)
        show()
        if model.saved != before {
            do { try await LedgeHost.set(model.saved, forKey: "queue") } catch {
                AddOnSession.log("Couldn't save the queue", level: .error)
                model.say("Couldn't save")
                show()
            }
        }
        for effect in effects { await perform(effect) }
    }

    private func perform(_ effect: Effect) async {
        switch effect {
        case .read(let id):
            guard let text = text(id) else {
                model.couldntRead("That text is gone")
                return show()
            }
            guard let speech = model.speech(for: id, text) else { return }
            show()
            do { try await LedgeHost.speak(speech) } catch {
                model.couldntRead("Ledge couldn't start reading")
                AddOnSession.log("Speech refused: \(error)", level: .info)
                show()
            }
        case .command(let command):
            do { try await LedgeHost.speech(command) } catch { AddOnSession.log("Speech command refused", level: .info) }
        case .forget(let ids):
            for id in ids { if let folder { try? FileManager.default.removeItem(at: folder.appendingPathComponent(id)) } }
        case .add(let text): await add(text)
        case .voices(let action):
            do { model.status = try await LedgeHost.speechModel(action) } catch { model.say("Ledge couldn't do that. Try again.") }
            show()
            if action == .download { watchDownload() }
        }
    }

    private func text(_ id: String) -> [String]? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(id)) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    // MARK: Voices

    private func updateVoices() async {
        if let status = try? await LedgeHost.speechStatus() { model.status = status }
        if model.status.model?.state == .downloading { watchDownload() }
    }

    /// Asks each second until the voices are here, or five minutes after Ledge's question was left or turned down.
    private func watchDownload() {
        poll?.cancel()
        poll = Task {
            var waited = 0
            while !Task.isCancelled, waited < 300 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let status = try? await LedgeHost.speechStatus() else { return }
                if status != model.status { model.status = status; show() }
                switch status.model?.state {
                case .downloading: waited = 0
                case .notInstalled: waited += 1
                default: return
                }
            }
        }
    }

    private func show() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(activities: model.activities())
        AddOnSession.show(model.settingsPage())
    }
}

let addOn = ReadAloudAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.deactivate = { await addOn.stop() }
handlers.onEvent = { await addOn.handle($0) }
handlers.onVisibilityChange = { await addOn.visibility($0) }
handlers.onShare = { await addOn.add($0.urls) }
handlers.onSpeech = { await addOn.heard($0) }
exit(await AddOnSession.run(id: "read-aloud", handlers: handlers))
