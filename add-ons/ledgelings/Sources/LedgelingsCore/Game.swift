import CoreGraphics

/// What there is to play.
public enum Game: String, CaseIterable, Sendable {
    case toy, fetch, yarn, hide, pointer

    public func title(for pet: Companion) -> String {
        switch self { case .toy: pet.toyName; case .fetch: "Fetch"; case .yarn: "Yarn ball"; case .hide: "Hide and seek"; case .pointer: "Catch me" }
    }
    public var detail: String {
        switch self {
        case .toy: "Throw it up high"
        case .fetch: "Throw it far"
        case .yarn: "Set it rolling"
        case .hide: "Click it to find it"
        case .pointer: "Move the pointer"
        }
    }
    public var opening: String {
        switch self { case .toy, .fetch, .yarn: "Throw it!"; case .hide: "Count to five."; case .pointer: "Better start running." }
    }
    public func picture(for pet: Companion) -> Sprite {
        switch self { case .toy: pet.toy; case .fetch: Self.ball; case .yarn: Self.wool; case .hide: Self.eyes; case .pointer: Self.arrow }
    }
    /// There's something to throw.
    public var hasToy: Bool { self == .toy || self == .fetch || self == .yarn }
}

/// One game, from the first throw to the last. In points and seconds, from the ground up; `size` is how wide the pet is.
public struct Round: Equatable, Sendable {
    public let game: Game
    public private(set) var x: CGFloat
    public private(set) var hop: CGFloat = 0
    public private(set) var toy: CGPoint?
    public private(set) var facesLeft = false
    public private(set) var isMoving = false
    /// The pointer has the toy, and the person is about to throw it.
    public private(set) var isHeld: Bool
    /// Throws so far.
    public private(set) var goes = 0
    /// Out of sight at the edge, waiting to be found.
    public private(set) var isHidden = false
    /// What it says once it's over.
    public private(set) var ending: String?

    /// How long anything in it may take, a throw included.
    static let longest = 25.0
    public static let throwsEach = 3
    private let size: CGFloat, home: CGFloat
    private var wings: Wings?
    private var velocity = CGVector.zero
    private var rise: CGFloat = 0
    private var seconds = 0.0
    private var since = 0.0
    /// When it may next bat, jump or set off.
    private var ready: Double
    private var hits = 0
    private var landed = false
    private var carries = false
    private var found = false

    public init(_ game: Game, x: CGFloat, size: CGFloat, flies: Bool = false) {
        (self.game, self.x, self.size, home, isHeld) = (game, x, max(size, 1), x, game.hasToy)
        ready = game == .pointer ? 1.5 : 0
        // Batting yarn is done on foot.
        if flies, game != .yarn { wings = Wings(x: x, to: CGPoint(x: x, y: 0), cruise: game == .toy ? 0 : size * 1.2, fastest: size * (game == .toy ? 9 : 5)) }
    }

    /// Clicked: found, or the pointer came to it. False when that isn't part of the game.
    public mutating func click() -> Bool {
        if isHidden { (isHidden, found) = (false, true); return true }
        if game == .pointer { ending = "Got you!"; return true }
        return false
    }

    /// Lets go of the toy at the pointer's speed. Hardly moving, it's a gentle toss towards the side with more room.
    public mutating func letGo(_ speed: CGVector, between walls: ClosedRange<CGFloat>) {
        guard isHeld, let toy else { return }
        (isHeld, landed, since, ready) = (false, false, seconds, seconds + 0.25)
        goes += 1
        let most = Flight.fastest
        velocity = hypot(speed.dx, speed.dy) < size * 2
            ? CGVector(dx: toy.x - walls.lowerBound > walls.upperBound - toy.x ? -size * 4 : size * 4, dy: size * 5)
            : CGVector(dx: min(max(speed.dx, -most), most), dy: min(max(speed.dy, -most), most))
    }

    /// Moves it on. `edge` is where it hides, and `pointer` is nil when that's on another screen.
    public mutating func step(_ time: Double, between walls: ClosedRange<CGFloat>, under ceiling: CGFloat, edge: CGFloat, pointer: CGPoint?) {
        guard ending == nil else { return }
        let time = min(time, 1 / 15)
        seconds += time
        isMoving = false
        if isHeld {
            toy = pointer
            if let pointer, abs(pointer.x - x) > size * 0.3 { facesLeft = pointer.x < x }
        } else {
            switch game {
            case .toy, .fetch: if carries { bringsBack(to: pointer, walls) } else { goesAfterIt() }
            case .yarn: bats(walls)
            case .hide: hides(walls, edge)
            case .pointer: chases(pointer, walls)
            }
        }
        move(CGFloat(time), walls, ceiling, edge)
        if seconds - since > Self.longest, ending == nil { ending = game == .hide ? "I win." : isHeld ? "Maybe later." : "That's enough for now." }
    }

    // MARK: The games

    /// Its own toy it catches in the air if it can. A ball it lets bounce first.
    private mutating func goesAfterIt() {
        guard let toy, seconds > ready else { return }
        let near = abs(toy.x - x) < size * 0.4
        if game == .toy, !landed {
            // Those that fly go where it will be by the time they're there.
            let ahead = wings == nil ? 0 : min(0.6, hypot(toy.x - x, toy.y - hop) / (size * 7))
            let y = toy.y + velocity.dy * ahead - size * 7 * ahead * ahead
            head(for: CGPoint(x: toy.x + velocity.dx * ahead, y: max(0, y - size * 0.35)))
            if wings == nil, velocity.dy < 0, near, toy.y < size * 2, hop == 0 { rise = size * 5 }
            if near, velocity.dy < 0 || wings != nil, abs(toy.y - hop - size * 0.35) < size * 0.45 { take(caught: true) }
        } else {
            // Low over the ground, then down to it.
            head(for: CGPoint(x: toy.x, y: 0))
            if near, landed, toy.y < size * 0.5, hop < size * 0.5, abs(velocity.dx) < size * 4 { take(caught: false) }
        }
    }

    private mutating func take(caught: Bool) { (carries, since) = (true, seconds); if caught { hits += 1 } }

    private mutating func bringsBack(to pointer: CGPoint?, _ walls: ClosedRange<CGFloat>) {
        // To the hand if it can fly that high, or under it.
        let spot = CGPoint(x: min(max(pointer?.x ?? home, walls.lowerBound), walls.upperBound), y: wings == nil ? 0 : max(0, (pointer?.y ?? 0) - size * 0.5))
        head(for: spot)
        guard abs(spot.x - x) < size * 0.3, wings == nil || abs(spot.y - hop) < size * 0.4 else { return }
        (carries, toy, since) = (false, nil, seconds)
        guard goes == Self.throwsEach else { return isHeld = true }
        ending = game == .fetch ? "Good arm." : hits == Self.throwsEach ? "Three out of three." : hits == 0 ? "I'll get it next time." : "\(hits) out of \(Self.throwsEach)."
    }

    private mutating func bats(_ walls: ClosedRange<CGFloat>) {
        guard let toy, seconds > ready else { return }
        head(for: CGPoint(x: toy.x, y: 0))
        guard abs(toy.x - x) < size * 0.45, toy.y < size * 0.6 else { return }
        hits += 1
        if hits > 5 { ending = "All wound up." } else {
            // On the way it's going, unless there's a wall there.
            let left = toy.x - walls.lowerBound, right = walls.upperBound - toy.x
            let goesLeft = min(left, right) < size * 3 ? left > right : facesLeft
            velocity = CGVector(dx: goesLeft ? -size * 5.5 : size * 5.5, dy: size * 2)
            (rise, ready) = (size * 3, seconds + 0.6)
        }
    }

    private mutating func hides(_ walls: ClosedRange<CGFloat>, _ edge: CGFloat) {
        if found {
            let inside = min(max(x, walls.lowerBound), walls.upperBound)
            head(for: CGPoint(x: inside, y: 0))
            if abs(inside - x) < 1 { ending = "You found me!" }
        } else if !isHidden {
            head(for: CGPoint(x: edge, y: 0))
            if abs(edge - x) < 1, hop == 0 { isHidden = true; facesLeft.toggle() }
        }
    }

    private mutating func chases(_ pointer: CGPoint?, _ walls: ClosedRange<CGFloat>) {
        if seconds > 14 { ending = "Too quick for me."; return }
        guard let pointer, seconds > ready else { return }
        head(for: CGPoint(x: min(max(pointer.x, walls.lowerBound), walls.upperBound), y: max(0, pointer.y - size * 0.4)))
        guard abs(pointer.x - x) < size * 0.45 else { return }
        if pointer.y <= hop + size * 0.8 { ending = "Got you!" } else if wings == nil, hop == 0 { (rise, ready) = (size * 5.5, seconds + 0.9) }
    }

    // MARK: Moving

    private var goal: CGPoint?
    private mutating func head(for spot: CGPoint) { goal = spot }

    private mutating func move(_ time: CGFloat, _ walls: ClosedRange<CGFloat>, _ ceiling: CGFloat, _ edge: CGFloat) {
        if var wings {
            // Where it hides is past the walls.
            let room = min(walls.lowerBound, edge)...max(walls.upperBound, edge)
            wings.goal = goal ?? CGPoint(x: x, y: 0)
            if goal != nil || hop > 0 {
                _ = wings.step(Double(time), between: game == .hide ? room : walls, under: ceiling)
                if abs(wings.velocity.dx) > size * 0.3 { facesLeft = wings.velocity.dx < 0 }
                isMoving = goal != nil && abs(wings.x - x) > 0.5
                (x, hop) = (wings.x, wings.height)
            }
            self.wings = wings
        } else {
            if let goal {
                let far = goal.x - x, most = size * 5 * time
                if abs(far) > size * 0.03 { facesLeft = far < 0; isMoving = true }
                x += min(max(far, -most), most)
            }
            if rise != 0 || hop > 0 {
                rise -= size * 14 * time
                hop = max(0, hop + rise * time)
                if hop == 0 { rise = 0 }
            }
        }
        goal = nil
        guard var toy, !isHeld else { return }
        if carries {
            self.toy = CGPoint(x: x + (facesLeft ? -size : size) * 0.32, y: hop + size * 0.2)
            return
        }
        velocity.dy -= size * 14 * time
        toy.x += velocity.dx * time
        toy.y += velocity.dy * time
        if toy.y > ceiling { toy.y = ceiling; velocity.dy = min(0, velocity.dy) }
        if toy.y <= 0 {
            (toy.y, landed) = (0, true)
            // Down to a roll once the bounces get small.
            velocity.dy = velocity.dy < -size * 1.5 ? -velocity.dy * 0.5 : 0
            velocity.dx *= velocity.dy > 0 ? 0.75 : 1 - min(1, 0.9 * time)
        }
        if !walls.contains(toy.x) {
            toy.x = min(max(toy.x, walls.lowerBound), walls.upperBound)
            velocity.dx *= -0.6
        }
        self.toy = toy
    }
}

// MARK: The toys

extension Game {
    static let ball = Sprite(rows: ["..yyyy..", ".ylyywy.", "ylyyywyy", "yyyywyyy", "yywwyyyy", "wwyyyyyd", ".yyyydd.", "..dddd.."], palette: ["y": 0xD9E84A, "l": 0xF3FA9E, "w": 0xFFFFFF, "d": 0xA9B82C])
    static let wool = Sprite(rows: ["...pppp...", "..pdpplp..", ".pdpplppd.", ".dpplppdp.", ".pplppdpp.", ".plppdppl.", "..ppdppl..", "...dppp..p", ".........p", "......ppp."], palette: ["p": 0xE8688A, "d": 0xB8405F, "l": 0xFBA9BC])
    static let eyes = Sprite(rows: [".www...www.", "wwwww.wwwww", "wwkkw.wwkkw", "wwkkw.wwkkw", "wwwww.wwwww", ".www...www."], palette: ["w": 0xFFFFFF, "k": 0x1E1512])
    static let arrow = Sprite(rows: ["w......", "ww.....", "www....", "wwww...", "wwwww..", "wwwwww.", "wwwwwww", "wwww...", "w..ww..", "...ww.."], palette: ["w": 0xFFFFFF])
}

extension Companion {
    public var toyName: String {
        switch self {
        case .cat: "Feather"
        case .dog: "Slipper"
        case .parrot: "Keys"
        case .fox: "Odd sock"
        case .rabbit: "Daisy"
        case .hamster: "Walnut"
        case .panda: "Old tyre"
        case .redPanda: "Acorn"
        case .hedgehog: "Apple"
        case .frog: "Lily pad"
        case .penguin: "Snowball"
        case .duck: "Toy boat"
        case .owl: "Paper plane"
        }
    }

    public var toy: Sprite {
        switch self {
        case .cat: Sprite(rows: [".......tt", ".....tttt", "....ttwt.", "...ttwtt.", "..ttwttt.", ".ttwttt..", ".twttt...", ".w.......", "w........"], palette: ["t": 0x4FB6C9, "w": 0xE6F7FA])
        case .dog: Sprite(rows: [".......rrr.", "......rrrrr", ".wwwwrrrrrr", "wddddrrrrrr", "bbbbbbbbbbb"], palette: ["r": 0xC94B4B, "w": 0xFFF1D6, "d": 0x8A3030, "b": 0x7A5238])
        case .parrot: Sprite(rows: ["..yyyy...", ".y....y..", ".y....y..", "..yyyy...", "...yy.ss.", "...yy.ss.", "...yyyss.", "...yy.sss", "...yyyss."], palette: ["y": 0xF0B93A, "s": 0xC3CCD6])
        case .fox: Sprite(rows: ["rrrrr...", "wwwww...", "ggggg...", "ggggg...", "ggggggg.", "gggggggr", "ggggggrr", ".gggggr."], palette: ["g": 0x6FA46A, "w": 0xFFF1D6, "r": 0xD9694B])
        case .rabbit: Sprite(rows: ["..ww.ww..", ".www.www.", "wwwyyywww", "..yyyyy..", "wwwyyywww", ".www.www.", "..wwgww..", "....g....", "...gg...."], palette: ["w": 0xFFFFFF, "y": 0xF5C63C, "g": 0x5CA84A])
        case .hamster: Sprite(rows: ["...bbbb...", ".bblbbdbb.", "bblbbdbblb", "bbbbddbbbb", "blbbdbbbbb", ".bbbddblb.", "..bbbdbb.."], palette: ["b": 0xC08A4E, "l": 0xE3B77E, "d": 0x85572B])
        case .panda: Sprite(rows: ["..kkkkkk..", ".kkgkkgkk.", "kkk....kkk", "kg......gk", "kk......kk", "kg......gk", "kkk....kkk", ".kkgkkgkk.", "..kkkkkk.."], palette: ["k": 0x4B4B57, "g": 0x85859A])
        case .redPanda: Sprite(rows: ["....d...", "..dddd..", ".dbdbdd.", "ddbdbddd", ".tttttt.", ".tltttt.", ".tltttt.", "..tttt..", "...tt..."], palette: ["d": 0x7A5230, "b": 0x9C6E42, "t": 0xD39A4E, "l": 0xF1C988])
        case .hedgehog: Sprite(rows: ["....d.g..", "....dgg..", ".rrrdrrr.", "rlrrrrrrr", "rlrrrrrrr", "rrrrrrrrr", "rrrrrrrrr", ".rrrrrrr.", "..rr.rr.."], palette: ["r": 0xD94343, "l": 0xF7A5A0, "d": 0x6B4426, "g": 0x67B04E])
        case .frog: Sprite(rows: ["...ggggg....", ".gglgggg....", "ggglggg..pp.", "gggglg..pwwp", "gllllllgpyyp", ".ggggggggpp.", "...gggggg..."], palette: ["g": 0x59A84C, "l": 0x9BD67F, "p": 0xF59AB5, "w": 0xFFE3EC, "y": 0xF5C63C])
        case .penguin: Sprite(rows: ["..wwww..", ".wwwwww.", "wwwwwwww", "wwwwwwws", "wwwwwwss", "wwwwwwss", ".wwwsss.", "..ssss.."], palette: ["w": 0xF7FBFF, "s": 0xBFD6EA])
        case .duck: Sprite(rows: ["....m.....", "....mrr...", "....mrrrr.", "....mrr...", "....m.....", "bbbbbbbbbb", ".wwwwwwww.", "..bbbbbb.."], palette: ["m": 0x8A5F3C, "r": 0xE2574C, "b": 0x3F7FC4, "w": 0xFFFFFF])
        case .owl: Sprite(rows: ["ww.........", ".wwww......", ".wwwwwww...", "..wwwwwwwww", "..ssssss...", "..sww......", "..s........"], palette: ["w": 0xFDFDFB, "s": 0xB9C6D4])
        }
    }
}
