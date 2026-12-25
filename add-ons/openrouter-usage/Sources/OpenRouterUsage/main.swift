import Foundation
import LedgeKit
import OpenRouterUsageCore

// OpenRouter Usage: credits left and spend by day, week, month and API key. Core reads and draws; this program holds
// the Keychain, the connection and the clock. The key goes to openrouter.ai and nowhere else, and is never logged.

/// Refuses redirects, so the key can't follow one to another server.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

actor UsageAddOn {
    private var model = UsageModel()
    private var isSeen = false
    private var clock: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private let openRouter: OpenRouter

    init() {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        openRouter = OpenRouter { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }

    func start() async {
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "usage") { model = UsageModel(saved: saved) }
        } catch { model.problem = "Settings unavailable" }
        model.hasKey = Keychain.hasKey()
        // Once at the start, so the widget and the iPhone tile have something to show before anyone opens them.
        refresh()
        show()
    }

    func stop() {
        clock?.cancel()
        reading?.cancel()
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        model.problem = nil
        switch model.handle(event) {
        case .refresh: refresh()
        case .saveKey(let key):
            if Keychain.save(key) { changeKey(hasKey: true) } else { model.problem = "Couldn't save the key in the Keychain." }
        case .removeKey:
            if Keychain.remove() { changeKey(hasKey: false) } else { model.problem = "Couldn't remove the key from the Keychain." }
        case .open(let url):
            do { try await LedgeHost.open(url) } catch { AddOnSession.log("Couldn't open OpenRouter", level: .error) }
        case .openSettings:
            do { try await LedgeHost.openSettings() } catch { AddOnSession.log("Couldn't open Settings", level: .error) }
        case nil: break
        }
        await save(since: before)
        show()
    }

    func visibility(_ visible: SurfaceVisibility) {
        isSeen = visible.isVisible(Surface.widget) || visible.isVisible(Surface.notchPage)
        schedule()
    }

    private func changeKey(hasKey: Bool) {
        reading?.cancel()
        model.keyChanged(hasKey: hasKey)
        refresh()
    }

    private func refresh() {
        let now = Date()
        guard model.mayRead(now: now) else { return }
        model.startedReading(now: now)
        reading = Task {
            let result: Result<Account, Failure>
            if let key = Keychain.key() {
                do { result = .success(try await openRouter.account(key: key)) }
                catch { result = .failure(error as? Failure ?? .unavailable) }
            } else { result = .failure(.keychain) }
            // Cancelled when the key changed meanwhile: this answer is about the old one.
            guard !Task.isCancelled else { return }
            let before = model.saved
            model.finishedReading(result)
            await save(since: before)
            show()
        }
    }

    private func save(since before: Saved) async {
        guard model.saved != before else { return }
        do { try await LedgeHost.set(model.saved, forKey: "usage") } catch { model.problem = "Couldn't save your settings." }
    }

    private func show() {
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(notchPage: model.page())
        schedule()
    }

    /// One wake-up at the next read, only while the widget or page is on screen.
    private func schedule() {
        clock?.cancel()
        clock = nil
        guard isSeen, let next = model.nextRead(now: Date()) else { return }
        clock = Task {
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            refresh()
            show()
        }
    }
}

let usage = UsageAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await usage.start() }
handlers.deactivate = { await usage.stop() }
handlers.onEvent = { await usage.handle($0) }
handlers.onVisibilityChange = { await usage.visibility($0) }
exit(await AddOnSession.run(id: "openrouter-usage", handlers: handlers))
