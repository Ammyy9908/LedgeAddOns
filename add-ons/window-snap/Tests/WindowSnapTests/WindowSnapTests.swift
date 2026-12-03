import LedgeKit
import Testing
@testable import WindowSnapCore

/// Applies a settings event. (`#expect` can't wrap a mutating call.)
private func apply(_ model: inout WindowSnapModel, _ control: String, _ action: SurfaceEvent.Action,
                   surface: String = Surface.settingsPage) -> Bool {
    model.handle(.init(surface: surface, control: control, action: action))
}

@Test func startsWithShortcutsAndDraggingAndTheSettingsPageIsValid() throws {
    let model = WindowSnapModel()
    #expect(model.preferences == WindowSnap())
    try model.settingsPage().validate()
}

@Test func eachSettingChangesTheOptions() {
    var model = WindowSnapModel()
    let changes = [apply(&model, "shortcuts", .toggled(false)), apply(&model, "shortcutKeys", .picked("controlOptionCommand")),
                   apply(&model, "dragAnywhere", .toggled(false)), apply(&model, "dragKeys", .picked("controlOptionCommand")),
                   apply(&model, "titleBarSnap", .toggled(true)), apply(&model, "gap", .changed(9.6)),
                   apply(&model, "roomBottom", .changed(60))]
    #expect(changes.allSatisfy { $0 })
    #expect(model.preferences == WindowSnap(shortcuts: false, shortcutKeys: .controlOptionCommand, dragAnywhere: false,
                                            dragKeys: .controlOptionCommand, titleBarSnap: true, gap: 10, reserved: .init(bottom: 60)))
}

@Test func outOfRangeUnknownAndUnchangedValuesAreIgnored() {
    var model = WindowSnapModel()
    let results = [apply(&model, "gap", .changed(99)), apply(&model, "roomLeft", .changed(-4)),
                   apply(&model, "shortcutKeys", .picked("commandShift")), apply(&model, "shortcuts", .toggled(true)),
                   apply(&model, "dragAnywhere", .toggled(false), surface: Surface.shortcut)]
    #expect(results.allSatisfy { !$0 })
    #expect(model.preferences == WindowSnap())
}

@Test func takenShortcutsAreListedAndProblemsFitThePage() throws {
    var model = WindowSnapModel()
    model.taken = ["⌃⌥C", "⌃⌥D", "⌃⌥E"]
    try model.settingsPage().validate()
    #expect(WindowSnapModel.list(model.taken) == "⌃⌥C, ⌃⌥D and ⌃⌥E")
    #expect(WindowSnapModel.list(["⌃⌥C"]) == "⌃⌥C")
    model.problem = "Allow Ledge Accessibility before snapping windows by dragging."
    try model.settingsPage().validate()
}
