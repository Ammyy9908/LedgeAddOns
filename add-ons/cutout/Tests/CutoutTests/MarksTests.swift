import CoreGraphics
import Foundation
@testable import CutoutCore
import Testing

/// Thin black and white stripes, so anything left of them shows.
private func stripes(_ width: Int = 200, _ height: Int = 100) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(Ink.white.color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(Ink.black.color)
    for x in stride(from: 0, to: width, by: 4) { context.fill(CGRect(x: x, y: 0, width: 2, height: height)) }
    return context.makeImage()!
}

/// Red, green and blue at a place counted from the top left.
private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return bytes.prefix(3).map(Int.init)
}

private func mark(_ tool: Tool, _ a: CGPoint, _ b: CGPoint, _ ink: Ink = .red, _ size: Size = .medium) -> Mark {
    var mark = Mark(tool, at: a, ink: ink, size: size)
    mark.drag(to: b)
    return mark
}

@Test func undoAndRedoStepThroughEveryChange() {
    var drawing = Drawing(stripes(), unit: 1)
    var line = mark(.line, .zero, CGPoint(x: 50, y: 50))
    drawing.put(line)
    line.move(by: CGSize(width: 10, height: 0))
    drawing.put(line)
    #expect(drawing.marks == [line])
    drawing.crop(to: CGRect(x: 10, y: 10, width: 50, height: 50))
    drawing.undo()
    #expect(drawing.crop == nil)
    drawing.undo()
    #expect(drawing.marks[0].points[0] == .zero)
    drawing.redo()
    #expect(drawing.marks == [line])
    drawing.remove(line.id)
    #expect(!drawing.canRedo && drawing.marks.isEmpty)
}

@Test func anUntouchedCaptureComesBackAsItWas() {
    let picture = stripes()
    #expect(Painter().finish(Drawing(picture, unit: 2)) === picture)
}

@Test func aCoverLeavesNothingAndStaysInPlace() {
    var drawing = Drawing(stripes(), unit: 1)
    drawing.put(mark(.cover, CGPoint(x: 20, y: 10), CGPoint(x: 100, y: 40)))
    let done = Painter().finish(drawing)!
    let covered = pixel(done, 21, 11)
    #expect(covered[0] > 200 && covered[1] < 80)
    #expect(pixel(done, 98, 38) == covered)
    // Below it and beside it, the stripes are still there.
    #expect(pixel(done, 22, 41) == [255, 255, 255] && pixel(done, 20, 41) == [0, 0, 0])
}

@Test(arguments: [Tool.blur, .pixelate], Size.allCases) func hidingRemovesTheStripes(tool: Tool, size: Size) {
    var drawing = Drawing(stripes(), unit: 1)
    drawing.put(mark(tool, CGPoint(x: 20, y: 10), CGPoint(x: 180, y: 90), .red, size))
    let done = Painter().finish(drawing)!
    let across = (60..<80).map { pixel(done, $0, 50)[0] }
    // Black next to white is 255 apart; hidden, neighbours are nearly the same.
    #expect(zip(across, across.dropFirst()).allSatisfy { abs($0 - $1) < 140 })
    #expect(pixel(done, 2, 50) == [255, 255, 255])
}

@Test func croppingKeepsThePlaceThatWasChosen() {
    var drawing = Drawing(stripes(), unit: 1)
    drawing.put(mark(.cover, CGPoint(x: 100, y: 60), CGPoint(x: 120, y: 80), .green))
    drawing.crop(to: CGRect(x: 100, y: 60, width: 60, height: 30))
    let done = Painter().finish(drawing)!
    #expect(done.width == 60 && done.height == 30)
    #expect(pixel(done, 2, 2)[1] > 150 && pixel(done, 2, 2)[0] < 80)
    #expect(pixel(done, 30, 25) == [255, 255, 255])
    drawing.crop(to: drawing.bounds)
    #expect(drawing.crop == nil)
}

@Test func shiftKeepsLinesAndBoxesStraight() {
    var line = Mark(.line, at: .zero, ink: .red, size: .small)
    line.drag(to: CGPoint(x: 100, y: 8), straight: true)
    #expect(abs(line.points[1].y) < 0.001)
    var box = Mark(.box, at: CGPoint(x: 50, y: 50), ink: .red, size: .small)
    box.drag(to: CGPoint(x: 20, y: 40), straight: true)
    #expect(box.frame == CGRect(x: 20, y: 20, width: 30, height: 30))
}

@Test func theFrontMarkIsPickedBeforeWhatHides() {
    var drawing = Drawing(stripes(), unit: 1)
    let arrow = mark(.arrow, CGPoint(x: 10, y: 50), CGPoint(x: 150, y: 50)), cover = mark(.cover, CGPoint(x: 40, y: 20), CGPoint(x: 100, y: 80))
    drawing.put(arrow)
    drawing.put(cover)
    #expect(drawing.mark(at: CGPoint(x: 60, y: 52))?.id == arrow.id)
    #expect(drawing.mark(at: CGPoint(x: 60, y: 75))?.id == cover.id)
    #expect(drawing.mark(at: CGPoint(x: 190, y: 5)) == nil)
}

@Test func clicksThatNeededADragAreSlips() {
    #expect(Mark(.arrow, at: .zero, ink: .red, size: .small).isSlip(unit: 2))
    #expect(!Mark(.step, at: .zero, ink: .red, size: .small).isSlip(unit: 2))
    #expect(Mark(.text, at: .zero, ink: .red, size: .small, text: " \n").isSlip(unit: 2))
    #expect(!mark(.line, .zero, CGPoint(x: 90, y: 0)).isSlip(unit: 2))
}

@Test func aBlurOverACoverBringsNothingBack() {
    var drawing = Drawing(stripes(), unit: 1)
    drawing.put(mark(.cover, CGPoint(x: 20, y: 10), CGPoint(x: 100, y: 90), .green))
    let alone = pixel(Painter().finish(drawing)!, 60, 50)
    drawing.put(mark(.blur, CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 100)))
    #expect(pixel(Painter().finish(drawing)!, 60, 50) == alone)
}
