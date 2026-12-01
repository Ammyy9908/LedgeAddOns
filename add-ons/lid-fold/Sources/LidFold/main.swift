import Foundation
import LedgeKit
import LidFoldCore

actor LidFoldAddOn {
    private var model = LidFoldModel()

    func start() async {
        do {
            if let saved = try await LedgeHost.value(LidFoldPreferences.self, forKey: "preferences") { model = .init(preferences: saved) }
            try await LedgeHost.configureLidFold(model.options)
        } catch { model.problem = String(describing: error) }
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        let previous = model.preferences
        guard let effect = model.handle(event) else { return }
        do {
            switch effect {
            case .configure:
                do { try await LedgeHost.configureLidFold(model.options) }
                catch { model.preferences = previous; throw error }
                do { try await LedgeHost.set(model.preferences, forKey: "preferences") }
                catch {
                    model.problem = "These choices apply now, but couldn't be saved. Choose them again after restarting Ledge."
                    send()
                    return
                }
            case .play:
                try await LedgeHost.playLidFold(model.preferences.tempo)
            }
            model.problem = nil
        } catch {
            model.problem = String(describing: error)
        }
        send()
    }

    private func send() { AddOnSession.show(model.settingsPage()) }
}

let addOn = LidFoldAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { event in await addOn.handle(event) }
exit(await AddOnSession.run(id: "lid-fold", handlers: handlers))
