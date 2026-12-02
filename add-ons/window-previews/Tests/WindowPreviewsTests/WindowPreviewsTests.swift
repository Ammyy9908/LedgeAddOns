import LedgeKit
import Testing
@testable import WindowPreviewsCore

/// Applies a settings event. (`#expect` can't wrap a mutating call.)
private func apply(_ model: inout WindowPreviewsModel, _ control: String, _ action: SurfaceEvent.Action,
                   surface: String = Surface.settingsPage) -> Bool {
    model.handle(.init(surface: surface, control: control, action: action))
}

@Test func startsWithEverythingOnAndTheSettingsPageIsValid() throws {
    let model = WindowPreviewsModel()
    #expect(model.preferences == WindowPreviews())
    try model.settingsPage().validate()
}

@Test func eachSettingChangesTheOptions() {
    var model = WindowPreviewsModel()
    let changes = [apply(&model, "dockPreviews", .toggled(false)), apply(&model, "switcher", .toggled(false)),
                   apply(&model, "shortcut", .picked("controlOptionTab")), apply(&model, "size", .picked("large")),
                   apply(&model, "showsTitles", .toggled(false))]
    #expect(changes.allSatisfy { $0 })
    #expect(model.preferences == WindowPreviews(dockPreviews: false, switcher: false, shortcut: .controlOptionTab, size: .large, showsTitles: false))
}

@Test func unknownChoicesAndOtherSurfacesAreIgnoredAndProblemsFitThePage() throws {
    var model = WindowPreviewsModel()
    let unknownShortcut = apply(&model, "shortcut", .picked("commandTab"))
    let unknownSize = apply(&model, "size", .picked("huge"))
    let elsewhere = apply(&model, "switcher", .toggled(false), surface: Surface.shortcut)
    #expect(!unknownShortcut && !unknownSize && !elsewhere)
    #expect(model.preferences == WindowPreviews())
    model.problem = "⌥Tab is already used by another app. Pick the other shortcut."
    try model.settingsPage().validate()
}
