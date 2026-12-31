import CoreGraphics
import Foundation
@testable import CutoutCore
import Testing

private let width = 600, view = 500

private func bitmap(_ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(Ink.white.color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(Ink.black.color)
    // Counted from the top.
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    draw(context)
    return context.makeImage()!
}

/// Lines of made-up words, no two alike, with gaps between paragraphs.
private func page(_ height: Int, from left: Int = 20) -> CGImage {
    var random = UInt64(7)
    func next(_ limit: Int) -> Int { random = random &* 6364136223846793005 &+ 1442695040888963407; return Int(random >> 33) % limit }
    return bitmap(height) { context in
        var y = 10
        while y < height {
            var x = left
            while x < width - 60 {
                let word = 8 + next(50)
                context.fill(CGRect(x: x, y: y + next(3), width: word, height: 8))
                x += word + 6 + next(8)
            }
            y += next(6) == 0 ? 70 : 18
        }
    }
}

/// What a window shows of the page: a bar on top, one below and one on the left stay put.
private func look(_ page: CGImage, at offset: Int, head: Int = 0, foot: Int = 0, side: Int = 0, thumb: Bool = false) -> CGImage {
    bitmap(view) { context in
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(view))
        context.scaleBy(x: 1, y: -1)
        context.draw(page, in: CGRect(x: 0, y: view - page.height + offset, width: width, height: page.height))
        context.restoreGState()
        func bar(_ area: CGRect) {
            context.setFillColor(CGColor(gray: 0.8, alpha: 1))
            context.fill(area)
            context.setFillColor(Ink.black.color)
            for i in 0..<4 { context.fill(CGRect(x: area.minX + 9, y: area.minY + 6 + CGFloat(i) * 20, width: 30, height: 7).intersection(area)) }
        }
        if side > 0 { bar(CGRect(x: 0, y: 0, width: side, height: view)) }
        if head > 0 { bar(CGRect(x: 0, y: 0, width: width, height: head)) }
        if foot > 0 { bar(CGRect(x: 0, y: view - foot, width: width, height: foot)) }
        if thumb { context.fill(CGRect(x: width - 9, y: offset / 5, width: 7, height: 60)) }
    }
}

private func bytes(_ picture: CGImage, _ area: CGRect) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: Int(area.width * area.height) * 4)
    let context = CGContext(data: &bytes, width: Int(area.width), height: Int(area.height), bitsPerComponent: 8, bytesPerRow: Int(area.width) * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(picture.cropping(to: area)!, in: CGRect(origin: .zero, size: area.size))
    return bytes
}

private func same(_ a: CGImage, _ b: CGImage, _ area: CGRect) -> Bool { bytes(a, area) == bytes(b, area) }

private let stops = [0, 3, 40, 41, 170, 400, 400, 640, 900, 1000]

@Test func aScrolledPageComesBackWhole() throws {
    let page = page(1500), joined = try #require(Stitcher(look(page, at: 0)))
    for stop in stops.dropFirst() { _ = joined.add(look(page, at: stop)) }
    let done = joined.finish()!
    #expect(done.height == 1500)
    #expect(same(done, page, CGRect(x: 0, y: 0, width: width, height: 1500)))
}

@Test func barsThatStayPutAppearOnce() throws {
    let page = page(1500), joined = try #require(Stitcher(look(page, at: 0, head: 50, foot: 36)))
    for stop in stops.dropFirst() { #expect(joined.add(look(page, at: stop, head: 50, foot: 36)) != .lost) }
    let done = joined.finish()!
    #expect(done.height == 1500)
    #expect(same(done, page, CGRect(x: 0, y: 50, width: width, height: 1500 - 86)))
    let last = look(page, at: 1000, head: 50, foot: 36)
    #expect(bytes(done, CGRect(x: 0, y: 1464, width: width, height: 36)) == bytes(last, CGRect(x: 0, y: 464, width: width, height: 36)))
}

@Test func aSidebarAndAScrollBarDontConfuseIt() throws {
    let page = page(1500, from: 140), joined = try #require(Stitcher(look(page, at: 0, side: 120, thumb: true)))
    for stop in stops.dropFirst() { #expect(joined.add(look(page, at: stop, side: 120, thumb: true)) != .lost) }
    let done = joined.finish()!
    #expect(done.height == 1500)
    #expect(same(done, page, CGRect(x: 120, y: 0, width: width - 140, height: 1500)))
}

@Test func scrollingBackAndForthAddsNothingTwice() throws {
    let page = page(1500), joined = try #require(Stitcher(look(page, at: 100)))
    for stop in [300, 200, 50, 120, 330, 500, 420, 600] { #expect(joined.add(look(page, at: stop)) == .moved) }
    let done = joined.finish()!
    #expect(done.height == 1000)
    #expect(bytes(done, CGRect(x: 0, y: 0, width: width, height: 1000)) == bytes(page, CGRect(x: 0, y: 100, width: width, height: 1000)))
}

@Test func aJumpIsNoticedAndMadeGoodByScrollingBack() throws {
    let page = page(2500), joined = try #require(Stitcher(look(page, at: 0)))
    #expect(joined.add(look(page, at: 300)) == .moved)
    #expect(joined.add(look(page, at: 1500)) == .lost)
    #expect(joined.height == 800)
    #expect(joined.add(look(page, at: 500)) == .moved)
    let done = joined.finish()!
    #expect(done.height == 1000 && same(done, page, CGRect(x: 0, y: 0, width: width, height: 1000)))
}

@Test func whatDoesntScrollStaysAsItWas() throws {
    let page = page(900), first = look(page, at: 0), joined = try #require(Stitcher(first))
    #expect(joined.add(look(page, at: 0)) == .still)
    #expect(joined.finish() === first)
}

@Test func aSmoothPictureIsFollowedAndBlankSpaceIsNotGuessed() throws {
    let smooth = bitmap(900) { context in
        let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: Gradient.tide.colors as CFArray, locations: nil)!
        context.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: 900), options: [])
    }
    let joined = try #require(Stitcher(look(smooth, at: 0)))
    for stop in [60, 170, 290, 400] { #expect(joined.add(look(smooth, at: stop)) == .moved) }
    #expect(joined.finish()!.height == 900)

    // One line leaves at the top and another arrives at the bottom: how far is anyone's guess.
    let sparse = bitmap(1200) { context in
        for x in stride(from: 20, to: 500, by: 40) { context.fill([CGRect(x: x, y: 60, width: 25, height: 9), CGRect(x: x + 9, y: 620, width: 14, height: 9)]) }
    }
    #expect(try #require(Stitcher(look(sparse, at: 0))).add(look(sparse, at: 200)) == .lost)
}
