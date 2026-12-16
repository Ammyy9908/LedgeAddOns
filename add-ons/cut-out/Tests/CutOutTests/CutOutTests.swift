import AppKit
import Testing
@testable import CutOutCore

@Test func cutOutsAreNamedAfterTheOriginalAndNumbered() {
    let folder = URL(fileURLWithPath: "/tmp/Cut Outs")
    let original = URL(fileURLWithPath: "/Users/sam/Desktop/Dog.heic")
    #expect(CutOut.destination(for: original, in: folder) { _ in false }.lastPathComponent == "Dog cut out.png")
    let taken: Set<String> = ["/tmp/Cut Outs/Dog cut out.png", "/tmp/Cut Outs/Dog cut out 2.png"]
    #expect(CutOut.destination(for: original, in: folder) { taken.contains($0.path) }.lastPathComponent == "Dog cut out 3.png")
}

@Test func aFileThatIsntAPictureIsNil() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
    try "not a picture".write(to: url, atomically: true, encoding: .utf8)
    #expect(try CutOut.png(at: url) == nil)
}

// Vision's subject lifting needs the Neural Engine, which virtual machines such as CI runners don't have.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
func liftsASubjectOntoATransparentBackground() throws {
    let image = NSImage(size: NSSize(width: 800, height: 600), flipped: false) { rect in
        NSColor(white: 0.92, alpha: 1).setFill(); rect.fill()
        NSColor(red: 0.85, green: 0.3, blue: 0.1, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 280, y: 150, width: 240, height: 300), xRadius: 30, yRadius: 30).fill()
        NSColor(red: 0.2, green: 0.2, blue: 0.6, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 330, y: 380, width: 140, height: 140)).fill()
        return true
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    try NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: url)
    let png = try #require(try CutOut.png(at: url))
    let cut = try #require(NSBitmapImageRep(data: png))
    #expect(cut.hasAlpha)
    #expect(cut.pixelsWide < 800 && cut.pixelsHigh < 600)
}
