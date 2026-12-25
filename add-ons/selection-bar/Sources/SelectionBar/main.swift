import Foundation
import LedgeKit
import SelectionBarCore

actor SelectionBarAddOn {
    private var model = SelectionBarModel()

    func start() async {
        do {
            if let saved = try await LedgeHost.value(SelectionActions.self, forKey: "preferences") { model = .init(preferences: saved) }
            try await LedgeHost.configureSelectionActions(model.options)
        } catch { model.problem = String(describing: error) }
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        let previous = model.preferences
        guard model.handle(event) else { return }
        do {
            // A refused change goes back, and the page says why.
            do { try await LedgeHost.configureSelectionActions(model.options) }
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

let addOn = SelectionBarAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { event in await addOn.handle(event) }
exit(await AddOnSession.run(id: "selection-bar", handlers: handlers))
