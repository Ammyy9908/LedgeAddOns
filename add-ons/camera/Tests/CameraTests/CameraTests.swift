import LedgeKit
import Testing
@testable import CameraCore

/// Applies an event, returning whether it changed the preferences. (`#expect` can't wrap a mutating call.)
private func apply(_ model: inout CameraModel, _ surface: String, _ control: String, _ action: SurfaceEvent.Action) -> Bool {
    model.handle(.init(surface: surface, control: control, action: action))
}

@Test func startsMirroredOnTheAutomaticCameraAndBothPagesAreValid() throws {
    let model = CameraModel()
    try model.page().validate()
    try model.settingsPage().validate()
    #expect(model.page().screen.content == .camera(PageCamera(cameraID: nil, mirrored: true)))
    #expect(model.page().screen.actions.first?.selected == true)
}

@Test func mirrorFlipsFromThePageAndIsSetFromSettings() {
    var model = CameraModel()
    let flipped = apply(&model, Surface.notchPage, "mirror", .pressed)
    #expect(flipped && !model.preferences.mirrored)
    let set = apply(&model, Surface.settingsPage, "mirrored", .toggled(true))
    #expect(set && model.preferences.mirrored)
    let fromElsewhere = apply(&model, Surface.shortcut, "mirror", .pressed)
    #expect(!fromElsewhere && model.preferences.mirrored)
}

@Test func onlyListedCamerasCanBePickedAndAnUnpluggedChoiceStays() throws {
    var model = CameraModel()
    model.cameras = [CameraDevice(id: "built-in", name: "MacBook Air Camera"), CameraDevice(id: "iphone", name: "iPhone Camera")]
    let picked = apply(&model, Surface.settingsPage, "camera", .picked("iphone"))
    #expect(picked && model.page().screen.content == .camera(PageCamera(cameraID: "iphone", mirrored: true)))
    let unknown = apply(&model, Surface.settingsPage, "camera", .picked("someone-else"))
    #expect(!unknown && model.preferences.cameraID == "iphone")
    // Unplugged, the choice stays listed and the page still validates.
    model.cameras.removeLast()
    try model.settingsPage().validate()
    let automatic = apply(&model, Surface.settingsPage, "camera", .picked("automatic"))
    #expect(automatic && model.preferences.cameraID == nil)
    model.problem = "Camera isn't allowed."
    try model.settingsPage().validate()
}
