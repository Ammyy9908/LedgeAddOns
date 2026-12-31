import Foundation
import LedgeKit
import Testing
@testable import TrackpadEdgesCore

private func event(_ surface: String, _ control: String, _ action: SurfaceEvent.Action) -> SurfaceEvent {
    SurfaceEvent(surface: surface, control: control, action: action)
}

@Test func settingsChangeWhatIsSaved() throws {
    var model = EdgesModel()
    _ = model.handle(event(Surface.settingsPage, "top", .picked("nothing")))
    _ = model.handle(event(Surface.settingsPage, "left", .picked("brightness")))
    _ = model.handle(event(Surface.settingsPage, "key", .picked("option")))
    _ = model.handle(event(Surface.settingsPage, "on", .toggled(false)))
    #expect(model.saved[.top] == .nothing && model.saved[.left] == .brightness && model.saved[.right] == .brightness)
    #expect(model.saved.heldKey == .option && !model.saved.isOn)
    #expect(try JSONDecoder().decode(Saved.self, from: JSONEncoder().encode(model.saved)) == model.saved)
    let before = model.saved
    _ = model.handle(event(Surface.settingsPage, "left", .picked("something else")))
    #expect(model.saved == before)
}

/// The shortcut works with the notch closed, so only it needs a row to say what happened.
@Test func onlyTheShortcutShowsARow() {
    var model = EdgesModel()
    #expect(model.handle(event(Surface.shortcut, "power", .pressed))?.text == "Edge slides off")
    #expect(!model.saved.isOn)
    #expect(model.handle(event(Surface.widget, "power", .pressed)) == nil)
    #expect(model.saved.isOn)
}

@Test func ledgeAcceptsWhatItShows() throws {
    var model = EdgesModel()
    for (on, trackpad, key) in [(true, true, HeldKey.none), (true, false, .option), (false, true, .command)] {
        model.saved.isOn = on
        model.hasTrackpad = trackpad
        model.saved.heldKey = key
        try model.settingsPage().validate()
        try model.widget().validate()
    }
    try AddOnShortcut.validate([EdgesModel.shortcut])
}
