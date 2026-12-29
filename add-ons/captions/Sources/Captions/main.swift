import Foundation
import LedgeKit
import CaptionsCore

// Captions: what the Mac plays, as text under the notch. Core holds the choices and draws them; this program keeps them
// and asks Ledge to start and stop. Ledge does the listening and never sends the sound or the words here.

actor CaptionsAddOn {
    private var model = CaptionsModel()
    /// False when the saved choices couldn't be read, so they aren't written over.
    private var canSave = true

    func start() async {
        do {
            if let saved = try await LedgeHost.value(Choices.self, forKey: "choices") { model.choices = saved }
        } catch {
            canSave = false
            AddOnSession.log("Couldn't read the choices", level: .error)
        }
        AddOnSession.show(shortcuts: model.shortcuts())
        await refresh()
    }

    /// A language can arrive, or go, while Ledge runs.
    func visibility(_ visibility: SurfaceVisibility) async {
        guard visibility.isVisible(Surface.settingsPage) || visibility.isVisible(Surface.notchPage) else { return }
        await refresh()
    }

    private func refresh() async {
        if let status = try? await LedgeHost.captionsStatus() { model.status = status }
        model.settle()
        show()
    }

    func heard(_ status: Captions.Status) async {
        model.status.state = status.state
        model.status.problem = status.problem
        show()
        // Starting may have brought a language with it.
        if status.state == .on { await refresh() }
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model.choices
        let effects = model.handle(event)
        show()
        for effect in effects { await perform(effect) }
        guard model.choices != before, canSave else { return }
        do { try await LedgeHost.set(model.choices, forKey: "choices") } catch { AddOnSession.log("Couldn't save the choices", level: .error) }
    }

    private func perform(_ effect: Effect) async {
        do {
            switch effect {
            case .start(let options): try await LedgeHost.startCaptions(options)
            case .stop: try await LedgeHost.stopCaptions()
            case .openSettings: try await LedgeHost.openSettings()
            }
        } catch {
            AddOnSession.log("Ledge refused: \(error)", level: .info)
            guard case .start = effect else { return }
            model.status.problem = "Ledge couldn't start captions"
            show()
        }
    }

    private func show() {
        AddOnSession.show(notchPage: model.page())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(model.settingsPage())
    }
}

let addOn = CaptionsAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { await addOn.handle($0) }
handlers.onVisibilityChange = { await addOn.visibility($0) }
handlers.onCaptions = { await addOn.heard($0) }
exit(await AddOnSession.run(id: "captions", handlers: handlers))
