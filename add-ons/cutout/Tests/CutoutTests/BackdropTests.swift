import CoreGraphics
import Foundation
@testable import CutoutCore
import Testing

private func plain(_ width: Int, _ height: Int, _ ink: Ink) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(ink.color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// Red, green, blue and alpha at a place counted from the top left.
private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return bytes.map(Int.init)
}

private func backdrop(_ fill: Backdrop.Fill, padding: CGFloat = 20, corners: CGFloat = 0, shadow: CGFloat = 0, _ ratio: Backdrop.Ratio = .auto) -> Backdrop {
    var backdrop = Backdrop(fill)
    (backdrop.padding, backdrop.corners, backdrop.shadow, backdrop.ratio) = (padding, corners, shadow, ratio)
    return backdrop
}

@Test(arguments: Backdrop.Ratio.allCases) func aRatioOnlyAddsRoom(ratio: Backdrop.Ratio) {
    for shown in [CGRect(x: 5, y: 7, width: 301, height: 40), CGRect(x: 0, y: 0, width: 90, height: 700)] {
        let canvas = backdrop(.clear, ratio).canvas(around: shown, unit: 2)
        #expect(canvas.insetBy(dx: 40, dy: 40).contains(shown))
        #expect(canvas == canvas.integral)
        if let want = ratio.value { #expect(abs(canvas.width / canvas.height - want) < 0.02) }
    }
}

@Test func theCaptureStandsInTheMiddleWithRoundCorners() {
    var drawing = Drawing(plain(100, 60, .red), unit: 1)
    drawing.stand(on: backdrop(.color(.blue), corners: 12))
    let done = Painter().finish(drawing)!
    #expect(done.width == 140 && done.height == 100)
    let blue = pixel(done, 2, 2), red = pixel(done, 70, 50)
    #expect(blue[2] > 200 && red[0] > 200)
    #expect(pixel(done, 21, 21) == blue && pixel(done, 118, 78) == blue)
    #expect(pixel(done, 70, 21) == red && pixel(done, 21, 50) == red && pixel(done, 70, 81) == blue)
}

@Test func aShadowFallsBelowAndClearStaysClear() {
    var drawing = Drawing(plain(100, 60, .white), unit: 1)
    drawing.stand(on: backdrop(.clear, padding: 40))
    #expect(pixel(Painter().finish(drawing)!, 5, 5)[3] == 0)
    drawing.stand(on: backdrop(.clear, padding: 40, shadow: 0.5))
    let done = Painter().finish(drawing)!
    #expect(pixel(done, 90, 104)[3] > pixel(done, 90, 36)[3])
}

@Test func marksAndCropsComeAlong() {
    var drawing = Drawing(plain(100, 60, .white), unit: 1)
    var cover = Mark(.cover, at: CGPoint(x: 50, y: 20), ink: .black, size: .small)
    cover.drag(to: CGPoint(x: 70, y: 40))
    drawing.put(cover)
    drawing.crop(to: CGRect(x: 40, y: 10, width: 40, height: 40))
    drawing.stand(on: backdrop(.color(.green)))
    let done = Painter().finish(drawing)!
    #expect(done.width == 80)
    // 20 of room, and the cover 10 in from the crop's edge.
    #expect(pixel(done, 31, 31)[0] == 0 && pixel(done, 28, 28)[0] == 255)
}

@Test func theWallpaperFillsTheCanvas() {
    var drawing = Drawing(plain(100, 60, .white), unit: 1)
    drawing.photos = ["": plain(30, 90, .red), "/a.heic": plain(90, 30, .red)]
    for fill in [Backdrop.Fill.wallpaper, .blurredWallpaper, .picture("/a.heic"), .blurredPicture("/a.heic")] {
        drawing.stand(on: backdrop(fill))
        let done = Painter().finish(drawing)!
        for (x, y) in [(0, 0), (139, 0), (0, 99), (139, 99)] { #expect(pixel(done, x, y)[0] > 200 && pixel(done, x, y)[3] == 255) }
    }
}

@Test func undoBringsBackThePictureBefore() {
    var drawing = Drawing(plain(100, 60, .white), unit: 1)
    drawing.photos = ["": plain(30, 30, .red), "/a.heic": plain(30, 30, .blue)]
    drawing.stand(on: backdrop(.photo("", blurred: false)))
    drawing.stand(on: backdrop(.photo("/a.heic", blurred: true)))
    #expect(pixel(Painter().finish(drawing)!, 0, 0)[2] > 200)
    drawing.undo()
    let before = pixel(Painter().finish(drawing)!, 0, 0)
    #expect(before[0] > 200 && before[2] < 150)
}

@Test func aSlideIsUndoneAtOnce() {
    var drawing = Drawing(plain(10, 10, .white), unit: 1)
    drawing.stand(on: backdrop(.clear, padding: 10))
    drawing.stand(on: backdrop(.clear, padding: 11))
    for padding in 12...40 { drawing.stand(on: backdrop(.clear, padding: CGFloat(padding)), continuing: true) }
    drawing.undo()
    #expect(drawing.backdrop?.padding == 10)
    drawing.undo()
    #expect(!drawing.isEdited)
}

@Test func settingsFromBeforeLooksStillOpen() throws {
    let old = try JSONDecoder().decode(Saved.self, from: Data(#"{"copies":false,"saves":true,"folder":"pictures"}"#.utf8))
    #expect(!old.copies && old.saves && old.folder == .pictures && old.looks.isEmpty)
    let odd = try JSONDecoder().decode(Saved.self, from: Data(#"{"copies":false,"saves":true,"folder":"pictures","looks":[{"fill":{"lava":{}}}]}"#.utf8))
    #expect(odd == old)
    var saved = Saved()
    saved.looks = [backdrop(.gradient(.ember), .wide), backdrop(.color(.white)), backdrop(.blurredWallpaper), backdrop(.picture("/a.heic")), backdrop(.blurredPicture("/a.heic"))]
    #expect(try JSONDecoder().decode(Saved.self, from: JSONEncoder().encode(saved)) == saved)
}
