import Foundation
import LedgeKit

public struct CameraPreferences: Codable, Sendable, Equatable {
    /// A camera's id from Ledge, or nil for the one macOS prefers.
    public var cameraID: String?
    public var mirrored: Bool
    public init(cameraID: String? = nil, mirrored: Bool = true) {
        self.cameraID = cameraID; self.mirrored = mirrored
    }
}

public struct CameraModel: Sendable {
    public var preferences: CameraPreferences
    /// The Mac's cameras, as Ledge last listed them.
    public var cameras: [CameraDevice] = []
    public var problem: String?

    public init(preferences: CameraPreferences = .init()) { self.preferences = preferences }

    static let automatic = "automatic"

    /// Applies a change from the page or settings. Returns true when the preferences changed and need saving.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        switch (event.surface, event.control, event.action) {
        case (Surface.notchPage, "mirror", .pressed): preferences.mirrored.toggle()
        case (Surface.settingsPage, "mirrored", .toggled(let on)): preferences.mirrored = on
        case (Surface.settingsPage, "camera", .picked(let id)):
            guard id == Self.automatic || cameras.contains(where: { $0.id == id }) else { return false }
            preferences.cameraID = id == Self.automatic ? nil : id
        default: return false
        }
        return true
    }

    public func page() -> NotchPage {
        let mirror = PageAction("mirror", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "Mirror",
                                selected: preferences.mirrored)
        return NotchPage(title: "Camera", symbol: "camera.fill", size: .large, preferredWidth: 480,
                         screen: PageScreen("camera", title: "Camera", actions: [mirror],
                                            content: .camera(PageCamera(cameraID: preferences.cameraID, mirrored: preferences.mirrored))))
    }

    public func settingsPage() -> SettingsPage {
        // A chosen camera that's unplugged stays listed, so the choice isn't lost; Ledge shows the preferred one meanwhile.
        var options = [SettingsRow.Option(Self.automatic, "Automatic")] + cameras.map { SettingsRow.Option($0.id, $0.name) }
        if let id = preferences.cameraID, !cameras.contains(where: { $0.id == id }) { options.append(.init(id, "Not connected")) }
        var sections = [
            SettingsSection("camera", title: "Camera", footer: "Ledge runs the camera and shows it only on this add-on's page in the notch. The add-on never sees the picture, nothing is recorded, and the camera turns on only when you press Start Camera, and off when the page closes or your Mac locks.", rows: [
                .picker("camera", "Camera", detail: "Automatic follows the camera macOS prefers, including your iPhone with Continuity Camera",
                        options: options, selected: preferences.cameraID ?? Self.automatic),
                .toggle("mirrored", "Mirror", detail: "See yourself as in a mirror. Off shows you as others on a call see you", isOn: preferences.mirrored),
            ]),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Couldn't list cameras", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["camera", "mirror", "webcam", "preview", "continuity"])
    }
}
