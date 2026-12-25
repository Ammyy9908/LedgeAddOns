import Foundation
import Testing
@testable import ObsidianCore

/// A made-up vault in a temporary folder, gone when the test ends.
final class SampleVault {
    let vault: Vault
    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vault-\(UUID().uuidString)")
        vault = Vault(id: "a1b2c3d4e5f60718", root: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".obsidian"), withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: vault.root) }

    func write(_ text: String, _ path: String) throws {
        let file = vault.root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
}

// MARK: Nothing lost

@Test func aNoteChangedInObsidianIsNeverWrittenOver() throws {
    let sample = try SampleVault(), vault = sample.vault
    try sample.write("one", "Idea.md")
    try vault.save("two", at: "Idea.md", over: "one")
    #expect(try vault.read("Idea.md") == "two")
    try sample.write("from Obsidian", "Idea.md")
    #expect(throws: VaultError.changed) { try vault.save("three", at: "Idea.md", over: "two") }
    #expect(try vault.read("Idea.md") == "from Obsidian")
    try FileManager.default.removeItem(at: vault.root.appendingPathComponent("Idea.md"))
    #expect(throws: VaultError.changed) { try vault.save("three", at: "Idea.md", over: "from Obsidian") }
    #expect(try vault.read("Idea.md") == nil)
}

@Test func aNewNoteNeverTakesAnothersPlace() throws {
    let sample = try SampleVault(), vault = sample.vault
    #expect(vault.free("Idea", in: "Ledge") == "Ledge/Idea.md")
    try vault.create("one", at: "Ledge/Idea.md")
    #expect(vault.free("Idea", in: "Ledge") == "Ledge/Idea 2.md")
    #expect(throws: (any Error).self) { try vault.create("two", at: "Ledge/Idea.md") }
    try vault.create("other", at: "Other.md")
    #expect(throws: (any Error).self) { try vault.rename("Other.md", to: "Ledge/Idea.md") }
    #expect(try vault.read("Ledge/Idea.md") == "one")
}

@Test func savingKeepsTheCreatedDate() throws {
    let sample = try SampleVault(), file = sample.vault.root.appendingPathComponent("Idea.md")
    try sample.write("one", "Idea.md")
    let made = Date(timeIntervalSince1970: 1_600_000_000)
    try FileManager.default.setAttributes([.creationDate: made], ofItemAtPath: file.path)
    try sample.vault.save("two", at: "Idea.md", over: "one")
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.creationDate] as? Date == made)
}

@Test func onlyNotesInsideTheVaultCanBeReached() throws {
    let sample = try SampleVault(), vault = sample.vault
    for path in ["../out.md", "a/../../out.md", "/etc/hosts.md", ".obsidian/app.md", "Notes/.trash/x.md", "app.json", "", "a//b.md"] {
        #expect(throws: VaultError.outside, "\(path)") { try vault.file(path) }
    }
    let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: outside) }
    try Data("secret".utf8).write(to: outside.appendingPathComponent("x.md"))
    try FileManager.default.createSymbolicLink(at: vault.root.appendingPathComponent("Linked"), withDestinationURL: outside)
    try FileManager.default.createSymbolicLink(at: vault.root.appendingPathComponent("x.md"), withDestinationURL: outside.appendingPathComponent("x.md"))
    #expect(throws: VaultError.outside) { try vault.read("Linked/x.md") }
    #expect(throws: VaultError.outside) { try vault.create("new", at: "Linked/deep/new.md") }
    #expect(throws: VaultError.outside) { try vault.read("x.md") }
    #expect(try vault.notes().isEmpty)
}

// MARK: Finding

@Test func vaultsComeFromObsidiansListLastOpenedFirst() throws {
    let list = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: list) }
    try Data(#"{"vaults":{"aa":{"path":"/v/Old","ts":1},"bb":{"path":"/v/My Notes","ts":2,"open":true}},"cli":true}"#.utf8).write(to: list)
    #expect(Vault.known(in: list).map(\.name) == ["My Notes", "Old"])
    try Data("{}".utf8).write(to: list)
    #expect(Vault.known(in: list).isEmpty)
    #expect(Vault.known(in: list.appendingPathExtension("none")).isEmpty)
}

@Test func linksOpenTheRightNote() {
    let vault = Vault(id: "bb", root: URL(fileURLWithPath: "/v/My Notes"))
    #expect(vault.link()?.absoluteString == "obsidian://open?vault=bb")
    #expect(vault.link(to: "Work/Q&A + més.md")?.absoluteString == "obsidian://open?vault=bb&file=Work%2FQ%26A%20%2B%20m%C3%A9s.md")
}

@Test func notesAreListedNewestFirstWithoutHiddenFolders() throws {
    let sample = try SampleVault()
    try sample.write("# Old\n\nFirst **words** of [[Plan|the plan]]", "Work/Old.md")
    try sample.write("new", "New.MD")
    try sample.write("x", ".trash/Gone.md")
    try sample.write("x", ".obsidian/x.md")
    try sample.write("x", "Board.canvas")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -500)], ofItemAtPath: sample.vault.root.appendingPathComponent("Work/Old.md").path)
    let notes = try sample.vault.notes()
    #expect(notes.map(\.path) == ["New.MD", "Work/Old.md"])
    #expect(notes.map(\.title) == ["New", "Old"])
    #expect(try sample.vault.notes(in: "Work").map(\.path) == ["Work/Old.md"])
    #expect(try sample.vault.notes(in: "None").isEmpty)
    #expect(sample.vault.preview(of: notes[1]) == "First words of the plan")
}

@Test func propertiesStayApartFromTheNote() {
    let text = "---\ntags: [a]\n---\nHello\n---\nmore"
    #expect(Markdown.split(text).properties == "---\ntags: [a]\n---\n")
    #expect(Markdown.split(text).body == "Hello\n---\nmore")
    #expect(Markdown.split("---\nnot closed").body == "---\nnot closed")
    #expect(Markdown.split("---\n---\nHi").body == "Hi")
    #expect(Markdown.split("---\r\na: b\r\n---\r\nHi").body == "Hi")
    #expect(Markdown.preview(text, title: "x") == "Hello")
}

@Test func fileNamesAreOnesObsidianTakes() {
    #expect(Markdown.fileName("\n# Q3: plan / [[Budget]] #1?\nmore") == "Q3 plan Budget 1")
    #expect(Markdown.fileName("- [ ] Buy milk") == "Buy milk")
    #expect(Markdown.fileName("...") == "Untitled")
    #expect(Markdown.fileName("") == "Untitled")
    #expect(Markdown.fileName(String(repeating: "a", count: 300)).count == 60)
}

// MARK: Daily notes

@Test func theDailyNoteIsTheOneObsidianWouldOpen() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9, minute: 5)))
    let sample = try SampleVault(), vault = sample.vault
    #expect(Daily(in: vault).path(on: day, calendar: calendar) == "2026-12-25.md")
    try sample.write(#"{"folder":"/Journal/","format":"YYYY/MM-MMMM/dddd, Do [of] MMM","template":"Templates/Day"}"#, ".obsidian/daily-notes.json")
    try sample.write("# {{title}}\n{{date}} {{time}} {{date:ddd D}} {{ other }}", "Templates/Day.md")
    let daily = Daily(in: vault)
    #expect(daily.path(on: day, calendar: calendar) == "Journal/2026/12-December/Friday, 25th of Dec.md")
    #expect(daily.start(in: vault, title: "Today", on: day, calendar: calendar) == "# Today\n2026-12-25 09:05 Fri 25 {{ other }}")
    #expect(Daily.write(day, as: "GGGG-[W]WW", calendar: calendar) == "2026-W52")
    #expect(Daily.write(day, as: "YYYY e", calendar: calendar) == nil)
}
