import Foundation

/// Draws one pet, with its coat and what it's wearing, in every pose. Every pet is made of the same few shapes, so
/// each has every pose and everything fits all of them.
struct Artist {
    let pet: Companion
    let coat: Coat
    let outfit: [Wearable]

    func draw(_ pose: Companion.Pose, frame: Int) -> Canvas {
        let blinks = pose == .sit && frame == Self.blink
        let frame = pose == .walk || pose == .leap ? frame : frame % 2
        var c = Canvas(44 + Canvas.left, 34 + Canvas.above)
        if pet.isBird { drawBird(&c, pose, frame, blinks) } else { drawBeast(&c, pose, frame, blinks) }
        return c.outlined()
    }

    /// The frame it sits with its eyes shut.
    static let blink = 5

    // Ground is y 33.
    private var stripe: Ramp { Ramp(RGB(coat.base).mix(RGB(0x3A1420), 0.42).hex) }
    private func legs() -> Ramp {
        switch pet {
        case .fox: Ramp(coat.mark)
        case .panda, .cat: Ramp(coat.mark)
        case .redPanda: Ramp(coat.belly)
        case .dog: Ramp(coat.belly)
        default: Ramp(coat.base)
        }
    }

    private func drawBeast(_ c: inout Canvas, _ pose: Companion.Pose, _ f: Int, _ blinks: Bool) {
        let b = Ramp(coat.base)
        let y = Ramp(coat.belly)
        let m = Ramp(coat.mark)
        let leg = legs()
        switch pose {
        case .sit, .work:
            tailSit(&c, f, b, y, m)
            c.oval(20, 26, 7, 7, pet == .panda ? b : b)
            if pet == .hedgehog {
                spines(&c, 20, 19, 12, 12.5, m)
                c.oval(20, 26.5, 7, 6.3, b)
            }
            if pet == .panda { c.limb([(15, 21), (20, 20), (25, 21)], 3, 3, m) }
            c.oval(20, 27.5, pet == .frog ? 5.4 : 4.2, 5, pet == .redPanda ? Ramp(coat.belly) : y, only: true)
            if pet == .frog {
                c.oval(12, 30, 3.4, 2.6, b, edge: true)
                c.oval(28, 30, 3.4, 2.6, b, edge: true)
            }
            c.oval(16, 31.4, 2.7, 1.8, leg, edge: true)
            c.oval(24, 31.4, 2.7, 1.8, leg, edge: true)
            dressNeck(&c, 20, 21, width: 6.6)
            head(&c, 20, 13, side: false, shut: blinks)
            if pose == .work { laptop(&c, f, leg) }
        case .walk, .leap, .stretch:
            let down = pose == .stretch ? (f == 0 ? 5.0 : 4.0) : 0
            let bob = pose == .walk && f % 2 == 1 ? 1.0 : 0
            let low: Double = pet.isSmall ? 3 : 0
            tailSide(&c, f, bob, b, y, m)
            let swing: [Double] =
                pose == .leap
                ? [-5, -4, 5, 6]
                : pose == .stretch ? [0, 1, 6, 7] : [[-2, 2, 2, -2], [0, 0, 0, 0], [2, -2, -2, 2], [0, 0, 0, 0]][f % 4].map { Double($0) }
            let up = pose == .leap ? 2.5 : 0
            let far = Ramp(RGB(leg.base).mix(RGB(0x3A2350), 0.3).hex)
            func foot(_ x: Double, _ s: Double, _ r: Ramp, front: Bool) {
                let top = pet.isSmall ? 28.0 : 24 + (front ? down * 0.8 : 0)
                let s = pet.isSmall ? s * 0.8 : s
                c.limb([(x, top), (x + s * 0.5, (top + 32) / 2), (x + s, 31.8 - up)], 2.3, 1.7, r)
                c.oval(x + s + 0.7, 32 - up, 2.2, 1.5, r)
            }
            foot(pet.isSmall ? 13 : 11, swing[0], far, front: false)
            foot(pet.isSmall ? 21 : 23, swing[2], far, front: true)
            let lift = pet.isSmall && pose == .leap ? 2.0 : 0
            if pet.isSmall {
                c.oval(16.5, 24.6 - bob - lift + down * 0.2, 9.4, 7 - down * 0.2, b)
            } else {
                c.limb([(11, 22 - bob), (17, 22.5 - bob + down * 0.4), (24, 21.5 - bob + down)], 6, 5.6, b)
            }
            if pet == .hedgehog { spines(&c, 15, 23.5 - bob - lift, 12, 10.5, m) }
            if pet == .panda { c.limb([(23, 17 + down), (24, 27 + down * 0.6)], 3.4, 3, m) }
            if pet.isSmall {
                c.oval(17, 29.6 - bob - lift, 6.5, 2, y, only: true)
            } else {
                c.limb([(12, 26.5 - bob), (23, 26 - bob + down * 0.7)], 1.8, 1.8, pet == .redPanda ? Ramp(coat.belly) : y)
            }
            foot(pet.isSmall ? 11 : 9, swing[1], leg, front: false)
            foot(pet.isSmall ? 23 : 25, swing[3], leg, front: true)
            dressNeck(&c, pet.isSmall ? 23.5 : 26, 20.5 + low * 0.9 - bob - lift + (pet.isSmall ? down * 0.4 : down), width: 4.6)
            head(&c, pet.isSmall ? 27 : 30, 14.5 + low * 1.5 - bob - lift + (pet.isSmall ? down * 0.5 : down), side: true, shut: pose == .stretch)
        case .sleep:
            c.oval(24, 26 - Double(f) * 0.5, 12.5, 7 + Double(f) * 0.5, b)
            if pet == .hedgehog { spines(&c, 25, 25, 14, 9.5, m) }
            if pet == .panda { c.limb([(28, 30), (34, 30)], 3, 3, m) }
            if pet == .rabbit || pet == .hamster || pet == .frog || pet == .panda || pet == .hedgehog {
            } else {
                c.limb([(36, 27), (33, 31.4), (24, 31.6)], 2.8, 2.2, tailRamp(b, m), edge: true)
                tipSleep(&c, y, m)
            }
            head(&c, 13, 25, side: false, shut: true, curled: true)
            c.oval(20, 32, 2.6, 1.5, leg, edge: true)
        }
    }
    private func tailRamp(_ b: Ramp, _ m: Ramp) -> Ramp { pet == .cat ? m : b }
    private func tipSleep(_ c: inout Canvas, _ y: Ramp, _ m: Ramp) {
        if pet == .fox { c.oval(24, 31.6, 2.6, 2, y) }
        if pet == .redPanda { for x in [24.0, 29.5] { c.oval(x, 31.6, 1.3, 2.4, stripe, only: true) } }
    }
    private func tailSit(_ c: inout Canvas, _ f: Int, _ b: Ramp, _ y: Ramp, _ m: Ramp) {
        let w = f == 0 ? 0.0 : 1.5
        switch pet {
        case .cat: c.limb([(25, 30), (31, 30.5), (33, 26), (31.5 + w, 21)], 1.8, 1.5, m)
        case .dog: c.limb([(25, 30), (30, 28), (32 + w, 23)], 2, 1.3, b)
        case .fox:
            c.limb([(25, 30), (32, 29), (34 + w * 0.5, 22)], 2.4, 4, b)
            c.limb([(34 + w * 0.5, 21), (34.5 + w * 0.5, 17)], 3, 1, y)
        case .redPanda:
            c.limb([(25, 30), (32, 29), (34, 22), (33 + w, 17)], 2.6, 3.2, b)
            for (x, v) in [(30.5, 29.0), (34.0, 24.5), (33.8, 19.0)] { c.oval(x, v, 4, 1.2, stripe, only: true) }
        case .rabbit: c.oval(27.5, 29, 3, 3, y)
        default: break
        }
    }
    private func tailSide(_ c: inout Canvas, _ f: Int, _ bob: Double, _ b: Ramp, _ y: Ramp, _ m: Ramp) {
        let w = [0.0, 1.5, 0, -1.5][f % 4]
        switch pet {
        case .cat: c.limb([(7, 20 - bob), (3, 17), (3.5 + w, 10)], 1.8, 1.4, m)
        case .dog: c.limb([(7, 20 - bob), (3.5, 16), (2.5 + w, 12)], 2, 1.2, b)
        case .fox:
            c.limb([(9, 21 - bob), (4.5, 21 + w)], 2.6, 4, b)
            c.oval(2.4, 21 + w, 2.6, 2.8, y)
        case .redPanda:
            c.limb([(9, 20 - bob), (4.5, 16), (4.5 + w, 8)], 2.6, 3.2, b)
            for v in [15.0, 11.0, 7.0] { c.oval(4.6 + w * (16 - v) / 8, v, 4, 1.1, stripe, only: true) }
        case .rabbit: c.oval(6.4, 25 - bob, 2.8, 2.8, y)
        case .panda: c.oval(5.5, 23, 1.8, 1.8, b)
        case .hamster: c.oval(6.8, 27, 1.6, 1.4, m)
        default: break
        }
    }
    private func spines(_ c: inout Canvas, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ m: Ramp) {
        c.fill(m) { x, y in
            let a = (x - cx) / rx
            let b = (y - cy) / ry
            let ang = atan2(b, a)
            let jag = 0.88 + 0.12 * abs(sin(ang * 9))
            let d = (a * a + b * b).squareRoot()
            guard d <= jag, b < 0.55 else { return nil }
            return (Int(x) + Int(y) * 2) % 5 == 0 ? -0.9 : b * 0.8 - 0.05
        }
    }
    private func laptop(_ c: inout Canvas, _ f: Int, _ leg: Ramp) {
        c.box(11, 24, 18, 8, 0xC4CAD4)
        c.box(11, 24, 18, 1, 0xE9EDF2)
        c.box(11, 31, 18, 1, 0x969EAC)
        c.box(19, 27, 2, 2, 0xFFFFFF)
        c.box(8, 32, 24, 1, 0x7D8594)
        c.box(8, 32, 24, 1, 0xAEB6C2)
        c.oval(9.5, 31 - Double(f), 2, 1.5, leg, edge: true)
        c.oval(30.5, 30 + Double(f), 2, 1.5, leg, edge: true)
    }

    private func eye(_ c: inout Canvas, _ x: Int, _ y: Int, shut: Bool, _ iris: UInt32 = 0x2A1C2B) {
        if shut {
            c.set(x - 1, y + 1, 0x2A1C2B)
            c.set(x, y + 2, 0x2A1C2B)
            c.set(x + 1, y + 2, 0x2A1C2B)
            c.set(x + 2, y + 1, 0x2A1C2B)
            return
        }
        c.box(x, y, 2, 3, iris)
        c.set(x, y, 0xFFFFFF)
        if iris != 0x2A1C2B {
            c.set(x + 1, y + 1, 0x1A1420)
            c.set(x + 1, y, 0x1A1420)
        }
    }

    private func head(_ c: inout Canvas, _ hx: Double, _ hy: Double, side: Bool, shut: Bool, curled: Bool = false) {
        let b = Ramp(coat.base)
        let y = Ramp(coat.belly)
        let m = Ramp(coat.mark)
        let rx = side ? 7.6 : curled ? 8.4 : 9.4
        let ry = side ? 7 : curled ? 6.8 : 7.8
        let s = side ? 0.78 : curled ? 0.9 : 1
        let pink = Ramp(0xF2A7A0)
        let k = side ? 1.0 : 0
        func ear(_ d: Double, _ back: Bool) {
            let x = hx + d * 6 * s
            switch pet {
            case .cat, .fox:
                c.triangle((x - 3.6 * s, hy - 3), (x + 3.6 * s, hy - 3.5), (x + d * 2.4, hy - ry - 5.2), pet == .cat ? m : b, tone: back ? 0.9 : 0)
                c.triangle((x - 1.6 * s, hy - 4), (x + 1.8 * s, hy - 4), (x + d * 1.8, hy - ry - 2.4), pet == .cat ? pink : m)
            case .rabbit where side:
                let q = back ? 0.0 : 3.0
                c.limb([(hx - 3 + q, hy - 4), (hx - 6 + q, hy - ry - 3), (hx - 8 + q, hy - ry - 6)], 2.3, 1.7, b, edge: true)
                c.limb([(hx - 3.6 + q, hy - 6), (hx - 7.4 + q, hy - ry - 4.8)], 0.9, 0.8, m)
            case .rabbit:
                c.limb([(x - d * 2.4, hy - 4), (x - d * 1.2, hy - ry - 6)], 2.6, 2.1, b, edge: true)
                c.limb([(x - d * 2.4, hy - 6), (x - d * 1.3, hy - ry - 5.4)], 1.1, 0.9, m)
            case .hamster, .panda, .redPanda, .hedgehog:
                let r = pet == .hedgehog ? 2.4 : 3.3
                c.oval(x + d * 0.8, hy - ry + 1.2, r, r, pet == .panda ? m : pet == .redPanda ? y : b)
                if pet != .panda { c.oval(x + d * 0.8, hy - ry + 1.6, r * 0.5, r * 0.5, pet == .redPanda ? Ramp(coat.belly) : pink) }
                if pet == .redPanda {
                    c.oval(x + d * 0.8, hy - ry + 1.2, r, r, m)
                    c.oval(x + d * 0.4, hy - ry + 2, r * 0.55, r * 0.55, Ramp(coat.belly))
                }
            default: break
            }
        }
        if pet != .dog, pet != .frog {
            ear(side ? -0.75 : -1, side)
            if !side { ear(1, false) } else { ear(0.35, false) }
        }
        c.oval(hx, hy, rx, ry, b, edge: true)
        let e = Int(hx)
        let ey = Int(hy) - 1
        if pet == .frog {
            for d in side ? [0.35] : [-1.0, 1] {
                let x = hx + d * 5.4
                c.oval(x, hy - 6.2, 3.7, 3.6, b)
                if shut {
                    c.box(Int(x) - 2, Int(hy) - 6, 4, 1, 0x2A1C2B)
                } else {
                    c.oval(x, hy - 6.4, 2.4, 2.4, Ramp(0xFFFFFF), flat: true)
                    c.box(Int(x) - 1 + Int(k), Int(hy) - 8, 2, 3, 0x2A1C2B)
                }
            }
            c.oval(hx + k * 1.5, hy + 4, rx * 0.75, 3.6, y, only: true)
            for i in -4...4 { c.set(e + i + Int(k * 2), Int(hy) + 1 + (abs(i) < 3 ? 1 : 0), 0x35672F) }
            for d in side ? [1.0] : [-1.0, 1] { c.oval(hx + d * 6.4, hy + 1, 1.5, 1, Ramp(0xF19A8E), only: true, flat: true) }
            dressHead(&c, hx, hy - 6.4, half: rx * 0.86, top: 2.6, side: side)
            if !curled { dressEyes(&c, side ? [hx + 1.9] : [hx - 5.4, hx + 5.4], hy - 6.2, back: hx - 5, side: side, wide: 3.7) }
            return
        }
        // Markings, under the eyes.
        let mx = hx + k * 4.6
        switch pet {
        case .cat:
            c.oval(mx, hy + 2.6, side ? 4.4 : 5, 4.4, m, only: true)
            c.oval(mx, hy + 4.4, 3.4, 2.4, Ramp(RGB(coat.mark).mix(RGB(0xFFE0C0), 0.22).hex), only: true)
        case .dog:
            c.oval(hx + k * 3, hy - 3.4, 1.9, 5, y, only: true, flat: true)
            c.oval(mx, hy + 3.6, side ? 5 : 5.6, 4.2, y, only: true)
        case .fox:
            for d in side ? [1.0] : [-1.0, 1] { c.oval(hx + d * 5.6, hy + 4, 5, 4.4, y, only: true) }
            c.triangle((hx - 2 + k * 4, hy - 1), (hx + 2 + k * 4, hy - 1), (mx, hy + 5), b)
        case .rabbit: c.oval(mx, hy + 3.4, 4, 3.2, y, only: true)
        case .hamster:
            c.oval(mx, hy + 3.6, side ? 5.4 : 7.4, 4, y, only: true)
            c.oval(hx + k * 2, hy - 6, 1.6, 4, Ramp(0xB9713B), only: true)
        case .panda: for d in side ? [0.55] : [-1.0, 1] { c.oval(hx + d * 4.3, hy + 0.6, 2.8, 3.2, m, only: true) }
        case .redPanda:
            for d in side ? [0.6] : [-1.0, 1] {
                c.oval(hx + d * 5.6, hy + 2.8, 3.4, 2.8, m, only: true)
                c.oval(hx + d * 4.4, hy - 4, 1.9, 1.1, m, only: true)
            }
            c.oval(mx, hy + 4, 3, 2.6, m, only: true)
        case .hedgehog:
            if !side { c.fill(m, only: true) { x, y in y < hy - 3.6 + abs(sin(x * 1.3)) * 1.6 ? -0.2 : nil } }
            c.oval(mx, hy + 3, 4.4, 3.4, y, only: true)
        default: break
        }
        if side, pet != .hamster, pet != .rabbit, pet != .panda {
            let sn = pet == .cat ? Ramp(RGB(coat.mark).mix(RGB(0xFFE0C0), 0.12).hex) : pet == .redPanda ? m : y
            c.oval(hx + 7.2, hy + 3, pet == .fox || pet == .hedgehog ? 3.8 : 2.9, 2.5, sn)
        }
        if pet == .dog {
            for d in side ? [-0.35] : [-1.0, 1] {
                c.limb(
                    [(hx + d * (side ? 5 : 7.6), hy - 5), (hx + d * (side ? 7 : 9.8), hy + 0.5), (hx + d * (side ? 7 : 9.4), hy + 4)], 2.6, 2.9, m, edge: true)
            }
        }
        // Face.
        let iris: UInt32 = pet == .cat ? 0x3D8FD1 : 0x2A1C2B
        if side {
            eye(&c, e + 2, ey, shut: shut, iris)
        } else {
            let g = curled ? 4 : 5
            eye(&c, e - g, ey, shut: shut, iris)
            eye(&c, e + g - 2, ey, shut: shut, iris)
        }
        let nx = side ? Int(hx + ([.hamster, .rabbit, .panda].contains(pet) ? 6.6 : pet == .fox || pet == .hedgehog ? 10 : 9)) : e - 1
        let ny = Int(hy) + (side ? 1 : 2)
        let nose: UInt32 = [.cat, .rabbit, .hamster].contains(pet) ? 0xE98C8C : 0x2A1C2B
        c.box(nx, ny, 2, 1, nose)
        if !side {
            c.set(nx, ny + 1, nose)
            c.set(nx + 1, ny + 1, nose)
            let l: UInt32 = pet == .cat ? 0x4A2E2C : 0x7A5248
            c.set(nx - 1, ny + 3, l)
            c.set(nx, ny + 2, l)
            c.set(nx + 1, ny + 2, l)
            c.set(nx + 2, ny + 3, l)
        } else {
            c.set(nx, ny + 1, nose)
        }
        if pet != .panda, pet != .cat, !side { for d in [-1.0, 1] { c.oval(hx + d * 6.6 * s, hy + 3, 1.4, 0.9, Ramp(0xF19A8E), only: true, flat: true) } }
        if !curled { dressEyes(&c, side ? [hx + 3] : [hx - 4, hx + 4], hy + 0.5, back: hx - 5, side: side, wide: 3.1) }
        dressHead(&c, hx, hy, half: rx * 0.8, top: ry * 0.62, side: side)
    }

    private func drawBird(_ c: inout Canvas, _ pose: Companion.Pose, _ f: Int, _ blinks: Bool) {
        let b = Ramp(coat.base)
        let y = Ramp(coat.belly)
        let m = Ramp(coat.mark)
        let orange = Ramp(0xF2923A)
        let wing =
            pet == .parrot || pet == .owl
            ? m : pet == .duck ? Ramp(RGB(coat.base).mix(RGB(0x8A4A10), 0.18).hex) : Ramp(RGB(coat.base).mix(RGB(0x101528), 0.3).hex)
        func beakFront(_ x: Double, _ v: Double) {
            switch pet {
            case .duck: c.oval(x, v + 0.6, 3.6, 1.7, orange, edge: true)
            case .parrot: c.oval(x, v + 0.6, 1.9, 2.4, orange, edge: true)
            default: c.triangle((x - 2, v - 0.6), (x + 2, v - 0.6), (x, v + 2.4), orange)
            }
        }
        switch pose {
        case .sit, .work, .stretch, .sleep:
            let shut = pose == .sleep
            let puff = shut ? 0.8 + Double(f) * 0.4 : 0
            let up = pose == .stretch
            if pet == .parrot { c.limb([(20, 28), (20, 32.4)], 2.6, 2, m) }
            for d in [-1.0, 1] { c.oval(20 + d * 3.4, 32, 2.5, 1.3, orange) }
            c.oval(20, 23 + puff * 0.3, 8.6 + puff, 9, b)
            c.oval(20, 13 + puff, 8, 7.6, b)
            c.oval(20, 25, 5.8 + puff, 6.8, pet == .parrot ? Ramp(RGB(coat.base).mix(RGB(0xFFF6C8), 0.35).hex) : y, only: true)
            if pet == .owl {
                for (x, v) in [(17, 23), (22, 23), (19, 26), (24, 26), (16, 26), (21, 29)] {
                    c.set(x, v, 0xA57F5E)
                    c.set(x + 1, v + 1, 0xA57F5E)
                }
            }
            face(&c, 20, 13 + puff, shut || blinks, y, m)
            if !shut { dressEyes(&c, [16, 24], 13.5, back: 0, side: false, wide: 3.1) }
            beakFront(20, 14.5 + puff)
            if !shut { dressNeck(&c, 20, 21.5, width: 7) }
            dressHead(&c, 20, 13 + puff, half: 7.4, top: 4.6, side: false)
            for d in [-1.0, 1] {
                let raise = up && (d < 0) == (f % 2 == 0)
                c.limb(
                    raise
                        ? [(20 + d * 7, 21), (20 + d * 12, 15), (20 + d * 14, 9)]
                        : up ? [(20 + d * 7, 20), (20 + d * 12, 21), (20 + d * 15, 20)] : [(20 + d * 7.6, 19), (20 + d * 9, 24), (20 + d * 7.6, 28)], 2.8, 1.5,
                    wing, edge: true)
            }
            if pose == .work { laptop(&c, f, wing) }
        case .walk, .leap:
            let fly = pose == .leap
            let up = fly ? 4.0 : 0
            let bob = !fly && f % 2 == 1 ? 1.0 : 0
            let s = [[-2.5, 2.5], [0, 0], [2.5, -2.5], [0, 0]][f % 4]
            if !fly {
                for i in 0...1 {
                    c.limb([(20, 28), (20 + s[i] * 0.6, 31)], 1.1, 1.1, orange)
                    c.oval(21 + s[i], 32.2, 2.7, 1.2, orange)
                }
            } else {
                c.limb([(16, 26), (12, 28.5)], 1.2, 1.4, orange)
            }
            if pet == .parrot {
                c.limb([(14, 24 - up), (7, 30 - up * 0.6)], 3, 1.6, m)
            } else if pet != .penguin {
                c.limb([(13, 24 - up), (8, 21.5 - up)], 3, 1.2, b)
            } else {
                c.limb([(14, 28 - up), (10.5, 30 - up)], 2, 1, b)
            }
            let tall = pet == .penguin || pet == .owl
            // Down through the middle and back up, the far one a little ahead of it.
            let beat = [[(12.0, -7.0), (7.0, -12.0)], [(11.0, -3.0), (4.5, -4.0)], [(12.0, 4.0), (7.0, 8.5)], [(11.0, -1.0), (4.5, 0.5)]][f % 4]
            if fly, pet.canFly, f % 4 != 2 {
                let far = Ramp(RGB(wing.base).mix(RGB(0x3A2350), 0.3).hex), wy = 20 - up
                c.limb([(20, wy), (16, wy + beat[0].1), (12.5, wy + beat[1].1)], 3.2, 1.3, far)
            }
            if tall {
                c.oval(20, 23 - bob - up, 7.6, 8.6, b)
                c.oval(23, 24.5 - bob - up, 4.8, 6.6, y, only: true)
            } else {
                c.limb([(16, 24 - bob - up), (22, 22 - bob - up)], 6.4, 7, b)
                c.oval(23.5, 25 - bob - up, 5, 4.6, pet == .parrot ? Ramp(RGB(coat.base).mix(RGB(0xFFF6C8), 0.35).hex) : y, only: true)
            }
            let hx = tall ? 21.5 : 25.5
            let hy = 13 - bob - up
            c.oval(hx, hy, 7, 6.8, b)
            faceSide(&c, hx, hy, y, m)
            switch pet {
            case .duck: c.limb([(hx + 6.5, hy + 1.6), (hx + 10.5, hy + 2.2)], 1.8, 1.4, orange, edge: true)
            case .parrot: c.limb([(hx + 6, hy), (hx + 8.6, hy + 1.4), (hx + 8.2, hy + 4.4)], 2, 0.9, orange, edge: true)
            default: c.triangle((hx + 5.6, hy - 0.6), (hx + 5.6, hy + 3), (hx + 10, hy + 1.6), orange)
            }
            dressEyes(&c, [hx + 3], hy + 0.5, back: hx - 4, side: true, wide: 3.1)
            dressNeck(&c, hx - 0.5, hy + 7, width: 5.2)
            dressHead(&c, hx, hy, half: 6.4, top: 4.2, side: true)
            let wy = 21 - bob - up
            if fly {
                c.limb([(18, wy), (beat[0].0, wy + beat[0].1), (beat[1].0, wy + beat[1].1)], 3.6, 1.4, wing, edge: true)
            } else {
                c.limb([(19, wy), (15, wy + 4), (11.5, wy + 6)], 3.6, 1.4, wing, edge: true)
            }
        }
    }
    private func face(_ c: inout Canvas, _ x: Double, _ v: Double, _ shut: Bool, _ y: Ramp, _ m: Ramp) {
        let e = Int(x)
        let h = Int(v)
        switch pet {
        case .penguin: for d in [-1.0, 1] { c.oval(x + d * 3.4, v + 1, 3.9, 4.6, y, only: true, flat: true) }
        case .owl:
            for d in [-1.0, 1] {
                c.triangle((x + d * 3, v - 5), (x + d * 8, v - 3), (x + d * 7.4, v - 10.5), Ramp(coat.base))
                c.oval(x + d * 3.7, v, 4, 4.2, y, only: true, flat: true)
            }
        case .parrot:
            c.oval(x, v + 1, 6.4, 5, y, only: true)
            c.limb([(x, v - 7), (x - 0.6, v - 11)], 1.5, 0.9, Ramp(0xEB5545))
            c.limb([(x + 1, v - 6.5), (x + 3, v - 9.6)], 1.3, 0.8, Ramp(0xEB5545))
        case .duck: c.limb([(x, v - 7), (x + 1.6, v - 10)], 1.2, 0.7, Ramp(coat.base))
        default: break
        }
        if pet == .owl, !shut {
            for d in [-4, 2] {
                c.box(e + d, h - 1, 3, 4, 0xF5B83D)
                c.box(e + d + (d < 0 ? 1 : 0), h - 1, 2, 3, 0x2A1C2B)
                c.set(e + d + (d < 0 ? 1 : 0), h - 1, 0xFFFFFF)
            }
        } else {
            eye(&c, e - 5, h - 1, shut: shut)
            eye(&c, e + 3, h - 1, shut: shut)
        }
        if pet == .duck || pet == .penguin || pet == .parrot {
            for d in [-1.0, 1] { c.oval(x + d * 5.6, v + 3.2, 1.4, 0.9, Ramp(0xF19A8E), only: true, flat: true) }
        }
    }
    private func faceSide(_ c: inout Canvas, _ x: Double, _ v: Double, _ y: Ramp, _ m: Ramp) {
        let e = Int(x)
        let h = Int(v)
        switch pet {
        case .penguin: c.oval(x + 3.4, v + 1.4, 4, 4.4, y, only: true, flat: true)
        case .owl:
            c.triangle((x - 4, v - 5), (x, v - 5), (x - 3.4, v - 10), Ramp(coat.base))
            c.oval(x + 3, v, 4, 4.2, y, only: true, flat: true)
        case .parrot:
            c.oval(x + 3, v + 1, 5, 4.6, y, only: true)
            c.limb([(x - 1, v - 6), (x - 4, v - 9.5)], 1.6, 0.9, Ramp(0xEB5545))
        case .duck: c.limb([(x - 1, v - 6), (x - 3, v - 9)], 1.2, 0.7, Ramp(coat.base))
        default: break
        }
        eye(&c, e + 2, h - 1, shut: false)
    }
}
