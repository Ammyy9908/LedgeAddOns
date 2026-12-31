import CoreGraphics
import Foundation
import LedgeKit
@testable import CutoutCore
import Testing

private let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)

@Test func aDragMakesAnAreaWhicheverWayItGoes() {
    let want = CGRect(x: -100, y: 20, width: 60, height: 40)
    #expect(Picking.area(from: CGPoint(x: -100, y: 20), to: CGPoint(x: -40, y: 60), on: left) == want)
    #expect(Picking.area(from: CGPoint(x: -40, y: 60), to: CGPoint(x: -100, y: 20), on: left) == want)
}

@Test func aDragStaysOnItsDisplayAndASlipIsNothing() {
    #expect(Picking.area(from: CGPoint(x: -50, y: 20), to: CGPoint(x: 300, y: 60), on: left) == CGRect(x: -50, y: 20, width: 50, height: 40))
    #expect(Picking.area(from: CGPoint(x: -50, y: 20), to: CGPoint(x: -48, y: 90), on: left) == nil)
}

@Test func theInnermostElementWinsUnlessItIsTiny() {
    let window = CGRect(x: 0, y: 0, width: 500, height: 400)
    let dot = CGRect(x: 10, y: 10, width: 3, height: 3), button = CGRect(x: 5, y: 5, width: 80, height: 24)
    #expect(Picking.element([dot, button], in: window) == button)
    #expect(Picking.element([], in: window) == window)
    // A list longer than its window: only the part that shows.
    #expect(Picking.element([CGRect(x: 0, y: 50, width: 500, height: 9000)], in: window) == CGRect(x: 0, y: 50, width: 500, height: 350))
}

@Test func pointsBecomePixelsOnAnyDisplay() {
    let picture = CGSize(width: 3840, height: 2160)
    #expect(Picking.pixels(CGRect(x: -1920, y: 10, width: 100, height: 50), on: left, picture: picture) == CGRect(x: 0, y: 20, width: 200, height: 100))
    #expect(Picking.pixels(CGRect(x: 10, y: 10, width: 100, height: 50), on: left, picture: picture) == nil)
}

@Test func aNameIsNeverUsedTwice() {
    let date = Date(timeIntervalSince1970: 0), utc = TimeZone(identifier: "UTC")!
    #expect(FileName.make(date, timeZone: utc) { _ in false } == "Cutout 1970-01-01 at 00.00.00.png")
    let taken = ["Cutout 1970-01-01 at 00.00.00.png", "Cutout 1970-01-01 at 00.00.00 2.png"]
    #expect(FileName.make(date, timeZone: utc, taken: taken.contains) == "Cutout 1970-01-01 at 00.00.00 3.png")
}

@Test func surfacesAreOnesLedgeTakes() throws {
    var model = GrabModel()
    for sees in [true, false] {
        (model.seesScreen, model.findsElements) = (sees, sees)
        try model.settingsPage().validate()
        try model.widget().validate()
    }
    try AddOnShortcut.validate(GrabModel.shortcuts)
}

@Test func buttonsAndSettingsDoWhatTheySay() {
    var model = GrabModel()
    #expect(model.handle(SurfaceEvent(surface: Surface.widget, control: "element", action: .pressed)) == .capture(.element))
    #expect(model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "folder", action: .picked("pictures"))) == nil)
    #expect(model.saved.folder == .pictures)
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "copies", action: .toggled(false)))
    #expect(!model.saved.copies)
}

@Test func aShapeHoldsWhicheverWayTheDragGoesAndAtTheEdge() {
    let start = CGPoint(x: -300, y: 500)
    for to in [CGPoint(x: -100, y: 520), CGPoint(x: -500, y: 480), CGPoint(x: -290, y: 900), CGPoint(x: 400, y: 2000), CGPoint(x: -3000, y: -50)] {
        let area = Picking.area(from: start, to: to, on: left, ratio: 16 / 9)!
        #expect(left.contains(area))
        #expect(abs(area.width / area.height - 16 / 9) < 0.02)
        #expect(area.minX == start.x || area.maxX == start.x)
    }
}

@Test func anExactSizeStaysOnTheDisplay() {
    let size = CGSize(width: 1280, height: 720)
    #expect(Picking.area(size, around: CGPoint(x: -960, y: 540), on: left) == CGRect(x: -1600, y: 180, width: 1280, height: 720))
    #expect(Picking.area(size, around: CGPoint(x: -1, y: 0), on: left) == CGRect(x: -1280, y: 0, width: 1280, height: 720))
    #expect(Picking.area(CGSize(width: 9000, height: 100), around: CGPoint(x: -5, y: 500), on: left).width == 1920)
}

@Test func onlyWholeSizesCount() {
    #expect(Picking.size("1280", " 720 ") == CGSize(width: 1280, height: 720))
    for (width, height) in [("", "720"), ("1280", ""), ("0", "720"), ("-5", "720"), ("12a", "720"), ("99999999999999999999", "720")] {
        #expect(Picking.size(width, height) == nil)
    }
}

@Test func theColourIsTheOneUnderThePointerEvenInACorner() {
    let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    context.setFillColor(CGColor(srgbRed: 1, green: 91 / 255, blue: 31 / 255, alpha: 1))
    // One pixel at the top left, one at the bottom right.
    context.fill([CGRect(x: 0, y: 29, width: 1, height: 1), CGRect(x: 39, y: 0, width: 1, height: 1)])
    let picture = context.makeImage()!
    #expect(Loupe(.zero, in: picture)?.hex == "#FF5B1F")
    #expect(Loupe(CGPoint(x: 39, y: 29), in: picture)?.hex == "#FF5B1F")
    #expect(Loupe(CGPoint(x: 1, y: 0), in: picture)?.hex == "#FFFFFF")
    #expect(Loupe(CGPoint(x: 40, y: 0), in: picture) == nil)
}

@Test func thereAreNoMoreShortcutsThanLedgeTakes() {
    #expect(GrabModel.shortcuts.map(\.id) == ["element", "area", "window", "screen"])
}
