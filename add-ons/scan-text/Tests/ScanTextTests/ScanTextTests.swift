import AppKit
import Testing
@testable import ScanTextCore

/// A picture with two lines of black text on white, saved as PNG.
func picture(_ lines: [String]) throws -> URL {
    let image = NSImage(size: NSSize(width: 900, height: 300), flipped: true) { rect in
        NSColor.white.setFill(); rect.fill()
        for (i, line) in lines.enumerated() {
            line.draw(at: NSPoint(x: 40, y: 50 + i * 110), withAttributes: [.font: NSFont.systemFont(ofSize: 64)])
        }
        return true
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(to: url)
    return url
}

@Test func readsTheLinesInAPicture() throws {
    let text = try ScanText.text(at: picture(["Set it down.", "Meeting at 4:30"]))
    #expect(text == "Set it down.\nMeeting at 4:30")
}

@Test func aPictureWithNoTextIsEmpty() throws {
    #expect(try ScanText.text(at: picture([])) == "")
}

@Test func aFileThatIsntAPictureIsNil() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
    try "not a picture".write(to: url, atomically: true, encoding: .utf8)
    #expect(try ScanText.text(at: url) == nil)
}

@Test func countsWords() {
    #expect(ScanText.words(in: "Set it down.\nMeeting  at 4:30") == 6)
    #expect(ScanText.words(in: "") == 0)
}
