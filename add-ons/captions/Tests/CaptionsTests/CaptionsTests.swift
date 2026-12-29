@testable import CaptionsCore
import LedgeKit
import XCTest

final class CaptionsTests: XCTestCase {
    private var model = CaptionsModel()

    override func setUp() {
        model = CaptionsModel()
        model.status = .init(languages: ["de-DE", "en-GB", "en-US", "fr-FR", "ja-JP", "pt-BR"].map { .init(id: $0, isInstalled: $0.hasPrefix("en")) },
                             translations: ["de", "en", "fr", "ja"])
        model.settle(macLanguage: "en-GB")
    }

    override func tearDown() { assertValid() }

    private func assertValid(line: UInt = #line) {
        XCTAssertNoThrow(try model.page().validate(), line: line)
        XCTAssertNoThrow(try model.widget().validate(), line: line)
        XCTAssertNoThrow(try model.settingsPage().validate(), line: line)
        XCTAssertNoThrow(try AddOnShortcut.validate(model.shortcuts()), line: line)
    }
    private func press(_ control: String) -> [Effect] { model.handle(.init(surface: Surface.notchPage, control: control, action: .pressed)) }
    private func pick(_ row: String, _ value: String) -> [Effect] { model.handle(.init(surface: Surface.settingsPage, control: row, action: .picked(value))) }

    func testStartsInTheMacsLanguageOrTheNearest() {
        XCTAssertEqual(model.choices.options.language, "en-GB")
        for (mac, expected) in [("de-AT", "de-DE"), ("sv-SE", "en-US")] {
            model.choices = .init()
            model.settle(macLanguage: mac)
            XCTAssertEqual(model.choices.options.language, expected)
        }
        // A choice stays, until Ledge no longer has it.
        model.settle(macLanguage: "fr-FR")
        XCTAssertEqual(model.choices.options.language, "en-US")
    }

    func testStartAndStop() {
        XCTAssertEqual(press("toggle"), [.start(.init(language: "en-GB"))])
        model.status.state = .starting
        assertValid()
        XCTAssertEqual(press("toggle"), [.stop])
        model.status.state = .on
        XCTAssertEqual(press("toggle"), [.stop])
    }

    func testChangesApplyAtOnceOnlyWhileOn() {
        XCTAssertEqual(pick("language", "de-DE"), [])
        model.status.state = .on
        XCTAssertEqual(pick("translate", "en"), [.start(.init(language: "de-DE", translateTo: "en"))])
        XCTAssertEqual(press("into:off"), [.start(.init(language: "de-DE"))])
        XCTAssertEqual(model.handle(.init(surface: Surface.settingsPage, control: "original", action: .toggled(true))), [.start(.init(language: "de-DE", showsOriginal: true))])
        XCTAssertEqual(press("unknown"), [])
    }

    func testTheLastTwoLanguagesStayWhereTheyAre() {
        for language in ["de-DE", "fr-FR", "ja-JP"] { _ = pick("language", language) }
        XCTAssertEqual(model.choices.spoken, ["ja-JP", "fr-FR"])
        _ = press("spoken:fr-FR")
        XCTAssertEqual(model.choices.options.language, "fr-FR")
        XCTAssertEqual(model.choices.spoken, ["ja-JP", "fr-FR"])
    }

    func testButtonsNameTheRegionOnlyWhenTwoWouldMatch() {
        XCTAssertEqual(CaptionsModel.shortName("en-GB", among: ["en-GB", "de-DE"]), "English")
        XCTAssertEqual(CaptionsModel.shortName("en-GB", among: ["en-GB", "en-US"]), "English (GB)")
        XCTAssertEqual(press("more:spoken") + press("more:into"), [.openSettings, .openSettings])
    }

    func testAsksForTheSpokenLanguageWhenItWouldTranslateIntoItself() {
        func asks() -> Bool { String(describing: model.page()).contains("Pick the language") }
        XCTAssertFalse(asks())
        _ = pick("translate", "en")
        XCTAssertTrue(asks())
        assertValid()
        _ = pick("language", "de-DE")
        XCTAssertFalse(asks())
    }

    func testAProblemAndAMacWithoutCaptionsStillDraw() {
        model.status.problem = "Ledge couldn't listen to this Mac's sound (start -50)."
        assertValid()
        model.status = .init()
        model.choices = .init()
        model.settle()
        XCTAssertNil(model.choices.options.language)
    }
}
