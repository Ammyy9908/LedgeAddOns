import LedgeKit
import Testing
@testable import SelectionBarCore

private func settings(_ control: String, _ action: SurfaceEvent.Action) -> SurfaceEvent {
    .init(surface: Surface.settingsPage, control: control, action: action)
}

@Test func everyButtonStartsOnWithTheAnswerFirst() throws {
    let model = SelectionBarModel()
    #expect(model.options?.buttons == [.calculate, .copy, .search, .translate, .rewrite])
    try model.options?.validate()
    try model.settingsPage().validate()
}

@Test func togglingKeepsTheOrder() {
    var model = SelectionBarModel()
    #expect(model.handle(settings("copy", .toggled(false))) == true)
    #expect(model.options?.buttons == [.calculate, .search, .translate, .rewrite])
    #expect(model.handle(settings("copy", .toggled(true))) == true)
    #expect(model.options?.buttons == [.calculate, .copy, .search, .translate, .rewrite])
}

@Test func turningEveryButtonOffTurnsTheBarOff() throws {
    var model = SelectionBarModel()
    for button in SelectionActions.Button.allCases { #expect(model.handle(settings(button.rawValue, .toggled(false))) == true) }
    #expect(model.options == nil)
    try model.settingsPage().validate()
}

@Test func searchEngineComesOnlyFromTheList() {
    var model = SelectionBarModel()
    #expect(model.handle(settings("searchEngine", .picked("duckDuckGo"))) == true)
    #expect(model.options?.searchEngine == .duckDuckGo)
    #expect(model.handle(settings("searchEngine", .picked("https://example.com"))) == false)
    #expect(model.options?.searchEngine == .duckDuckGo)
}

@Test func aProblemOffersTryAgainWithoutChangingChoices() throws {
    var model = SelectionBarModel(preferences: .init(buttons: [.copy], searchEngine: .brave))
    model.problem = "Allow Ledge Accessibility before showing the bar beside selections."
    try model.settingsPage().validate()
    let before = model.preferences
    #expect(model.handle(settings("retry", .pressed)) == true)
    #expect(model.preferences == before && model.problem == nil)
}

@Test func unknownControlsAndSurfacesDoNothing() {
    var model = SelectionBarModel()
    #expect(model.handle(settings("paste", .toggled(true))) == false)
    #expect(model.handle(settings("copy", .pressed)) == false)
    #expect(model.handle(.init(surface: Surface.widget, control: "copy", action: .toggled(false))) == false)
}
