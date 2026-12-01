import LedgeKit
import Testing
@testable import LidFoldCore

@Test func startsOnFollowingTheLidAndTheSettingsPageIsValid() throws {
    let model = LidFoldModel()
    #expect(model.options == LidFold(followsLid: true, tempo: .duo))
    try model.settingsPage().validate()
}

@Test func tempoAndFollowingChangeTheOptionsAndUnknownTemposAreIgnored() {
    var model = LidFoldModel()
    #expect(model.handle(.init(surface: Surface.settingsPage, control: "followsLid", action: .toggled(false))) == .configure)
    #expect(model.handle(.init(surface: Surface.settingsPage, control: "tempo", action: .picked("quick"))) == .configure)
    #expect(model.options == LidFold(followsLid: false, tempo: .quick))
    #expect(model.handle(.init(surface: Surface.settingsPage, control: "tempo", action: .picked("slow"))) == nil)
    #expect(model.preferences.tempo == .quick)
}

@Test func onlyThePlayButtonPlaysAndProblemsFitThePage() throws {
    var model = LidFoldModel()
    #expect(model.handle(.init(surface: Surface.settingsPage, control: "play", action: .pressed)) == .play)
    #expect(model.handle(.init(surface: Surface.shortcut, control: "play", action: .pressed)) == nil)
    model.problem = "This Mac has no lid angle sensor Ledge can read."
    try model.settingsPage().validate()
}
