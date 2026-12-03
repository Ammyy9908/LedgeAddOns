import Foundation
import LedgeKit
import WindowSnapCore

actor WindowSnapAddOn {
    private var model = WindowSnapModel()

    func start() async {
        do {
            if let saved = try await LedgeHost.value(WindowSnap.self, forKey: "preferences") { model = .init(preferences: saved) }
            model.taken = try await LedgeHost.configureWindowSnap(model.preferences).takenShortcuts
        } catch { model.problem = String(describing: error) }
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        let previous = model.preferences
        guard model.handle(event) else { return }
        do {
            // A refused change goes back, and the page says why.
            do { model.taken = try await LedgeHost.configureWindowSnap(model.preferences).takenShortcuts }
            catch { model.preferences = previous; throw error }
            do { try await LedgeHost.set(model.preferences, forKey: "preferences") }
            catch { model.problem = "These choices apply now, but couldn't be saved. Choose them again after restarting Ledge." }
        } catch {
            model.problem = String(describing: error)
        }
        send()
    }

    private func send() { AddOnSession.show(model.settingsPage()) }
}

let addOn = WindowSnapAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { event in await addOn.handle(event) }
exit(await AddOnSession.run(id: "window-snap", handlers: handlers))
