import Foundation
import LedgeKit
import Testing
@testable import HomebrewCore

private let now = Date(timeIntervalSince1970: 1_798_700_000)
private let brew = "/opt/homebrew/bin/brew"

/// What `brew outdated --json=v2` answered on a Mac with Homebrew 7.0.25, cut down, with an app and a pin added.
private let outdated = """
{
  "formulae": [
    {"name": "dav1d", "installed_versions": ["1.5.4"], "current_version": "1.6.0", "pinned": false, "pinned_version": null},
    {"name": "ffmpeg", "installed_versions": ["9.0.2_1"], "current_version": "9.1_1", "pinned": false, "pinned_version": null},
    {"name": "gh", "installed_versions": ["2.104.0"], "current_version": "2.108.0", "pinned": false, "pinned_version": null},
    {"name": "ghostscript", "installed_versions": ["10.08.0"], "current_version": "10.08.1", "pinned": true, "pinned_version": "10.08.0"}
  ],
  "casks": [
    {"name": "iterm2", "installed_versions": ["3.6.1"], "current_version": "3.6.4", "pinned": false, "pinned_version": null}
  ]
}
"""
private let nothing = #"{"formulae": [], "casks": []}"#
private let onRequest = "ffmpeg\ngh\nghostscript\n"

private func report(_ json: String = outdated, _ chosen: String = onRequest) throws -> Report {
    try Report(outdated: Data(json.utf8), onRequest: chosen)
}

private func model(_ report: Report?, failure: Failure? = nil) -> HomebrewModel {
    var model = HomebrewModel(brew: brew)
    model.started()
    model.finished(report, failure: failure, refreshed: true, now: now)
    return model
}

private func press(_ control: String, item: String? = nil) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.notchPage, control: control, action: .pressed, item: item)
}

private func words<Value: Encodable>(_ surface: Value) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    return String(decoding: try encoder.encode(surface), as: UTF8.self)
}

private func json(_ names: [String]) -> String {
    let items = names.map { #"{"name": "\#($0)", "installed_versions": ["1"], "current_version": "2"}"# }
    return #"{"formulae": [\#(items.joined(separator: ","))], "casks": []}"#
}

// MARK: Reading brew

@Test func toolsAreWhatWasAskedForAndTheRestAreLibraries() throws {
    let report = try report()
    #expect(report.tools.map(\.name) == ["ffmpeg", "gh", "ghostscript"])
    #expect(report.libraries.map(\.name) == ["dav1d"])
    #expect(report.apps.map(\.name) == ["iterm2"])
    #expect(report.updates.map(\.name) == ["ffmpeg", "gh", "iterm2"])
    #expect(report.pinned.map(\.name) == ["ghostscript"])
}

@Test func aToolFromATapMatchesItsShortName() throws {
    let report = try report(json(["someone/tap/tool"]), "tool\n")
    #expect(report.tools.map(\.name) == ["someone/tap/tool"])
}

@Test func anAnswerThatIsNotTheJSONNeverReadsAsUpToDate() {
    for broken in ["", "Error: something", "{}", #"{"formulae": []}"#, #"{"formulae": [{"name": "gh"}], "casks": []}"#] {
        #expect(throws: (any Error).self) { try report(broken) }
    }
}

@Test func aNameThatIsNotAPackageNameIsLeftOut() throws {
    let report = try report(json(["gh; rm -rf ~", "--force", "$(id)", "openssl@3", "gtk+3"]), "")
    #expect(report.libraries.map(\.name) == ["openssl@3", "gtk+3"])
}

@Test func anotherBrewRunningIsToldApartFromNoConnection() {
    #expect(Failure.updating("Error: Another `brew update` process is already running.") == .busy)
    #expect(Failure.updating("curl: (6) Could not resolve host: formulae.brew.sh") == .notRefreshed)
}

// MARK: The schedule

@Test func checksOnceADayOrWeekOrNever() throws {
    var model = HomebrewModel(brew: brew)
    #expect(model.nextCheck(now: now) == now)
    model.started()
    #expect(model.nextCheck(now: now) == nil)
    model.finished(try report(), failure: nil, refreshed: true, now: now)
    #expect(model.nextCheck(now: now) == now.addingTimeInterval(86_400))
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "every", action: .picked("week")))
    #expect(model.nextCheck(now: now) == now.addingTimeInterval(604_800))
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "every", action: .picked("never")))
    #expect(model.nextCheck(now: now) == nil)
}

@Test func aFailedCheckWaitsAnHourAndKeepsTheOldList() throws {
    var model = model(try report())
    let later = now.addingTimeInterval(86_400)
    model.started()
    model.finished(try report(), failure: .notRefreshed, refreshed: true, now: later)
    #expect(model.saved.checkedAt == now)
    #expect(model.saved.report != nil)
    #expect(model.nextCheck(now: later) == later.addingTimeInterval(3_600))
    // Reading the list again on opening the notch doesn't hide that it's old, or count as a check.
    model.started()
    model.finished(try report(), failure: nil, refreshed: false, now: later)
    #expect(model.failure == .notRefreshed)
    #expect(model.saved.checkedAt == now)
}

@Test func aClockSetBackDoesNotStopChecks() throws {
    let model = model(try report())
    let earlier = now.addingTimeInterval(-10_000_000)
    #expect(model.nextCheck(now: earlier) == earlier.addingTimeInterval(86_400))
}

@Test func withoutHomebrewNothingIsScheduled() throws {
    let model = HomebrewModel()
    #expect(model.nextCheck(now: now) == nil)
    #expect(try words(model.page()).contains("Homebrew isn't installed"))
    #expect(try words(model.widget()).contains("Homebrew isn't installed"))
    #expect(try words(model.settingsPage()).contains("Not installed"))
}

@Test func settingsSurviveBeingSaved() throws {
    let saved = model(try report()).saved
    #expect(try JSONDecoder().decode(Saved.self, from: JSONEncoder().encode(saved)) == saved)
}

// MARK: Surfaces

@Test func aClickOpensOnlyAListedPackage() throws {
    var model = model(try report())
    #expect(model.handle(press("updates", item: "rm -rf ~")) == nil)
    #expect(model.page().screen.id == "updates")
    #expect(model.handle(press("copy")) == nil)
    #expect(model.handle(press("update")) == nil)

    _ = model.handle(press("updates", item: "brew upgrade --formula gh"))
    #expect(model.page().screen.id == "package")
    #expect(model.handle(press("copy")) == .copy("brew upgrade --formula gh"))
    #expect(model.handle(press("update")) == .update(.one(try report().tools[1])))
}

@Test func librariesAreOneRowThatOpens() throws {
    var model = model(try report())
    #expect(try words(model.page()).contains("1 library"))
    #expect(try !words(model.page()).contains("dav1d"))
    #expect(model.handle(press("updates", item: "libraries")) == nil)
    #expect(model.page().screen.id == "libraries")
    #expect(try words(model.page()).contains("dav1d"))
    // A library opened from there goes back there.
    _ = model.handle(press("libraries", item: "brew upgrade --formula dav1d"))
    #expect(model.page().screen.depth == 2)
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page().screen.id == "libraries")
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page().screen.id == "updates")
}

// MARK: Updating

@Test func appsAndPinnedToolsCanOnlyBeCopied() throws {
    for command in ["brew upgrade --cask iterm2", "brew upgrade --formula ghostscript"] {
        var model = model(try report())
        _ = model.handle(press("updates", item: command))
        #expect(model.handle(press("update")) == nil)
        #expect(model.handle(press("copy")) == .copy(command))
    }
}

@Test func updateAllNeedsASecondPressAndLeavesOutAppsAndPins() throws {
    var model = model(try report())
    #expect(model.handle(press("update-all")) == nil)
    #expect(model.handle(press("all")) == nil)
    let page = try words(model.page())
    #expect(page.contains("ffmpeg, gh, and 1 library"))
    #expect(page.contains("Update 3 packages"))
    #expect(page.contains("Apps aren't included"))
    #expect(model.handle(press("update-all")) == .update(.all(["ffmpeg", "gh", "dav1d"])))
}

@Test func onlyOneUpdateRunsAtATime() throws {
    var model = model(try report())
    model.startedUpdate(.all(["gh"]))
    #expect(model.nextCheck(now: now.addingTimeInterval(1_000_000)) == nil)
    _ = model.handle(press("updates", item: "brew upgrade --formula gh"))
    #expect(model.handle(press("update")) == nil)
    _ = model.handle(press("all"))
    #expect(model.handle(press("update-all")) == nil)
}

@Test func theActivityFollowsTheUpdate() throws {
    let gh = Target.one(try report().tools[1])
    var model = model(try report())
    #expect(model.activities().isEmpty)
    model.startedUpdate(gh)
    #expect(model.activities().map(\.text) == ["Updating gh"])
    #expect(try words(model.page()).contains("Updating gh…"))
    model.finishedUpdate(try report(nothing), trouble: nil)
    #expect(model.activities().map(\.text) == ["Updated gh"])
    #expect(model.activities().first?.lasts != nil)

    model.startedUpdate(gh)
    model.finishedUpdate(try report(), trouble: Trouble(gh, notStarted: "Why"))
    #expect(model.activities().map(\.text) == ["Problem updating gh"])
    #expect(model.page().screen.id == "trouble")
    #expect(model.handle(press("again")) == .update(gh))
    _ = model.handle(press(PageScreen.backControl))
    #expect(model.page().screen.id == "updates")
}

@Test func anUpdateIsJudgedByWhatIsStillOutdated() throws {
    let before = try report(), gh = Target.one(before.tools[1]), after = try report(json(["dav1d"]))
    func result(_ status: Int32, _ errors: String = "") -> Command { Command(status: status, output: Data(), errors: errors) }

    #expect(Trouble(gh, result(0), report: after, broken: []) == nil)
    // Homebrew said it worked, and it didn't.
    #expect(Trouble(gh, result(0), report: before, broken: [])?.title == "Couldn't update gh")
    let failed = Trouble(gh, result(1, "==> Upgrading gh\n\u{1B}[31mError:\u{1B}[0m No space left\nTry again\n"), report: before, broken: [])
    #expect(failed?.lines == ["Error: No space left", "Try again"])
    #expect(failed?.target == gh)
    // It's updated, so there's nothing to try again.
    let finished = Trouble(gh, result(1, "Error: cleanup"), report: after, broken: [])
    #expect(finished?.title == "Updated gh, with a problem")
    #expect(finished?.target == nil)
    let some = Trouble(.all(["gh", "dav1d"]), result(1), report: after, broken: [])
    #expect(some?.title == "1 of 2 packages not updated")
    #expect(some?.target == .all(["dav1d"]))
    #expect(Trouble(gh, result(0), report: after, broken: ["gh"])?.title == "Commands missing: gh")
}

@Test func anOlderSaveWithNothingToRepairStillReads() throws {
    let saved = try JSONDecoder().decode(Saved.self, from: Data(#"{"every": "week"}"#.utf8))
    #expect(saved.every == .week)
    #expect(saved.linked == nil)
}

// MARK: Security

private func toggle(_ on: Bool) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.settingsPage, control: "security", action: .toggled(on))
}

/// The security check is on, and has said this about gh, ffmpeg and ghostscript.
private func scanned(gh: Verdict = .vulnerable, ffmpeg: Verdict = .noneKnown, ghostscript: Verdict = .unknown) throws -> HomebrewModel {
    var model = model(try report())
    _ = model.handle(toggle(true))
    scan(&model, try report(), ["gh 2.104.0": gh, "ffmpeg 9.0.2_1": ffmpeg, "ghostscript 10.08.0": ghostscript])
    return model
}

private func scan(_ model: inout HomebrewModel, _ report: Report, _ verdicts: [String: Verdict]) {
    model.started()
    model.finished(report, failure: nil, refreshed: true, verdicts: verdicts, now: now)
}

private func placed(_ placement: ActivityPlacement) -> ActivityPlacementChange {
    ActivityPlacementChange(activity: "security", placement: placement)
}

@Test func theSecurityCheckIsOffUntilItIsTurnedOn() throws {
    var model = model(try report())
    #expect(model.saved.security == nil)
    // Verdicts that arrive after it was turned off are dropped.
    scan(&model, try report(), ["gh 2.104.0": .vulnerable])
    #expect(model.vulnerable.isEmpty)
    #expect(model.alert().isEmpty)
    #expect(model.handle(toggle(true)) == .check)
    #expect(model.handle(toggle(true)) == nil)
    #expect(model.handle(toggle(false)) == nil)
    #expect(model.saved.security == nil)
}

@Test func securityFixesComeFirst() throws {
    let model = try scanned()
    let page = try words(model.page())
    let gh = try #require(page.range(of: "brew upgrade --formula gh\"")), ffmpeg = try #require(page.range(of: "brew upgrade --formula ffmpeg"))
    #expect(gh.lowerBound < ffmpeg.lowerBound)
    #expect(page.contains("Security · 2.104.0"))
    #expect(!page.contains("Security · 9.0.2_1"))
    #expect(try words(model.widget()).contains("1 security update"))
}

@Test func aToolThatCouldNotBeCheckedIsNamed() throws {
    #expect(try words(scanned().page()).contains("Not checked for security: ghostscript."))
    #expect(try words(scanned().settingsPage()).contains("1 tool · 1 not checked"))
    #expect(try !words(scanned(ghostscript: .noneKnown).page()).contains("Not checked for security"))
    #expect(try words(scanned(gh: .unknown, ffmpeg: .unknown).settingsPage()).contains("Couldn't be checked"))
}

@Test func theNoticeComesOnceForEachVersion() throws {
    var model = try scanned()
    let verdicts = try #require(model.saved.security).verdicts
    #expect(model.alert().map(\.text) == ["Security update: gh"])
    // Never shown, so it isn't used up.
    model.placed(placed(.outranked))
    model.placed(placed(.suppressed))
    #expect(!model.alert().isEmpty)
    model.placed(placed(.center))
    #expect(model.alert().isEmpty)
    scan(&model, try report(), verdicts)
    #expect(model.alert().isEmpty)

    // Another tool is new, and so is gh at another version.
    scan(&model, try report(), verdicts.merging(["ffmpeg 9.0.2_1": .vulnerable]) { $1 })
    #expect(model.alert().map(\.text) == ["Security update: ffmpeg"])
    model.placed(placed(.side))
    let later = try report(outdated.replacingOccurrences(of: "2.104.0", with: "2.105.0"))
    scan(&model, later, ["gh 2.105.0": .vulnerable, "ffmpeg 9.0.2_1": .vulnerable])
    #expect(model.alert().map(\.text) == ["Security update: gh"])
}

@Test func aFailedCheckDoesNotTakeBackAProblem() throws {
    var model = try scanned()
    scan(&model, try report(), ["gh 2.104.0": .unknown, "ffmpeg 9.0.2_1": .unknown, "ghostscript 10.08.0": .unknown])
    #expect(model.vulnerable.map(\.name) == ["gh"])
    scan(&model, try report(), ["gh 2.104.0": .noneKnown])
    #expect(model.vulnerable.isEmpty)
}

@Test func theNoticeNeverCoversAnUpdate() throws {
    var model = try scanned()
    model.startedUpdate(.all(["gh"]))
    #expect(model.alert().isEmpty)
}

// MARK: What it shows

@Test func longTextIsBrokenIntoLinesThatFit() {
    #expect(wrapped("one two three", width: 7) == ["one two", "three"])
    #expect(wrapped("Error:\nsee https://a.example/b", width: 10) == ["Error:", "see", "https://a.", "example/b"])
    #expect(wrapped("") == [])
}

@Test func theWidgetCountsWhatWasChosen() throws {
    let widget = try words(model(try report()).widget())
    #expect(widget.contains("3 updates"))
    #expect(widget.contains("ffmpeg, gh and 1 more"))
    #expect(try words(model(try report(json(["dav1d"]), "")).widget()).contains("Your tools are up to date"))
}

@Test func upToDateIsSaidOnlyOnceHomebrewHasAnswered() throws {
    #expect(try words(model(try report(nothing)).page()).contains("Everything is up to date"))
    #expect(try !words(HomebrewModel(brew: brew).page()).contains("up to date"))
    #expect(try !words(model(nil, failure: .unreadable).page()).contains("up to date"))
}

@Test func everySurfaceIsOneLedgeAccepts() throws {
    let many = try report(json((0..<150).map { "tool\($0)" }), (0..<150).map { "tool\($0)" }.joined(separator: "\n"))
    var opened = model(try report())
    _ = opened.handle(press("updates", item: "libraries"))
    let security = try scanned(gh: .vulnerable, ffmpeg: .vulnerable)
    var securityPackage = security
    _ = securityPackage.handle(press("updates", item: "brew upgrade --formula gh"))
    #expect(try words(securityPackage.page()).contains("known security problems"))
    try LiveActivity.validate(securityPackage.alert())
    var package = model(try report()), all = package, updating = package, failed = package
    _ = package.handle(press("updates", item: "brew upgrade --formula gh"))
    _ = all.handle(press("all"))
    updating.startedUpdate(.all(["gh"]))
    failed.startedUpdate(.all(["gh"]))
    let long = Command(status: 1, output: Data(), errors: (0..<50).map { _ in "Error: " + String(repeating: "x", count: 500) }.joined(separator: "\n"))
    failed.finishedUpdate(try report(), trouble: Trouble(.all(["gh"]), long, report: try report(), broken: []))
    for model in [HomebrewModel(), HomebrewModel(brew: brew), model(try report()), model(try report(nothing)), opened,
                  package, all, updating, failed, security, securityPackage, model(nil, failure: .busy), model(try report(), failure: .notRefreshed), model(many)] {
        try model.page().validate()
        try model.widget().validate()
        try model.settingsPage().validate()
        try LiveActivity.validate(model.activities())
    }
    #expect(try words(model(many).page()).contains("50 more aren't shown"))
}
