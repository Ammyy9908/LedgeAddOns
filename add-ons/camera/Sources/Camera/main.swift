import Foundation
import LedgeKit
import CameraCore

actor CameraAddOn {
    private var model = CameraModel()

    func start() async {
        if let saved = try? await LedgeHost.value(CameraPreferences.self, forKey: "preferences") { model = .init(preferences: saved) }
        await listCameras()
        send()
    }

    func handle(_ event: SurfaceEvent) async {
        guard model.handle(event) else { return }
        send()
        try? await LedgeHost.set(model.preferences, forKey: "preferences")
    }

    /// Cameras come and go, so the list is fresh each time settings opens.
    func visibilityChanged(_ visibility: SurfaceVisibility) async {
        guard visibility.isVisible(Surface.settingsPage) else { return }
        await listCameras()
        send()
    }

    private func listCameras() async {
        do {
            model.cameras = try await LedgeHost.cameras()
            model.problem = nil
        } catch { model.problem = String(describing: error) }
    }

    private func send() {
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(notchPage: model.page())
    }
}

let addOn = CameraAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await addOn.start() }
handlers.onEvent = { event in await addOn.handle(event) }
handlers.onVisibilityChange = { visibility in await addOn.visibilityChanged(visibility) }
exit(await AddOnSession.run(id: "camera", handlers: handlers))
