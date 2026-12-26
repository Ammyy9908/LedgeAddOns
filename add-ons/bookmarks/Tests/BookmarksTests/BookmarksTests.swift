import AppKit
import Foundation
import LedgeKit
import Testing
@testable import BookmarksCore

private func url(_ text: String) -> URL { URL(string: text)! }

@Suite struct LinkTests {
    @Test(arguments: [
        ("https://swift.org/a?utm_source=x&id=3&fbclid=q", "https://swift.org/a?id=3"),
        ("https://swift.org/?UTM_Medium=x#top", "https://swift.org/#top"),
        ("https://github.com/a/b/blob/main/f?ref=dev&q=a%2Bb", "https://github.com/a/b/blob/main/f?ref=dev&q=a%2Bb"),
        ("https://x.com/a?q=a%2Bb+c&gclid=1", "https://x.com/a?q=a%2Bb+c"),
    ])
    func trackingGoesAndTheRestStays(from: String, to: String) { #expect(Links.clean(url(from)).absoluteString == to) }

    @Test func onlyWebAddressesAreLinks() {
        #expect(Links.read(" figma.com/community \n")?.absoluteString == "https://figma.com/community")
        #expect(Links.read("http://localhost:3000")?.port == 3000)
        for text in ["", "hello", "hello world.com", "file:///etc/passwd", "javascript:alert(1)", "sam@example.com", "ftp://a.com", "https://"] {
            #expect(Links.read(text) == nil, "\(text)")
        }
    }

    @Test func namesAreShort() {
        #expect(Links.name(for: url("https://www.figma.com/x")) == "Figma")
        #expect(Links.name(for: url("https://news.bbc.co.uk")) == "Bbc")
        #expect(Links.name(for: url("http://192.168.1.4/")) == "192.168.1.4")
        #expect(Links.name(from: "Figma: The Collaborative  Tool", for: url("https://figma.com/")) == "Figma")
        #expect(Links.name(from: "Swift.org - Welcome", for: url("https://swift.org")) == "Swift.org")
        #expect(Links.name(from: "Part 1 - Start", for: url("https://swift.org/a")) == "Part 1 - Start")
        #expect(Links.name(from: "  ", for: url("https://swift.org/a")) == nil)
    }
}

@Suite struct LibraryTests {
    @Test func theSameAddressIsSavedOnce() {
        var library = Library()
        var added: [Bool] = []
        for link in ["https://www.swift.org/", "http://swift.org", "https://swift.org/?a=1", "https://swift.org:8080/"] {
            added.append(library.add(Bookmark(url: url(link), name: "Swift")))
        }
        #expect(added == [true, false, true, true])
    }

    @Test func searchLooksInNamesAddressesAndFolders() {
        var library = Library()
        _ = library.add(Bookmark(url: url("https://swift.org/docs"), name: "The Language", folder: "Dev"))
        _ = library.add(Bookmark(url: url("https://figma.com"), name: "Café Figma"))
        #expect(library.search("lang dev").count == 1)
        #expect(library.search("cafe").first?.name == "Café Figma")
        #expect(library.search("swift.org/d").count == 1 && library.search("zebra").isEmpty)
    }

    @Test func aBrokenFileIsNeverTakenForAnEmptyLibrary() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bookmarks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(folder: folder)
        #expect(try store.load() == Library())
        var library = Library()
        _ = library.add(Bookmark(url: url("https://swift.org"), name: "Swift"))
        try store.save(library)
        #expect(try store.load() == library)
        try Data("{".utf8).write(to: store.file)
        #expect(throws: (any Error).self) { try store.load() }
        var model = BookmarksModel()
        model.isLocked = true
        let result1 = model.save([(url("https://swift.org"), nil)])
        #expect(result1.isEmpty && model.library.bookmarks.isEmpty)
    }

    @Test func aSiteWithNoIconIsAskedAgainAfterAWeek() throws {
        let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent("bookmarks-\(UUID().uuidString)"))
        #expect(store.readIcon("../../x") == nil)
        try store.saveIcon(Data(), for: "../../x")
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.icons.path) == [".._.._x.png"])
        #expect(store.readIcon("../../x") == Data())
        #expect(store.readIcon("../../x", now: Date().addingTimeInterval(8 * 86_400)) == nil)
    }
}

@Suite struct BrowserFileTests {
    private let file = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <H1>Bookmarks</H1>
        <DL><p>
            <DT><H3 ADD_DATE="1" PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>
            <DL><p>
                <DT><A HREF="https://swift.org/?utm_source=x" ADD_DATE="1700000000" ICON="data:image/png;base64,AA>A">Swift &amp; friends</A>
                <DT><H3>Design</H3>
                <DL><p>
                    <DT><A HREF="https://figma.com/?a=1&amp;b=2">Figma</A>
                    <DT><A HREF="javascript:void(0)">Bookmarklet</A>
                </DL><p>
                <DT><A HREF="https://github.com"></A>
            </DL><p>
        </DL><p>
        """

    @Test func readsABrowsersFile() {
        let marks = BrowserFile.read(file)
        #expect(marks.map(\.name) == ["Swift & friends", "Figma", "Github"])
        #expect(marks.map(\.folder) == [nil, "Design", nil])
        #expect(marks.map(\.url.absoluteString) == ["https://swift.org/", "https://figma.com/?a=1&b=2", "https://github.com"])
        #expect(marks[0].added == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func whatItWritesItReadsBack() {
        var model = BookmarksModel()
        model.add(BrowserFile.read(file))
        #expect(model.library.folders == ["Design"])
        let again = BrowserFile.read(BrowserFile.write(model.library))
        #expect(Set(again.map(\.url)) == Set(model.library.bookmarks.map(\.url)))
        #expect(again.first { $0.name == "Figma" }?.folder == "Design" && again.contains { $0.name == "Swift & friends" })
    }

    @Test func aBigFileIsReadQuickly() {
        let line = "<DT><A HREF=\"https://example.com/PAGE\" ICON=\"data:image/png;base64,\(String(repeating: "A", count: 1500))\">Page</A>\n"
        let html = "<DL><p>" + (0..<3000).map { line.replacingOccurrences(of: "PAGE", with: "\($0)") }.joined() + "</DL>"
        let start = Date()
        var model = BookmarksModel()
        model.add(BrowserFile.read(html))
        #expect(model.library.bookmarks.count == 3000)
        #expect(Date().timeIntervalSince(start) < 20)
    }
}

@Suite struct SitePageTests {
    @Test func namesAndIconsComeFromThePage() {
        let page = SitePage(html: """
            <title>Figma: The Tool</title><meta property="og:site_name" content="Figma"><link rel="icon" type="image/svg+xml" href="/a.svg">
            <link rel="icon" sizes="16x16" href="/16.png"><link href=/32.png rel="shortcut icon" sizes="32x32"><link rel='apple-touch-icon' href='https://cdn.x.com/t.png?a=1&amp;b=2'>
            <link rel="icon" href="file:///etc/passwd">
            """, at: url("https://figma.com/"))
        #expect(page.name == "Figma")
        #expect(page.icons.map(\.absoluteString) == ["https://cdn.x.com/t.png?a=1&b=2", "https://figma.com/32.png", "https://figma.com/16.png",
                                                      "https://figma.com/apple-touch-icon.png", "https://figma.com/favicon.ico"])
        #expect(SitePage(html: "<title>How &#8217;to</title>", at: url("https://a.com/b")).name == "How ’to")
    }

    @Test func picturesAreMadeSmallAndOthersRefused() throws {
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in NSColor.red.setFill(); rect.fill(); return true }
        let tiff = try #require(image.tiffRepresentation)
        let icon = try #require(SitePage.tileIcon(tiff, limit: Surface.maximumTileImageBytes))
        #expect(NSBitmapImageRep(data: icon)?.pixelsWide == 44)
        // A black dot on nothing gets a white plate; a red one doesn't need it.
        for (color, isPlated) in [(NSColor.black, true), (.red, false)] {
            let dot = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in color.setFill(); NSBezierPath(ovalIn: rect).fill(); return true }
            let tiff = try #require(dot.tiffRepresentation)
            let made = try #require(SitePage.tileIcon(tiff, limit: 6144).flatMap(NSBitmapImageRep.init(data:)))
            #expect((made.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) == (isPlated ? 1 : 0))
        }
        #expect(SitePage.tileIcon(Data("<html>".utf8), limit: 6144) == nil)
    }
}

@Suite struct ModelTests {
    private func press(_ control: String, _ item: String? = nil) -> SurfaceEvent {
        SurfaceEvent(surface: Surface.notchPage, control: control, action: .pressed, screen: "x", item: item)
    }
    private func type(_ control: String, _ text: String) -> SurfaceEvent {
        SurfaceEvent(surface: Surface.notchPage, control: control, action: .edited(text), screen: "x")
    }
    private func tiles(_ model: BookmarksModel) -> [String] { model.page().screen.content.tiles.map(\.title) }

    private func filled() -> BookmarksModel {
        var model = BookmarksModel()
        _ = model.save([(url("https://swift.org/?utm_source=x"), "Swift.org - Welcome"), (url("https://figma.com"), nil)])
        _ = model.handle(press("done"))
        return model
    }

    @Test func aDroppedLinkIsSavedCleanAndCanBeUndone() throws {
        var model = BookmarksModel()
        let result2 = model.save([(url("https://swift.org/?utm_source=x"), "Swift.org - Welcome")])
        #expect(result2.isEmpty)
        #expect(model.library.bookmarks.map(\.url.absoluteString) == ["https://swift.org/"])
        #expect(model.library.bookmarks[0].name == "Swift.org")
        #expect(model.page().screen.id == "saved")
        try model.page().validate()
        _ = model.handle(press("undo"))
        #expect(model.library.bookmarks.isEmpty && model.page().screen.id == "library")
    }

    @Test func savingItAgainNeverOffersToUndoTheFirst() {
        var model = filled()
        let result3 = model.save([(url("https://www.swift.org"), nil)])
        #expect(result3.isEmpty)
        #expect(model.screen == .here(model.library.bookmarks[0].id))
        _ = model.handle(press("undo"))
        #expect(model.library.bookmarks.count == 2)
        _ = model.save([(url("https://swift.org"), nil), (url("https://new.com"), nil)])
        _ = model.handle(press("undo"))
        #expect(model.library.bookmarks.map(\.name) == ["Swift.org", "Figma"])
    }

    @Test func thePageNamesALinkUnlessThePersonDid() {
        var model = BookmarksModel()
        let ids = model.save([(url("https://github.com"), nil)])
        #expect(ids.count == 1)
        model.name(ids[0], "GitHub")
        #expect(model.library.bookmarks[0].name == "GitHub")
        _ = model.handle(press("rename", ids[0]))
        _ = model.handle(type("field", "Work"))
        _ = model.handle(press("field"))
        model.name(ids[0], "Late")
        #expect(model.library.bookmarks[0].name == "Work")
    }

    @Test func typingALinkSavesItAndAWordDoesnt() throws {
        var model = BookmarksModel()
        _ = model.handle(press("add"))
        _ = model.handle(type("field", "hello"))
        let result4 = model.handle(press("field"))
        #expect(result4.unnamed.isEmpty)
        #expect(model.page().screen.caption == "That isn't a link")
        _ = model.handle(type("field", "figma.com"))
        #expect(model.page().screen.caption == nil)
        let result5 = model.handle(press("save"))
        #expect(result5.unnamed.count == 1)
        let result6 = model.handle(press("paste"))
        #expect(result6.effect == .paste)
        let result7 = model.paste("not a link")
        let result8 = model.paste(nil)
        #expect(result7.isEmpty && result8.isEmpty)
        #expect(model.library.bookmarks.count == 1)
    }

    @Test func foldersHoldBookmarksAndGoWithoutThem() throws {
        var model = filled()
        let id = model.library.bookmarks[0].id
        _ = model.handle(press("move", id))
        _ = model.handle(press("new-folder"))
        _ = model.handle(type("field", "  Dev  "))
        _ = model.handle(press("field"))
        #expect(model.library[id]?.folder == "Dev" && model.library.folders == ["Dev"])
        _ = model.handle(press("shelf:Dev"))
        #expect(tiles(model) == ["Swift.org"])
        _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "remove:Dev", action: .pressed))
        #expect(model.library[id]?.folder == nil && tiles(model).count == 2)
        try model.page().validate()
    }

    @Test func pinSearchCopyOpenAndDelete() throws {
        var model = filled()
        let swift = model.library.bookmarks[0].id
        _ = model.handle(press("pin", swift))
        _ = model.handle(press("pinned"))
        #expect(tiles(model) == ["Swift.org"])
        _ = model.handle(press("search"))
        _ = model.handle(type("find", "fig"))
        #expect(tiles(model) == ["Figma"])
        _ = model.handle(press("search"))
        _ = model.handle(press("all"))
        let result9 = model.handle(press("copy", swift))
        #expect(result9.effect == .copy("https://swift.org/"))
        let result10 = model.handle(press("open", swift))
        #expect(result10.effect == .open(url("https://swift.org/")))
        let result11 = model.handle(press("open", "gone"))
        #expect(result11.effect == nil)
        _ = model.handle(press("delete", swift))
        #expect(tiles(model) == ["Figma"])
        try model.page().validate()
        _ = model.handle(press("undo-delete"))
        #expect(tiles(model) == ["Swift.org", "Figma"])
    }

    @Test func everyScreenIsOneLedgeTakes() throws {
        var model = BookmarksModel()
        try model.page().validate()
        for number in 0..<Library.maximumFolders { _ = model.library.folder(named: "Folder with a name \(number)") }
        model.add((0..<150).map { Bookmark(url: url("https://site\($0).com/a"), name: String(repeating: "n", count: 60), folder: "Folder with a name 1") })
        try model.page().validate()
        try model.settingsPage().validate()
        let id = model.library.bookmarks[0].id
        for steps in [["done"], ["search"], ["search", "add"], ["back", "folders"], ["new-folder"], ["back"]] {
            for step in steps { _ = model.handle(press(step)) }
            try model.page().validate()
        }
        for action in ["move", "rename", "delete", "copy"] {
            _ = model.handle(press(action, id))
            try model.page().validate()
            _ = model.handle(press("back"))
        }
        _ = model.save([(url("https://new.com"), nil)])
        try model.page().validate()
        model.isLocked = true
        try model.page().validate()
    }

    @Test func theWidgetShowsPinnedOnesAndOpensThem() throws {
        var model = BookmarksModel()
        func buttons() -> [String] {
            guard case .vstack(_, let lines) = model.widget().content else { return [] }
            return lines.flatMap { line -> [String] in
                guard case .hstack(_, let parts) = line else { return [] }
                return parts.compactMap { if case .button(let id, _, _) = $0 { id } else { nil } }
            }
        }
        #expect(buttons().isEmpty)
        model = filled()
        let ids = model.library.bookmarks.map(\.id)
        #expect(buttons() == ids.map { "open:" + $0 })
        _ = model.handle(press("pin", ids[1]))
        _ = model.handle(press("add"))
        let page = model.page()
        #expect(buttons() == ["open:" + ids[1]])
        #expect(model.handle(SurfaceEvent(surface: Surface.widget, widget: "bookmarks", control: "open:" + ids[1], action: .pressed)).effect == .open(model.library.bookmarks[1].url))
        #expect(model.handle(SurfaceEvent(surface: Surface.widget, widget: "bookmarks", control: "open:gone", action: .pressed)).effect == nil)
        // What was being typed on the page is still there.
        #expect(model.page() == page)
    }

    @Test func anyNumberOfFoldersCanBeChosen() throws {
        var model = filled()
        let id = model.library.bookmarks[0].id
        for number in 0...9 {
            _ = model.handle(press("move", id))
            try model.page().validate()
            _ = model.handle(press("back"))
            _ = model.library.folder(named: "F\(number)")
        }
        _ = model.handle(press("move", id))
        _ = model.handle(press("into", "F9"))
        #expect(model.library[id]?.folder == "F9")
    }

    @Test func noIconsAreAskedForWhenTurnedOff() {
        var model = filled()
        #expect(model.hostsWithoutIcons == ["swift.org", "figma.com"])
        _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "icons", action: .toggled(false)))
        #expect(model.hostsWithoutIcons.isEmpty)
    }
}
