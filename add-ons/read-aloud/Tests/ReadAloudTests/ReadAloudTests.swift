import AppKit
import LedgeKit
import XCTest
@testable import ReadAloudCore

final class ExtractTests: XCTestCase {
    func testLinesAPageBrokeAreJoinedAndParagraphsArent() {
        let text = "Minutes\n\nThe council voted on Tuesday to keep the old\nbridge open, and nobody was sur-\nprised. It is narrow.\n\n- Milk\n- Eggs"
        XCTAssertEqual(Extract.sentences(text), ["Minutes", "The council voted on Tuesday to keep the old bridge open, and nobody was surprised.", "It is narrow.", "Milk", "Eggs"])
        // A heading straight above its paragraph, with no gap.
        XCTAssertEqual(Extract.sentences("Results\nThe bridge stays open for another ten years or so,\nsaid the council.").first, "Results")
    }

    func testNoSentenceIsTooLongForLedge() {
        for text in [String(repeating: "word ", count: 600), String(repeating: "a", count: 2_000), String(repeating: "one, two; ", count: 200), String(repeating: "字", count: 900)] {
            let parts = Extract.sentences(text)
            XCTAssertTrue(parts.allSatisfy { !$0.isEmpty && $0.count <= Extract.longest })
            XCTAssertEqual(parts.joined().filter { $0 != " " }, text.filter { $0 != " " })
        }
        XCTAssertEqual(Extract.sentences("— — —\n\n***\n\n  "), [])
    }

    func testMarkdownLosesItsMarks() {
        let text = "---\ntitle: x\n---\n# Heading\nSome **bold** and _odd_ `code` in [a link](https://a.b/c).\n\n![pic](x.png)\n\n```\nlet x = 1\n```\n- one item\n- two items\n\n2 * 3 * 4 is snake_case_name."
        XCTAssertEqual(Extract.sentences(Extract.markdown(text)),
                       ["Heading", "Some bold and _odd_ code in a link.", "one item", "two items", "2 * 3 * 4 is snake_case_name."])
    }

    private let html = """
    <html><head><title>Bridge &amp; Co &#8211; News</title><style>p{}</style></head><body><nav><ul><li>Home</li><li>Sport</li></ul></nav>
    <main><article><h1>The <em>old</em> bridge</h1><p>The council&rsquo;s vote was close.<sup>[1]</sup> It took all night &#x2014; and a
    morning &amp;amp; more.</p><script>var p = "<p>no</p>"</script><ul><li>First point, which has a few words in it</li><li><a href="/x">Related story</a></li></ul>
    <p>\(String(repeating: "More words here. ", count: 20))</p></article><article><p>Card</p></article></main><footer><p>© 2026</p></footer></body></html>
    """

    func testAnArticleWithoutItsMenus() throws {
        let page = try Extract.page(Data(html.utf8), type: "text/html", encoding: "utf-8", url: URL(string: "https://example.com/a")!)
        XCTAssertEqual(page.title, "Bridge & Co – News")
        XCTAssertEqual(Array(page.sentences.prefix(4)), ["The old bridge", "The council’s vote was close.", "It took all night — and a morning &amp; more.", "First point, which has a few words in it"])
        XCTAssertFalse(page.sentences.joined().contains { "©".contains($0) } || page.sentences.contains { $0.contains("Home") || $0.contains("Related") || $0.contains("Card") })
    }

    func testAnOldPageWithLineBreaksForParagraphs() throws {
        let long = String(repeating: "More words here, and then some more. ", count: 4)
        let page = try Extract.page(Data("<table><tr><td><a href=x>Home</a></td><td>\(long)<br><br>\(long)</td></tr></table>".utf8),
                                    type: "text/html", encoding: nil, url: URL(string: "https://example.com/a")!)
        XCTAssertEqual(page.title, "example.com")
        XCTAssertEqual(page.sentences.count, 8)
    }

    func testOneWideLineDoesntStopTheRestBeingJoined() {
        let line = "Every line of this page is about as long as this one is and goes on\n"
        let joined = Extract.sentences(String(repeating: line, count: 20) + String(repeating: "x ", count: 100))
        XCTAssertFalse(joined.contains { $0.hasSuffix("goes on") && $0.count < 80 }, "\(joined.prefix(3))")
    }

    func testPagesWithNothingToReadSaySo() {
        for (body, type) in [("<html><body><div id=root></div></body></html>", "text/html"), ("GIF89a", "image/gif")] {
            XCTAssertThrowsError(try Extract.page(Data(body.utf8), type: type, encoding: nil, url: URL(string: "https://example.com")!)) { XCTAssertTrue($0 is ReadingProblem) }
        }
    }

    func testFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let rich = NSAttributedString(string: "One thing.\nAnother thing.")
        for (name, type) in [("a.rtf", NSAttributedString.DocumentType.rtf), ("b.docx", .officeOpenXML), ("c.doc", .docFormat), ("d.odt", .openDocument)] {
            let url = folder.appendingPathComponent(name)
            try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: type]).write(to: url)
            XCTAssertEqual(try Extract.file(url), Reading(title: String(name.prefix(1)), sentences: ["One thing.", "Another thing."]), name)
        }
        let old = folder.appendingPathComponent("old.txt")
        try Data([0x43, 0x61, 0x66, 0xE9, 0x20, 0x6F, 0x70, 0x65, 0x6E, 0x2E]).write(to: old)
        XCTAssertEqual(try Extract.file(old).sentences, ["Café open."])
        for (name, bytes) in [("empty.txt", ""), ("photo.jpg", "x"), ("broken.pdf", "x")] {
            let url = folder.appendingPathComponent(name)
            try Data(bytes.utf8).write(to: url)
            XCTAssertThrowsError(try Extract.file(url)) { XCTAssertTrue($0.localizedDescription.contains(name), $0.localizedDescription) }
        }
    }
}

final class ReaderModelTests: XCTestCase {
    private var model = ReaderModel()
    private let text = ["One.", "Two.", "Three."]

    override func setUp() {
        model = ReaderModel()
        model.status = .init(voices: [.init(id: "en_us_Zoey", name: "Zoey", language: "en-US", isNatural: true), .init(id: "sam", name: "Samantha", language: "en-US", isNatural: false),
                                      .init(id: "anna", name: "Anna", language: "de-DE", isNatural: false)], model: .init(state: .notInstalled, bytes: 173_000_000))
    }

    private func press(_ control: String, item: String? = nil) -> [Effect] { model.handle(.init(surface: Surface.notchPage, control: control, action: .pressed, item: item)) }
    private func add(_ id: String) -> [Effect] { model.add(id, Reading(title: "Title " + id, sentences: text)) }
    private func say(_ id: String, _ state: Speech.Event.State, _ sentence: Int = 0) -> [Effect] { model.heard(.init(id: id, state: state, sentence: sentence)) }
    private func begin(_ id: String = "a") {
        XCTAssertEqual(add(id), [.read(id)])
        XCTAssertEqual(model.speech(for: id, text)?.start, 0)
        XCTAssertEqual(say(id, .speaking), [])
    }
    /// Everything it draws has to be something Ledge accepts.
    private func assertValid(line: UInt = #line) {
        XCTAssertNoThrow(try model.page().validate(), line: line)
        XCTAssertNoThrow(try model.widget().validate(), line: line)
        XCTAssertNoThrow(try model.settingsPage().validate(), line: line)
        XCTAssertNoThrow(try model.shareTarget().validate(), line: line)
        XCTAssertNoThrow(try LiveActivity.validate(model.activities()), line: line)
    }

    func testReadsTheQueueInOrderAndStopsAtTheEnd() {
        begin()
        XCTAssertEqual(add("b"), [])
        XCTAssertEqual(say("a", .speaking, 2), [])
        assertValid()
        XCTAssertEqual(say("a", .finished, 2), [.read("b")])
        XCTAssertTrue(model.saved.items[0].isFinished)
        // A late word about the last one changes nothing.
        XCTAssertEqual(say("a", .stopped, 2), [])
        XCTAssertTrue(model.isStarting)
        _ = model.speech(for: "b", text)
        _ = say("b", .speaking)
        XCTAssertEqual(say("b", .finished, 2), [])
        XCTAssertTrue(model.activities().isEmpty)
        assertValid()
        // Heard ones start over.
        XCTAssertEqual(press("queue", item: "a"), [.read("a")])
        XCTAssertEqual(model.speech(for: "a", text)?.start, 0)
    }

    func testPausesMovesAndResumes() {
        begin()
        XCTAssertEqual(press("toggle"), [.command(.pause)])
        _ = say("a", .paused, 0)
        XCTAssertEqual(press("later"), [.command(.jump(1))])
        XCTAssertEqual(press("toggle"), [.command(.resume)])
        XCTAssertEqual(press("speed:1.5"), [.command(.speed(1.5))])
        XCTAssertEqual(press("speed:9"), [])
        XCTAssertEqual(press("again"), [.command(.jump(0))])
        XCTAssertEqual(press("delete"), [.forget(["a"]), .command(.stop)])
        XCTAssertNil(model.saved.current)
        assertValid()
    }

    func testRemembersItsPlaceAfterARestart() {
        begin()
        _ = say("a", .speaking, 2)
        var later = ReaderModel()
        later.saved = model.saved
        later.load("a", text)
        model = later
        XCTAssertEqual(press("toggle"), [.read("a")])
        XCTAssertEqual(model.speech(for: "a", text)?.start, 2)
    }

    func testStoppingWhileTheVoiceLoads() {
        _ = add("a")
        XCTAssertNotNil(model.speech(for: "a", text))
        XCTAssertEqual(press("toggle"), [.command(.stop)])
        XCTAssertNil(model.speech(for: "a", text))
        XCTAssertEqual(press("toggle"), [.read("a")])
    }

    func testAFullQueueDropsWhatWasHeardFirst() {
        for index in 0..<ReaderModel.maximumItems { _ = add("\(index)") }
        XCTAssertTrue(model.isFull)
        XCTAssertEqual(add("extra"), [.forget(["extra"])])
        model.saved.items[3].isFinished = true
        XCTAssertEqual(add("extra").first, .forget(["3"]))
        XCTAssertEqual(model.saved.items.count, ReaderModel.maximumItems)
        _ = press(PageScreen.backControl)
        assertValid()
        XCTAssertEqual(press("clear").first, .forget((0..<20).filter { $0 != 3 }.map(String.init) + ["extra"]))
        XCTAssertTrue(model.saved.items.isEmpty)
    }

    func testVoices() {
        XCTAssertNil(model.voice)
        model.saved.voice = "en_us_Zoey"
        XCTAssertNil(model.voice, "Not downloaded yet")
        model.status.model = .init(state: .ready)
        XCTAssertEqual(model.voice, "en_us_Zoey")
        model.saved.voice = nil
        XCTAssertEqual(model.voice, "en_us_Zoey", "The natural one is used once it's here")
        begin()
        XCTAssertEqual(model.handle(.init(surface: Surface.settingsPage, control: "voice", action: .picked("sam"))), [.read("a")])
        XCTAssertEqual(model.speech(for: "a", text)?.voice, "sam")
        _ = say("a", .paused, 1)
        XCTAssertEqual(model.handle(.init(surface: Surface.settingsPage, control: "voice", action: .picked("auto"))), [])
        XCTAssertEqual(press("toggle"), [.read("a")], "Resuming uses the new voice")
        for state in [VoiceTranscribe.Model.State.notInstalled, .downloading, .failed] {
            model.status.model = .init(state: state, progress: 0.4)
            model.screen = .queue
            assertValid()
        }
        model.status.voices += (0..<80).map { .init(id: "v\($0)", name: "V\($0)", language: "en-GB", isNatural: false) }
        assertValid()
    }

    func testTypingAndAdding() {
        let field = model.entryID
        _ = model.handle(.init(surface: Surface.notchPage, control: field, action: .edited(" https://a.b/c ")))
        XCTAssertEqual(model.handle(.init(surface: Surface.notchPage, control: field, action: .ended(" https://a.b/c "))), [], "Leaving the field isn't Return")
        XCTAssertEqual(press(field), [.add("https://a.b/c")])
        XCTAssertNotEqual(model.entryID, field)
        XCTAssertEqual(press("add"), [])
    }

    func testTimeLeft() {
        XCTAssertEqual([30, 60, 61, 121, 3_600, 5_400].map { ReaderModel.minutes($0) }, ["<1 min", "1 min", "2 min", "3 min", "1 hr", "1 hr 30 min"])
        XCTAssertEqual(ReaderModel.speeds.map(ReaderModel.name), ["0.8×", "1×", "1.2×", "1.5×", "2×"])
    }

    func testALongSentenceStillFits() {
        let long = Extract.sentences(String(repeating: "word ", count: 600))
        _ = model.add("a", Reading(title: String(repeating: "T", count: 200), sentences: long))
        _ = model.speech(for: "a", long)
        _ = say("a", .speaking, 1)
        assertValid()
    }
}
