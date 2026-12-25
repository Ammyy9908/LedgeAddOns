import AppKit
import Foundation
import LedgeKit
import Testing
@testable import OpenRouterUsageCore

private let now = Date()

private func account(_ server: Server) async throws -> Account { try await server.openRouter.account(key: "k") }

private func model(_ account: Account?, failure: Failure? = nil) -> UsageModel {
    var model = UsageModel()
    model.hasKey = true
    if let account { model.finishedReading(.success(account)) }
    if let failure { model.finishedReading(.failure(failure)) }
    return model
}

private func team() async throws -> Account {
    try await account(Server(key: keyJSON(management: true), credits: bought150,
                             keys: [keyJSON("studio-app", hash: "a", today: 1.68, month: 20.35), keyJSON("notes", hash: "b", today: 0.16, month: 11.21)]))
}

private func press(_ control: String, item: String? = nil) -> SurfaceEvent {
    SurfaceEvent(surface: Surface.notchPage, control: control, action: .pressed, item: item)
}

/// Every text on a surface, for checking what it says.
private func words<Value: Encodable>(_ surface: Value) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    return String(decoding: try encoder.encode(surface), as: UTF8.self)
}

@Test func moneyNeverHidesASmallSpend() {
    #expect(money(0) == "$0.00")
    #expect(money(0.004) == "<$0.01")
    #expect(money(1234.5) == "$1,234.50")
    #expect(money(-0.001) == "$0.00")
    #expect(money(-0.5) == "-$0.50")
}

@Test func headlineIsCreditsThenTheLimitThenTheSpend() async throws {
    let credits = Headline(try await team())
    #expect(credits.amount == "$87.62")
    #expect(credits.meaning == "left of $150.00")
    #expect(credits.usedText == "$62.38 of $150.00 used")

    let limited = Headline(try await account(Server(key: keyJSON(limit: 100, left: 74.5, reset: "monthly"))))
    #expect(limited.amount == "$74.50")
    #expect(limited.meaning == "left of its $100.00 limit")
    #expect(limited.used == 0.255)

    let open = Headline(try await account(Server(key: keyJSON(month: 10))))
    #expect(open.amount == "$20.00")
    #expect(open.used == nil)
}

@Test func anUnusedAccountShowsZerosAndNoBar() async throws {
    let empty: (Int, Any) = (200, ["data": ["total_credits": 0, "total_usage": 0]])
    let head = Headline(try await account(Server(key: keyJSON(management: true), credits: empty)))
    #expect(head.amount == "$0.00")
    #expect(head.used == nil)
}

@Test func overspentAccountStaysAValidBar() async throws {
    let over: (Int, Any) = (200, ["data": ["total_credits": 10, "total_usage": 10.5]])
    let usage = model(try await account(Server(key: keyJSON(management: true), credits: over)))
    #expect(Headline(usage.account!).amount == "-$0.50")
    try usage.widget().validate()
    try usage.page().validate()
}

@Test func openingAKeyAndShowingItOnTheWidget() async throws {
    var usage = model(try await team())
    #expect(try words(usage.widget()).contains("All keys"))
    #expect(usage.handle(press("keys", item: "a")) == nil)
    #expect(try words(usage.page()).contains("studio-app"))
    _ = usage.handle(press("show"))
    #expect(usage.saved.shownKey == "a")
    let widget = try words(usage.widget())
    #expect(widget.contains("studio-app") && widget.contains("$1.68") && widget.contains("$87.62"))
    #expect(try words(usage.widget().compactContent!).contains("studio-app"))
    _ = usage.handle(press("show"))
    #expect(usage.saved.shownKey == nil)
    _ = usage.handle(press(PageScreen.backControl))
    #expect(usage.page().screen.id == "account")
}

@Test func aDeletedKeyLeavesTheWidget() async throws {
    var usage = model(try await team())
    usage.saved.shownKey = "a"
    usage.openKey = "a"
    usage.finishedReading(.success(try await account(Server(key: keyJSON(management: true), keys: [keyJSON("notes", hash: "b")]))))
    #expect(usage.saved.shownKey == nil)
    #expect(usage.page().screen.id == "account")
}

@Test func offlineKeepsTheNumbersAndABadKeyDrops() async throws {
    let offline = model(try await team(), failure: .offline)
    #expect(try words(offline.widget()).contains("$87.62"))
    #expect(try words(offline.widget()).contains("Can't reach OpenRouter"))
    let refused = model(try await team(), failure: .badKey)
    #expect(!(try words(refused.widget()).contains("$87.62")))
    #expect(try words(refused.page()).contains("OpenRouter refused the key"))
}

@Test func refreshingWaitsForItsTurn() async throws {
    var usage = UsageModel()
    #expect(!usage.mayRead(now: now))
    #expect(usage.nextRead(now: now) == nil)
    usage.hasKey = true
    #expect(usage.nextRead(now: now) == now)
    usage.startedReading(now: now)
    #expect(!usage.mayRead(now: now))
    #expect(usage.nextRead(now: now) == nil)
    usage.finishedReading(.failure(.offline))
    #expect(usage.mayRead(now: now))
    #expect(usage.nextRead(now: now) == now.addingTimeInterval(300))
    let until = now.addingTimeInterval(900)
    usage.finishedReading(.failure(.limited(until: until)))
    #expect(!usage.mayRead(now: now))
    #expect(usage.mayRead(now: until))
    #expect(usage.nextRead(now: now) == until)
}

@Test func aPastedKeyIsTrimmedHandedOverAndNeverShown() async throws {
    var usage = UsageModel()
    func typed(_ text: String) -> SurfaceEvent { SurfaceEvent(surface: Surface.settingsPage, control: "key", action: .edited(text)) }
    #expect(usage.handle(typed("  sk-or-v1-abc\n")) == .saveKey("sk-or-v1-abc"))
    #expect(usage.handle(typed(" ")) == nil)
    #expect(usage.handle(typed("sk-or\nX-Other: 1")) == nil)
    #expect(usage.problem != nil)
    #expect(!(try words(usage.settingsPage()).contains("sk-or-v1-abc")))
    #expect(!(try words(usage.saved).contains("sk-or")))
}

@Test func aNewKeyForgetsTheOldOnesNumbers() async throws {
    var usage = model(try await team())
    usage.saved.shownKey = "a"
    usage.keyChanged(hasKey: true)
    #expect(usage.account == nil && usage.saved.shownKey == nil)
    #expect(usage.mayRead(now: now))
}

@Test func onlyOfferedIntervalsAreSaved() {
    var usage = UsageModel()
    _ = usage.handle(SurfaceEvent(surface: Surface.settingsPage, control: "every", action: .picked("15")))
    _ = usage.handle(SurfaceEvent(surface: Surface.settingsPage, control: "every", action: .picked("0")))
    #expect(usage.saved.refreshMinutes == 15)
}

@Test func everyStateIsAValidSurface() async throws {
    let many = Server(key: keyJSON(management: true), credits: bought150,
                      keys: (0..<130).map { keyJSON(String(repeating: "long name ", count: 20), hash: "\($0)", disabled: $0 == 0) })
    var states = [UsageModel(), model(nil), model(try await team()), model(try await account(many)),
                  model(try await account(Server(key: keyJSON(limit: 5, left: 0)))),
                  model(try await account(Server(key: keyJSON(management: true))))]
    for failure in [Failure.badKey, .notAllowed, .offline, .limited(until: now), .unavailable, .unreadable, .keychain] {
        states += [model(nil, failure: failure), model(try await team(), failure: failure)]
    }
    var open = model(try await account(many))
    _ = open.handle(press("keys", item: "0"))
    var reading = model(try await team())
    reading.startedReading(now: now)
    for state in states + [open, reading] {
        try state.widget().validate()
        try state.page().validate()
        try state.settingsPage().validate()
    }
}

@Test func symbolsExist() {
    for name in ["creditcard", "key", "key.fill", "key.slash", "arrow.clockwise", "plus", "checkmark", "exclamationmark.triangle"] {
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
    }
}
