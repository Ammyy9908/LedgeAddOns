import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ConvertCore

func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A 300 × 200 PNG: a red square on a see-through ground.
func picture(named name: String, in folder: URL) -> URL {
    let context = CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 100, y: 50, width: 100, height: 100))
    let url = folder.appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return url
}

func type(of url: URL) -> String? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(CGImageSourceGetType) as String?
}

@Test func convertsEachPictureToTheFormat() throws {
    let here = try folder()
    let sources = [picture(named: "A.png", in: here), picture(named: "B.png", in: here)]
    let out = try folder()
    for (format, uti) in [(Convert.Format.jpeg, UTType.jpeg), (.heic, .heic), (.png, .png)] {
        let made = Convert.pictures(sources, to: format, in: out)
        #expect(made.map { $0.deletingPathExtension().lastPathComponent }.sorted().first?.hasPrefix("A") == true)
        #expect(made.count == 2 && made.allSatisfy { type(of: $0) == uti.identifier })
    }
}

@Test func seeThroughPicturesTurnWhiteInJPEG() throws {
    let here = try folder()
    let jpeg = try #require(Convert.pictures([picture(named: "A.png", in: here)], to: .jpeg, in: here).first)
    let image = try #require(CGImageSourceCreateWithURL(jpeg as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    // The corner was see-through: it must come out white, not black.
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: 300, height: 200))
    let pixel = context.data!.assumingMemoryBound(to: UInt8.self)
    #expect(pixel[0] > 240 && pixel[1] > 240 && pixel[2] > 240)
}

@Test func makesOnePDFWithAPagePerPicture() throws {
    let here = try folder()
    let sources = [picture(named: "A.png", in: here), picture(named: "B.png", in: here)]
    let made = Convert.pictures(sources, to: .pdf, in: here)
    #expect(made.map(\.lastPathComponent) == ["Pictures.pdf"])
    let document = try #require(CGPDFDocument(made[0] as CFURL))
    #expect(document.numberOfPages == 2)
    let page = try #require(document.page(at: 1)).getBoxRect(.mediaBox)
    #expect(Int(page.width) == 842 && Int(page.height) == 561)
}

@Test func keepsPhotosInAPDFCompressed() throws {
    // 2000 × 1500 of noise: about 12 MB as raw pixels, far less as JPEG.
    let here = try folder()
    let context = CGContext(data: nil, width: 2000, height: 1500, bitsPerComponent: 8, bytesPerRow: 8000,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<(2000 * 1500 * 4) { pixels[i] = UInt8.random(in: 0...255) }
    let photo = here.appendingPathComponent("Noise.png")
    let destination = CGImageDestinationCreateWithURL(photo as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    let pdf = try #require(Convert.pictures([photo], to: .pdf, in: here).first)
    let size = try #require(try pdf.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    #expect(size < 4_000_000)
}

@Test func skipsFilesThatArentPictures() throws {
    let here = try folder()
    let text = here.appendingPathComponent("notes.txt")
    try "hello".write(to: text, atomically: true, encoding: .utf8)
    #expect(Convert.pictures([text], to: .jpeg, in: here).isEmpty)
    #expect(Convert.pictures([text], to: .pdf, in: here).isEmpty)
}

@Test func takenNamesGetANumber() throws {
    let here = try folder()
    #expect(Convert.unique("A", "jpg", in: here).lastPathComponent == "A.jpg")
    try Data().write(to: here.appendingPathComponent("A.jpg"))
    #expect(Convert.unique("A", "jpg", in: here).lastPathComponent == "A 2.jpg")
}
