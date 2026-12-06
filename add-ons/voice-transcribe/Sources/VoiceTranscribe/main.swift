import Foundation
import LedgeKit
import VoiceTranscribeCore

actor VoiceTranscribeAddOn {
    private var model = VoiceTranscribeModel()
    private var pageShows = false
    private var polling: Task<Void, Never>?

    func start() async {
        do {
            if let saved = try await LedgeHost.value(VoiceTranscribe.self, forKey: "preferences") { model = .init(preferences: saved) }
            model.status = try await LedgeHost.configureVoiceTranscribe(model.preferences)
        } catch { model.problem = String(describing: error) }
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        if model.show(event) { return send() }
        if let action = model.modelAction(event) {
            do { model.status = try await LedgeHost.voiceTranscribeModel(action) } catch { model.problem = String(describing: error) }
            return send()
        }
        let previous = model.preferences
        guard model.handle(event) else { return }
        do {
            // A refused change goes back, and the page says why.
            do { model.status = try await LedgeHost.configureVoiceTranscribe(model.preferences) }
            catch { model.preferences = previous; throw error }
            do { try await LedgeHost.set(model.preferences, forKey: "preferences") }
            catch { model.problem = "These choices apply now, but couldn't be saved. Choose them again after restarting Ledge." }
        } catch {
            model.problem = String(describing: error)
        }
        send()
    }

    func visibility(_ change: SurfaceVisibility) {
        pageShows = change.visible.contains(Surface.settingsPage)
        poll()
    }

    /// Asks Ledge every second, while the page shows, how the model download is going and what the statistics are.
    private func poll() {
        guard pageShows, polling == nil else { return }
        polling = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let status = try? await LedgeHost.voiceTranscribeStatus() else { break }
                if refresh(status) { break }
            }
        }
    }

    /// Shows the new status; true when there's nothing more to poll for.
    private func refresh(_ status: VoiceTranscribe.Status) -> Bool {
        if status != model.status { model.status = status; send() }
        guard pageShows else { polling = nil; return true }
        return false
    }

    private func send() {
        AddOnSession.show(model.settingsPage())
        poll()
    }
}

let addOn = VoiceTranscribeAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { event in await addOn.handle(event) }
handlers.onVisibilityChange = { change in await addOn.visibility(change) }
exit(await AddOnSession.run(id: "voice-transcribe", handlers: handlers))
