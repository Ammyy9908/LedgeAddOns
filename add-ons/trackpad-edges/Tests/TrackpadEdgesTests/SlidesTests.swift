import LedgeKit
import Testing
@testable import TrackpadEdgesCore

/// Moves fingers in a straight line on a MacBook Air's trackpad, 122 by 74 mm, and adds up the steps.
private func slide(_ fingers: [(from: (Double, Double), to: (Double, Double))], sinceKey: Double = 60) -> [Edge: Int] {
    var slides = Slides(width: 122, height: 74), steps: [Edge: Int] = [:]
    for tick in 0...40 {
        let part = Double(tick) / 40
        let touches = fingers.enumerated().map { id, finger in
            Touch(id: id, x: finger.from.0 + (finger.to.0 - finger.from.0) * part, y: finger.from.1 + (finger.to.1 - finger.from.1) * part)
        }
        if let moved = slides.moved(to: touches, sinceKey: sinceKey) { steps[moved.edge, default: 0] += moved.steps }
    }
    return steps
}

@Test func slidesAlongEachEdge() {
    #expect(slide([((5, 30), (5, 54))]) == [.left: 5])
    #expect(slide([((5, 54), (5, 30))]) == [.left: -5])
    #expect(slide([((118, 54), (118, 30))]) == [.right: -5])
    #expect(slide([((30, 70), (54, 70))]) == [.top: 5])
}

/// Where real slides began on this trackpad; the first test's narrower strip missed them.
@Test func beginsWhereFingersReallyLand() {
    #expect(slide([((13.4, 52), (11, 17))])[.left] != nil)
    #expect(slide([((84, 63.6), (60, 63.6))])[.top] != nil)
    #expect(slide([((121, 63), (121, 40))])[.right] != nil)
}

@Test func cornerFollowsTheDirection() {
    #expect(Array(slide([((118, 70), (118, 40))]).keys) == [.right])
    #expect(Array(slide([((118, 70), (80, 70))]).keys) == [.top])
}

@Test func ignoresWhatIsNotASlide() {
    #expect(slide([((61, 20), (61, 50))]).isEmpty, "the middle")
    #expect(slide([((5, 37), (60, 40))]).isEmpty, "moving in from an edge")
    #expect(slide([((5, 30), (5, 32))]).isEmpty, "a tap")
    #expect(slide([((5, 54), (5, 30)), ((25, 54), (25, 30))]).isEmpty, "a two-finger scroll")
    #expect(slide([((121, 40), (90, 40)), ((118, 55), (88, 55))]).isEmpty, "Notification Center")
    #expect(slide([((5, 30), (5, 54))], sinceKey: 0.3).isEmpty, "just after typing")
}

@Test func aRestingPalmIsAllowed() {
    #expect(slide([((5, 30), (5, 54)), ((60, 10), (61, 11))]) == [.left: 5])
}

@Test func endsWhenItWandersOrAnotherFingerMoves() {
    var slides = Slides(width: 122, height: 74)
    func touch(_ id: Int, _ x: Double, _ y: Double) -> Touch { Touch(id: id, x: x, y: y) }
    _ = slides.moved(to: [touch(1, 5, 20)], sinceKey: 60)
    _ = slides.moved(to: [touch(1, 5, 24)], sinceKey: 60)
    #expect(slides.moved(to: [touch(1, 5, 29)], sinceKey: 60)?.steps == 1)
    #expect(slides.moved(to: [touch(1, 40, 40)], sinceKey: 60) == nil)
    // Coming back doesn't pick it up again; lifting and landing does.
    #expect(slides.moved(to: [touch(1, 5, 60)], sinceKey: 60) == nil)
    _ = slides.moved(to: [], sinceKey: 60)
    _ = slides.moved(to: [touch(1, 5, 20), touch(2, 60, 20)], sinceKey: 60)
    _ = slides.moved(to: [touch(1, 5, 24), touch(2, 60, 20)], sinceKey: 60)
    #expect(slides.moved(to: [touch(1, 5, 29), touch(2, 60, 20)], sinceKey: 60)?.steps == 1)
    #expect(slides.moved(to: [touch(1, 5, 40), touch(2, 60, 30)], sinceKey: 60) == nil)
    #expect(slides.moved(to: [touch(1, 5, 50), touch(2, 60, 30)], sinceKey: 60) == nil)
}

/// A finger trembling on a step must not flick the level back and forth.
@Test func trembleDoesNotRepeatAStep() {
    var slides = Slides(width: 122, height: 74), changes = 0
    for y in [20, 24, 28.1, 27.8, 28.2, 27.9, 28.1] {
        if slides.moved(to: [Touch(id: 1, x: 5, y: y)], sinceKey: 60) != nil { changes += 1 }
    }
    #expect(changes == 1)
}

@Test func theHeldKeyGatesASlide() {
    var slides = Slides(width: 122, height: 74)
    func move(_ y: Double, held: Bool) -> Int? { slides.moved(to: [Touch(id: 1, x: 5, y: y)], sinceKey: 60, isAllowed: held)?.steps }
    _ = move(20, held: true)
    _ = move(24, held: true)
    #expect(move(29, held: true) == 1)
    // Letting go ends it, and holding again doesn't pick up the same finger.
    #expect(move(40, held: false) == nil)
    #expect(move(50, held: true) == nil)
    _ = slides.moved(to: [], sinceKey: 60)
    _ = move(20, held: false)
    _ = move(24, held: false)
    #expect(move(40, held: true) == nil)
}
