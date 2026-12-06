import Foundation
import LedgeKit
import Testing
@testable import VoiceTranscribeCore

/// Applies a settings event. (`#expect` can't wrap a mutating call.)
private func apply(_ model: inout VoiceTranscribeModel, _ control: String, _ action: SurfaceEvent.Action,
                   surface: String = Surface.settingsPage) -> Bool {
    model.handle(.init(surface: surface, control: control, action: action))
}

@Test func startsWithTheShortcutAndRightOptionAndTheSettingsPageIsValid() throws {
    let model = VoiceTranscribeModel()
    #expect(model.preferences == VoiceTranscribe())
    try model.settingsPage().validate()
}

@Test func eachSettingChangesTheOptions() {
    var model = VoiceTranscribeModel()
    model.status.languages = ["en-IN", "en-US", "fr-FR"]
    let changes = [apply(&model, "shortcut", .picked("controlOptionV")), apply(&model, "holdKey", .picked("fn")),
                   apply(&model, "language", .picked("fr-FR")), apply(&model, "spaceAfter", .toggled(false))]
    #expect(changes.allSatisfy { $0 })
    #expect(model.preferences == VoiceTranscribe(shortcut: .controlOptionV, holdKey: .fn, language: "fr-FR", spaceAfter: false))
    #expect(apply(&model, "language", .picked("mac")))
    #expect(model.preferences.language == nil)
}

@Test func unknownUnlistedAndUnchangedValuesAreIgnored() {
    var model = VoiceTranscribeModel()
    model.status.languages = ["en-IN"]
    let results = [apply(&model, "holdKey", .picked("leftShift")), apply(&model, "language", .picked("xx-YY")),
                   apply(&model, "shortcut", .picked("controlOptionCommandSpace")), apply(&model, "spaceAfter", .toggled(true)),
                   apply(&model, "spaceAfter", .toggled(false), surface: Surface.shortcut)]
    #expect(results.allSatisfy { !$0 })
    #expect(model.preferences == VoiceTranscribe())
}

@Test func languagesTakenShortcutsAndProblemsFitThePage() throws {
    var model = VoiceTranscribeModel(preferences: .init(language: "de-DE"))
    model.status = .init(takenShortcut: "⌃⌥V", languages: ["fr-FR", "en-IN"])
    let options = model.languageOptions()
    #expect(options.first?.id == "mac")
    #expect(Set(options.map(\.id)) == ["mac", "fr-FR", "en-IN", "de-DE"])
    try model.settingsPage().validate()
    model.preferences.shortcut = .off
    model.preferences.holdKey = .off
    model.problem = "Allow Ledge Accessibility before dictating with a shortcut or a held key."
    try model.settingsPage().validate()
}

@Test func manyLanguagesStayWithinThePickersLimitAndKeepTheMacsRegions() throws {
    var model = VoiceTranscribeModel(preferences: .init(language: "fr-CA"))
    let regions = ["AT", "AU", "BE", "BR", "CA", "CH", "CN", "DE", "ES", "FR", "GB", "HK", "IE", "IN", "IT", "JP", "MX", "NZ", "PT", "US"]
    model.status.languages = ["en", "fr", "de", "es", "pt", "it"].flatMap { base in regions.map { "\(base)-\($0)" } }
    let options = model.languageOptions(macLanguage: "en")
    #expect(options.count <= 50)
    let ids = Set(options.map(\.id))
    #expect(ids.isSuperset(of: ["mac", "en-IN", "en-GB", "en-US", "fr-CA", "fr-FR", "de-DE", "es-ES"]))
    #expect(!ids.contains("de-AT"))
    try model.settingsPage().validate()
}

@Test func enginesWordsAndTheModelShowOnAValidPage() throws {
    var model = VoiceTranscribeModel()
    #expect(apply(&model, "engine", .picked("parakeet")))
    #expect(apply(&model, "vocabulary", .edited(" Ledge, Sumit,\nledge, , SwiftUI ")))
    #expect(model.preferences.engine == .parakeet && model.preferences.vocabulary == ["Ledge", "Sumit", "SwiftUI"])
    #expect(!apply(&model, "vocabulary", .edited("Ledge, Sumit, SwiftUI")))  // the same words
    #expect(!apply(&model, "engine", .picked("siri")))
    for state in [VoiceTranscribe.Model.State.downloading, .ready, .failed, .notInstalled] {
        model.status.model = .init(state: state, progress: 0.4, problem: "The network is offline.", bytes: 600_000_000)
        try model.settingsPage().validate()
    }
    model.status.model = .init(state: .downloading)  // loading from disk
    try model.settingsPage().validate()
    func pressed(_ control: String) -> SurfaceEvent { .init(surface: Surface.settingsPage, control: control, action: .pressed) }
    #expect(model.modelAction(pressed("download")) == .download && model.modelAction(pressed("reinstall")) == .download)
    #expect(model.modelAction(pressed("deleteModel")) == .delete && model.modelAction(pressed("cancelDownload")) == .delete)
    #expect(model.modelAction(pressed("retry")) == nil && !apply(&model, "download", .pressed))  // never Ledge's options
    #expect(apply(&model, "engine", .picked("apple")))
    #expect(model.modelAction(pressed("download")) == nil)
    try model.settingsPage().validate()
}

@Test func wordsStayWithinLedgesLimits() {
    let many = (0...150).map { "word\($0)" }.joined(separator: ",") + "," + String(repeating: "x", count: 80)
    let words = VoiceTranscribeModel.words(many)
    #expect(words.count == VoiceTranscribe.maximumWords)
    #expect((try? VoiceTranscribe(vocabulary: words).validate()) != nil)
    #expect(VoiceTranscribeModel.words(String(repeating: "x", count: 80)).first?.count == VoiceTranscribe.maximumWordLength)
}

/// Applies a change to what the page shows.
private func show(_ model: inout VoiceTranscribeModel, _ control: String, _ action: SurfaceEvent.Action) -> Bool {
    model.show(.init(surface: Surface.settingsPage, control: control, action: action))
}

@Test func statisticsShowLikeDroppysOverviewAndActivity() throws {
    var model = VoiceTranscribeModel()
    #expect(model.settingsPage().sections.first?.id != "statistics")  // Ledge before 0.34
    let today = ISO8601DateFormatter().date(from: "2026-12-05T12:00:00Z")!
    model.status.statistics = .init(words: 31, seconds: 15.24, dictations: 3, days: [
        .init(date: "2026-01-02", words: 20, seconds: 10, dictations: 2), .init(date: "2026-12-05", words: 11, seconds: 5.24, dictations: 1),
    ])
    func figures() throws -> [SettingsRow.Figure] {
        let page = model.settingsPage(today: today)
        try page.validate()
        guard case .figures(let items)? = page.sections.first?.rows.last?.control else { return [] }
        return items
    }
    #expect(try figures().map(\.value) == ["122", "31 sec", "31"])
    #expect(show(&model, "period", .picked("today")))
    #expect(try figures().map(\.value) == ["126", "11 sec", "11"])
    #expect(!show(&model, "period", .picked("decade")))
    #expect(show(&model, "statisticsView", .picked("activity")))
    let page = model.settingsPage(today: today)
    try page.validate()
    guard case let .activity(counts, lastDay)? = page.sections.first?.rows.first?.control else { Issue.record("no grid"); return }
    #expect(lastDay == "2026-12-05" && counts.count == VoiceTranscribe.Statistics.maximumDays && counts.last == 11 && counts.reduce(0, +) == 31)
    model.status.statistics = .init()
    model.statisticsView = "overview"
    #expect(try figures().first?.value == "–")
    #expect([200, 7500, 3600, 0].map(VoiceTranscribeModel.duration) == ["3 min 20 sec", "2 hr 5 min", "1 hr", "0 sec"])
}
