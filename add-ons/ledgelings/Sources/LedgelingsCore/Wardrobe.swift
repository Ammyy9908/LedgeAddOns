import Foundation

/// Something a companion can wear, one in each place. Stars unlock them and are never spent.
public enum Wearable: String, CaseIterable, Codable, Sendable {
    case bandana, woollyHat, roundGlasses, bowTie, paperHat, scarf, strawHat, sunglasses, beret, bell, hardHat, monocle, propellerCap, medal
    case chefHat, topHat

    public enum Place: Sendable { case head, face, neck }

    public var place: Place {
        switch self {
        case .woollyHat, .paperHat, .strawHat, .beret, .hardHat, .propellerCap, .chefHat, .topHat: .head
        case .roundGlasses, .sunglasses, .monocle: .face
        case .bandana, .bowTie, .scarf, .bell, .medal: .neck
        }
    }

    public var name: String {
        switch self {
        case .bandana: "Bandana"
        case .woollyHat: "Woolly hat"
        case .roundGlasses: "Glasses"
        case .bowTie: "Bow tie"
        case .paperHat: "Paper hat"
        case .scarf: "Scarf"
        case .strawHat: "Straw hat"
        case .sunglasses: "Shades"
        case .beret: "Beret"
        case .bell: "Bell"
        case .hardHat: "Hard hat"
        case .monocle: "Monocle"
        case .propellerCap: "Propeller"
        case .medal: "Medal"
        case .chefHat: "Chef's hat"
        case .topHat: "Top hat"
        }
    }

    /// In the order they're declared, which is the order they're shown.
    public var stars: Int {
        switch self {
        case .bandana: 5
        case .woollyHat: 15
        case .roundGlasses: 30
        case .bowTie: 45
        case .paperHat: 60
        case .scarf: 80
        case .strawHat: 100
        case .sunglasses: 125
        case .beret: 150
        case .bell: 180
        case .hardHat: 215
        case .monocle: 250
        case .propellerCap: 290
        case .medal: 335
        case .chefHat: 385
        case .topHat: 450
        }
    }

    /// The one that the last star unlocked, if it did.
    public static func unlocked(from before: Int, to after: Int) -> Wearable? {
        allCases.last { before < $0.stars && $0.stars <= after }
    }

    /// One for each place, or none there, from what the stars have opened.
    public static func surprise(stars: Int) -> [Wearable] {
        let open = allCases.filter { $0.stars <= stars }
        let picked = [Place.head, .face, .neck].compactMap { place in (open.filter { $0.place == place }.map(Optional.some) + [nil]).randomElement() ?? nil }
        return picked.isEmpty ? open.randomElement().map { [$0] } ?? [] : picked
    }
}

extension Artist {
    /// Round the neck, `width` pixels either side of `x`.
    func dressNeck(_ c: inout Canvas, _ x: Double, _ y: Double, width w: Double) {
        guard let one = outfit.first(where: { $0.place == .neck }) else { return }
        switch one {
        case .bandana:
            let red = Ramp(0xE5484D)
            c.triangle((x - w * 0.8, y), (x + w * 0.8, y), (x, y + 6.5), red)
            c.limb([(x - w, y - 0.5), (x, y + 0.8), (x + w, y - 0.5)], 1.4, 1.4, red)
            for (dx, dy) in [(-2, 2), (1, 2), (0, 4)] { c.set(Int(x) + dx, Int(y) + dy, 0xFFFFFF) }
        case .bowTie:
            let purple = Ramp(0x8E4EC6)
            c.limb([(x - w, y - 0.5), (x, y + 0.6), (x + w, y - 0.5)], 0.7, 0.7, purple)
            c.triangle((x - 4.5, y - 1.5), (x - 4.5, y + 4), (x, y + 1.2), purple)
            c.triangle((x + 4.5, y - 1.5), (x + 4.5, y + 4), (x, y + 1.2), purple, tone: 0.8)
            c.oval(x, y + 1.3, 1.4, 1.5, Ramp(0xB57BE0))
        case .scarf:
            let blue = Ramp(0x3E63DD)
            c.limb([(x + w * 0.35, y + 1), (x + w * 0.5, y + 8)], 1.9, 2, blue, edge: true)
            for row in [4, 7] { c.set(Int(x + w * 0.45) - 1, Int(y) + row, 0xFFFFFF); c.set(Int(x + w * 0.45), Int(y) + row, 0xFFFFFF) }
            c.limb([(x - w, y - 0.5), (x, y + 0.8), (x + w, y - 0.5)], 2, 2, blue, edge: true)
        case .bell:
            c.limb([(x - w, y - 0.5), (x, y + 0.8), (x + w, y - 0.5)], 1.1, 1.1, Ramp(0x12A594))
            c.oval(x, y + 3, 2.4, 2.4, Ramp(0xF5B83D), edge: true)
            c.set(Int(x), Int(y) + 4, 0x5B3A10)
        case .medal:
            c.limb([(x - w * 0.8, y - 0.5), (x, y + 3.5)], 0.9, 0.9, Ramp(0xE5484D))
            c.limb([(x + w * 0.8, y - 0.5), (x, y + 3.5)], 0.9, 0.9, Ramp(0x3E63DD))
            c.oval(x, y + 5, 2.7, 2.7, Ramp(0xF5B83D), edge: true)
            c.set(Int(x), Int(y) + 4, 0xFFF6DC)
        default: break
        }
    }

    /// Over the eyes, `wide` pixels round each. From the side, an arm goes back to `back`.
    func dressEyes(_ c: inout Canvas, _ eyes: [Double], _ y: Double, back: Double, side: Bool, wide: Double) {
        guard let one = outfit.first(where: { $0.place == .face }), let first = eyes.first, let last = eyes.last else { return }
        func ring(_ x: Double, _ ramp: Ramp) {
            c.fill(ramp) { px, py in
                let distance = ((px - x) * (px - x) + (py - y) * (py - y)).squareRoot()
                return distance <= wide + 0.3 && distance > wide - 0.8 ? 0 : nil
            }
        }
        func bar(_ from: Double, _ to: Double, _ colour: UInt32) { for x in Int(from)...max(Int(from), Int(to)) where c.has(x, Int(y)) { c.set(x, Int(y), colour) } }
        switch one {
        case .roundGlasses:
            let red = Ramp(0xD93D42)
            eyes.forEach { ring($0, red) }
            bar(side ? back : first + wide, side ? first - wide : last - wide, red.base)
        case .sunglasses:
            let dark = Ramp(0x30303A)
            bar(side ? back : first, side ? first : last, dark.base)
            for x in eyes {
                c.oval(x, y + 0.3, wide + 0.2, wide - 0.5, dark, flat: true)
                c.set(Int(x) - 1, Int(y) - 1, 0x8C8C9C)
                c.set(Int(x) - 2, Int(y), 0x8C8C9C)
            }
        case .monocle:
            ring(last, Ramp(0xE0A526))
            for step in 0..<4 { c.set(Int(last + wide) - step % 2, Int(y) + 3 + step, 0xE0A526) }
        default: break
        }
    }

    /// On the head, `half` pixels either side of `x`, its brim `top` pixels above the head's middle.
    func dressHead(_ c: inout Canvas, _ x: Double, _ middle: Double, half w: Double, top: Double, side: Bool) {
        guard let one = outfit.first(where: { $0.place == .head }) else { return }
        let y = (middle - top).rounded()
        func dome(_ width: Double, _ height: Double, _ ramp: Ramp) {
            c.fill(ramp) { px, py in
                let a = (px - x) / width, b = (py - y) / height
                return py <= y + 0.6 && a * a + b * b <= 1 ? a * 0.7 + b * 0.5 + 0.1 : nil
            }
        }
        func block(_ width: Double, _ from: Double, _ to: Double, _ ramp: Ramp) {
            c.fill(ramp) { px, py in abs(px - x) <= width && py > y - from && py <= y - to ? (px - x) / width * 0.75 : nil }
        }
        func brim(_ width: Double, _ thick: Double, _ ramp: Ramp) { c.limb([(x - width, y), (x + width, y)], thick, thick, ramp, edge: true) }
        switch one {
        case .woollyHat:
            dome(w, 7.5, Ramp(0x3E63DD))
            brim(w, 1.4, Ramp(0xF4F1EA))
            c.oval(x, y - 7.6, 2.1, 2.1, Ramp(0xF4F1EA), edge: true)
        case .paperHat:
            let paper = Ramp(0xF7F4EC)
            c.triangle((x - w * 0.8, y), (x + w * 0.8, y), (x, y - 8.5), paper)
            c.triangle((x, y - 8.5), (x + w * 0.8, y), (x, y), paper, tone: 0.9)
            brim(w + 0.6, 1.3, paper)
        case .strawHat:
            let straw = Ramp(0xECC468)
            dome(w * 0.72, 6.5, straw)
            block(w * 0.7, 2.6, 0.6, Ramp(0xE5484D))
            brim(w + 2.4, 1.2, straw)
        case .beret:
            let red = Ramp(0xC93A4B)
            c.oval(x - 1.2, y - 2, w + 1.4, 3.6, red)
            c.limb([(x - 1, y - 5), (x - 0.4, y - 7)], 0.7, 0.7, red)
        case .hardHat:
            let yellow = Ramp(0xF7BE32)
            dome(w * 0.95, 7, yellow)
            block(1.1, 7.6, 1, Ramp(0xFFE28A))
            brim(w + 1, 1.1, yellow)
        case .propellerCap:
            dome(w * 0.92, 6.4, Ramp(0x3E8FDD))
            c.fill(Ramp(0xF5C83D), only: true) { px, py in abs(px - x) < w * 0.34 && py <= y && py > y - 7 ? 0 : nil }
            if side { c.limb([(x + w * 0.6, y), (x + w + 2.5, y + 0.4)], 1, 0.8, Ramp(0xE5484D)) } else { brim(w * 0.9, 0.9, Ramp(0xE5484D)) }
            c.limb([(x, y - 7), (x, y - 8.4)], 0.7, 0.7, Ramp(0x55555F))
            c.limb([(x - 4.5, y - 9), (x + 4.5, y - 9)], 0.8, 0.8, Ramp(0xE5484D))
        case .chefHat:
            let white = Ramp(0xFBF9F4)
            for (dx, dy, radius) in [(-w * 0.55, 6.4, 3.4), (w * 0.55, 6.4, 3.4), (0, 8.0, 4.0)] { c.oval(x + dx, y - dy, radius, radius * 0.95, white) }
            block(w * 0.74, 5.4, 0, white)
            brim(w * 0.74, 1, Ramp(0xE4DFD3))
        case .topHat:
            let black = Ramp(0x34343E)
            block(w * 0.72, 10, 0, black)
            block(w * 0.72, 3.4, 1, Ramp(0xFF5B1F))
            brim(w + 1.2, 1, black)
        default: break
        }
    }
}
