import AppKit
import LedgeKit
import TrackpadEdgesCore

// Trackpad Edges: slide a finger along an edge of the trackpad to change a level. Core decides what is a slide; this
// program listens to the trackpad, changes the level and clicks. Ledge shows the level as it does for the keys.

@MainActor
final class EdgesAddOn {
    private var model = EdgesModel()
    private lazy var trackpad = Trackpad(onSteps: { [weak self] edge, steps in
        guard let self, Levels.change(model.saved[edge], by: steps) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }, onDevices: { [weak self] found in
        guard let self, model.hasTrackpad != found else { return }
        model.hasTrackpad = found
        show()
    })

    func start() async {
        // Haptics come from AppKit. No Dock icon.
        NSApplication.shared.setActivationPolicy(.accessory)
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "edges") { model = EdgesModel(saved: saved) }
        } catch { AddOnSession.log("Couldn't read the settings: \(error)", level: .error) }
        AddOnSession.show(shortcuts: [EdgesModel.shortcut])
        apply()
    }

    func stop() { trackpad.set(on: false) }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        let row = model.handle(event)
        guard model.saved != before else { return }
        apply()
        if let row { AddOnSession.show(activities: [row]) }
        do { try await LedgeHost.set(model.saved, forKey: "edges") } catch {
            AddOnSession.log("Couldn't save the settings: \(error)", level: .error)
        }
    }

    private func apply() {
        trackpad.held = switch model.saved.heldKey {
        case .none: []
        case .function: .maskSecondaryFn
        case .control: .maskControl
        case .option: .maskAlternate
        case .command: .maskCommand
        }
        trackpad.set(on: model.saved.isOn)
        show()
    }

    private func show() {
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(widgets: [model.widget()])
    }
}

let edges = EdgesAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await edges.start() }
handlers.deactivate = { await edges.stop() }
handlers.onEvent = { await edges.handle($0) }
exit(await AddOnSession.run(id: "trackpad-edges", handlers: handlers))
