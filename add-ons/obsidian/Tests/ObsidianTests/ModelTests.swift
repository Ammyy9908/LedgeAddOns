import Foundation
import LedgeKit
import Testing
@testable import ObsidianCore

/// A model on a made-up vault, driven the way Ledge does.
private final class Bench {
    let sample: SampleVault
    var model: ObsidianModel
    let list: URL

    init(whole: Bool = false) throws {
        sample = try SampleVault()
        list = sample.vault.root.appendingPathComponent(".obsidian/list.json")
        try JSONSerialization.data(withJSONObject: ["vaults": [sample.vault.id: ["path": sample.vault.root.path, "ts": 1]]]).write(to: list)
        model = ObsidianModel(list: list)
        model.saved.wholeVault = whole
        model.refresh()
    }

    var screen: PageScreen { get throws { let page = model.page(); try page.validate(); try model.settingsPage().validate()
        #expect(page.screen.actions.count <= (page.screen.back ? 3 : 2))
        return page.screen } }
    @discardableResult func press(_ control: String, _ item: String? = nil, now: Date = Date()) -> Effect? {
        model.handle(SurfaceEvent(surface: Surface.notchPage, control: control, action: .pressed, item: item), now: now)
    }
    func type(_ text: String, on screen: String, done: Bool = false) {
        _ = model.handle(SurfaceEvent(surface: Surface.notchPage, control: "body", action: done ? .ended(text) : .edited(text), screen: screen))
    }
    func read(_ path: String) throws -> String? { try sample.vault.read(path) }
    var files: [String] { get throws { try sample.vault.notes().map(\.path).sorted() } }
}

@Test func aNewNoteIsNamedByItsFirstLineOnceWritten() throws {
    let bench = try Bench()
    bench.press("new")
    let screen = try bench.screen.id
    bench.type(" ", on: screen)
    #expect(try bench.files.isEmpty)
    bench.type("Buy mi", on: screen)
    #expect(try bench.files == ["Ledge/Buy mi.md"])
    bench.type("Buy milk\nand eggs", on: screen)
    bench.type("Buy milk\nand eggs", on: screen, done: true)
    #expect(try bench.files == ["Ledge/Buy milk.md"])
    #expect(try bench.screen.id == screen)
    bench.type("Buy bread", on: screen, done: true)
    #expect(try bench.files == ["Ledge/Buy milk.md"])
    #expect(try bench.read("Ledge/Buy milk.md") == "Buy bread")
}

@Test func typingOverAChangeFromObsidianKeepsBoth() throws {
    let bench = try Bench()
    try bench.sample.write("---\na: b\n---\none", "Ledge/Idea.md")
    bench.model.refresh()
    bench.press("notes", "Ledge/Idea.md")
    let screen = try bench.screen.id
    bench.type("two", on: screen)
    #expect(try bench.read("Ledge/Idea.md") == "---\na: b\n---\ntwo")
    try bench.sample.write("theirs", "Ledge/Idea.md")
    bench.type("mine", on: screen)
    bench.type("mine, more", on: screen, done: true)
    #expect(try bench.read("Ledge/Idea.md") == "theirs")
    #expect(try bench.read("Ledge/Idea (Ledge copy).md") == "---\na: b\n---\nmine, more")
    #expect(try bench.files.count == 2)
}

@Test func aChangeFromObsidianShowsAndLateWordsAreKept() throws {
    let bench = try Bench()
    try bench.sample.write("one", "Ledge/Idea.md")
    bench.model.refresh()
    bench.press("notes", "Ledge/Idea.md")
    let old = try bench.screen.id
    try bench.sample.write("theirs", "Ledge/Idea.md")
    bench.model.refresh()
    let new = try bench.screen.id
    #expect(new != old)
    #expect(bench.model.sheet?.text == "theirs")
    // The replaced editor lets go: unchanged text is nothing to save, changed text becomes a copy.
    bench.type("one", on: old, done: true)
    #expect(try bench.files == ["Ledge/Idea.md"])
    bench.type("one and a bit", on: old, done: true)
    #expect(try bench.read("Ledge/Idea.md") == "theirs")
    #expect(try bench.read("Ledge/Idea (Ledge copy).md") == "one and a bit")
}

@Test func aNoteDeletedInObsidianGoesFromThePage() throws {
    let bench = try Bench()
    try bench.sample.write("one", "Ledge/Idea.md")
    bench.model.refresh()
    bench.press("notes", "Ledge/Idea.md")
    try FileManager.default.removeItem(at: bench.sample.vault.root.appendingPathComponent("Ledge/Idea.md"))
    bench.model.refresh()
    #expect(try bench.screen.id == "list")
    #expect(try bench.files.isEmpty)
}

@Test func wordsThatCannotBeSavedStayOnScreen() throws {
    let bench = try Bench()
    bench.press("new")
    let screen = try bench.screen.id, root = bench.sample.vault.root.path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root)
    bench.type("Keep me", on: screen, done: true)
    bench.press(PageScreen.backControl)
    #expect(try bench.screen.caption == "Couldn't save this note")
    #expect(bench.model.sheet?.text == "Keep me")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root)
    bench.type("Keep me", on: screen, done: true)
    bench.press(PageScreen.backControl)
    #expect(try bench.screen.id == "list")
    #expect(try bench.files == ["Ledge/Keep me.md"])
}

@Test func todayOpensTheDailyNoteAndMakesItOnlyWhenWritten() throws {
    let bench = try Bench(), now = Date(), path = try #require(Daily(in: bench.sample.vault).path(on: now))
    bench.press("today", now: now)
    #expect(try bench.files.isEmpty)
    bench.type("Lunch with Sam", on: try bench.screen.id, done: true)
    #expect(try bench.files == [path])
    bench.press(PageScreen.backControl)
    bench.press("today", now: now)
    #expect(bench.model.sheet?.text == "Lunch with Sam")
    #expect(bench.press("obsidian") == .open(try #require(bench.sample.vault.link(to: path))))
}

@Test func onlyTheLedgeFolderShowsUntilAskedForMore() throws {
    let bench = try Bench()
    try bench.sample.write("a", "Private.md")
    try bench.sample.write("b", "Ledge/Mine.md")
    bench.model.refresh()
    #expect(bench.model.notes.map(\.path) == ["Ledge/Mine.md"])
    bench.press("notes", "Private.md")
    #expect(try bench.screen.id == "list")
    #expect(throws: AddOnError.self) { try bench.model.run(ToolCall(tool: "read_note", arguments: ["path": .string("Private.md")])) }
    _ = bench.model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "whole", action: .toggled(true)))
    bench.model.refresh()
    #expect(bench.model.notes.count == 2)
    #expect(try bench.model.run(ToolCall(tool: "read_note", arguments: ["path": .string("Private.md")])) == .text("a"))
}

@Test func longAndUnreadableNotesAreLeftToObsidian() throws {
    let bench = try Bench()
    try bench.sample.write(String(repeating: "a", count: 50_001), "Ledge/Long.md")
    try Data([0xFF, 0xFE, 0xFF]).write(to: bench.sample.vault.root.appendingPathComponent("Ledge/Odd.md"))
    bench.model.refresh()
    for path in ["Ledge/Long.md", "Ledge/Odd.md"] {
        bench.press("notes", path)
        #expect(bench.model.sheet?.closed != nil)
        bench.type("oops", on: try bench.screen.id, done: true)
        bench.model.refresh()
        _ = try bench.screen
        bench.press(PageScreen.backControl)
    }
    #expect(try bench.read("Ledge/Long.md")?.count == 50_001)
    #expect(try bench.files.count == 2)
}

@Test func toolsFindAddAndEditOnePassage() throws {
    let bench = try Bench()
    let added = try bench.model.run(ToolCall(tool: "add_note", arguments: ["title": .string("../Trip: Goa"), "text": .string("Pack sun cream. Pack a hat.")]))
    #expect(added == .json(.object(["path": .string("Ledge/Trip Goa.md")])) || added == .json(.object(["path": .string("Ledge/..Trip Goa.md")])))
    let path = try #require(try bench.files.first)
    guard case .json(.array(let found)) = try bench.model.run(ToolCall(tool: "search_notes", arguments: ["query": .string("goa HAT")])) else { Issue.record("no list"); return }
    #expect(found.count == 1)
    func edit(_ find: String) throws -> ToolResult {
        try bench.model.run(ToolCall(tool: "edit_note", arguments: ["path": .string(path), "find": .string(find), "replacement": .string("Pack two hats")]))
    }
    #expect(throws: AddOnError.self) { try edit("Pack") }
    #expect(throws: AddOnError.self) { try edit("missing") }
    #expect(throws: AddOnError.self) { try edit("") }
    _ = try edit("Pack a hat")
    #expect(try bench.read(path) == "Pack sun cream. Pack two hats.")
}

@Test func withoutAVaultThePageSaysWhatToDo() throws {
    var model = ObsidianModel(list: URL(fileURLWithPath: "/nowhere.json"))
    model.refresh()
    try model.page().validate()
    try model.settingsPage().validate()
    #expect(model.page().screen.id == "setup")
    let bench = try Bench()
    bench.model.saved.vault = "gone"
    #expect(try bench.screen.id == "setup")
    #expect(bench.press("settings") == .openSettings)
}

// MARK: Widget, shortcuts and the lock screen

private func press(_ surface: String, _ control: String) -> SurfaceEvent { SurfaceEvent(surface: surface, control: control, action: .pressed) }

@Test func theWidgetOpensItsNotes() throws {
    let bench = try Bench()
    try bench.model.widget().validate()
    for name in ["One", "Two", "Three", "Four", String(repeating: "Long ", count: 30)] { try bench.sample.write("text", "Ledge/\(name).md") }
    bench.model.refresh()
    let widget = bench.model.widget()
    try widget.validate()
    let path = bench.model.notes[0].path
    #expect(String(decoding: try JSONEncoder().encode(widget), as: UTF8.self).contains("open:"))
    #expect(bench.model.handle(press(Surface.widget, "open:" + path)) == .showPage)
    #expect(bench.model.sheet?.path == path)
    let number = bench.model.sheet?.number
    #expect(bench.model.handle(press(Surface.widget, "open:" + path)) == .showPage)
    #expect(bench.model.sheet?.number == number)
    #expect(bench.model.handle(press(Surface.widget, "open:../x.md")) == .showPage)
    #expect(bench.model.sheet?.number == number)
}

@Test func aShortcutNeverDropsWordsThatAreNotSaved() throws {
    let bench = try Bench()
    #expect(bench.model.handle(press(Surface.shortcut, "new")) == .showPage)
    let screen = try bench.screen.id, root = bench.sample.vault.root.path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root)
    bench.type("Keep me", on: screen)
    #expect(bench.model.handle(press(Surface.shortcut, "today")) == .showPage)
    bench.model.refresh()
    #expect(try bench.screen.id == screen)
    #expect(try bench.screen.caption == "Couldn't save this note")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root)
    try AddOnShortcut.validate(ObsidianModel.shortcuts)
}

@Test func theLockScreenShowsNothingUntilAsked() throws {
    let bench = try Bench()
    try bench.sample.write("a", "Ledge/\(String(repeating: "n", count: 60)).md")
    bench.model.refresh()
    #expect(bench.model.lockScreenRow() == nil)
    _ = bench.model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "lock", action: .toggled(true)))
    let row = try #require(bench.model.lockScreenRow())
    try row.validate()
    #expect(row.value == "1 note")
    #expect(try JSONDecoder().decode(Saved.self, from: Data(#"{"vault":"a","wholeVault":true}"#.utf8)).wholeVault)
}

@Test func aNoteSaysWhenItWasEditedAndCopies() throws {
    let bench = try Bench()
    try bench.sample.write("# Plan\nWords", "Ledge/Plan.md")
    try bench.sample.write("Just words", "Ledge/Other.md")
    bench.model.refresh()
    _ = bench.model.handle(press(Surface.widget, "open:Ledge/Plan.md"))
    #expect(try bench.screen.caption?.hasPrefix("Edited ") == true)
    let copy = SurfaceEvent(surface: Surface.notchPage, control: "copy", action: .pressed, screen: try bench.screen.id)
    #expect(bench.model.handle(copy) == .copy("# Plan\nWords"))
    #expect(try bench.screen.caption == "Copied")
    _ = bench.model.handle(press(Surface.widget, "open:Ledge/Other.md"))
    #expect(try bench.screen.caption?.hasPrefix("Other · ") == true)
}
