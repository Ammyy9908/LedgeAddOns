/// Who can live on the desktop. `Artist` draws them, each in the same poses.
public enum Companion: String, CaseIterable, Codable, Sendable {
    // The first three were here first.
    case cat, dog, parrot, fox, rabbit, hamster, panda, redPanda, hedgehog, frog, penguin, duck, owl

    public enum Pose: CaseIterable, Sendable {
        case sit, walk, work, leap, sleep, stretch
        /// How many pictures it takes before it repeats.
        public var frames: Int { switch self { case .walk, .leap: 4; case .sit: Artist.blink + 3; default: 2 } }
    }

    var isBird: Bool { [.parrot, .penguin, .duck, .owl].contains(self) }
    /// A penguin tries, but no.
    public var canFly: Bool { isBird && self != .penguin }
    /// Low to the ground, with short legs.
    var isSmall: Bool { [.rabbit, .hamster, .hedgehog, .frog].contains(self) }

    public var defaultName: String {
        switch self {
        case .cat: "Miso"
        case .dog: "Biscuit"
        case .parrot: "Pip"
        case .fox: "Ember"
        case .rabbit: "Clover"
        case .hamster: "Peanut"
        case .panda: "Bao"
        case .redPanda: "Maple"
        case .hedgehog: "Bramble"
        case .frog: "Moss"
        case .penguin: "Pebble"
        case .duck: "Puddle"
        case .owl: "Dusk"
        }
    }

    public var kind: String { self == .redPanda ? "Red panda" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// What it says when it's stroked.
    public var purr: String {
        switch self {
        case .cat: "Purrr."
        case .dog: "Woof!"
        case .parrot: "Chirp!"
        case .fox: "Yip!"
        case .rabbit: "Thump thump."
        case .hamster: "Squeak!"
        case .panda: "Mmm."
        case .redPanda: "Chitter!"
        case .hedgehog: "Snuffle."
        case .frog: "Ribbit!"
        case .penguin: "Honk!"
        case .duck: "Quack!"
        case .owl: "Hoo hoo."
        }
    }

    /// Whether it sits with its eyes shut in this frame, which shouldn't last.
    public func blinks(at frame: Int) -> Bool { frame % Pose.sit.frames == Artist.blink }

    /// Every pose faces right when it has a side.
    public func sprite(_ pose: Pose, frame: Int = 0, coat: Int = 0, wearing: [Wearable] = []) -> Sprite {
        let artist = Artist(pet: self, coat: coats.indices.contains(coat) ? coats[coat] : coats[0], outfit: wearing)
        // As tall as the pose's tallest frame, so what's over its head doesn't bob with it.
        let frame = frame % pose.frames, drawn = (0..<(pose == .walk || pose == .leap ? 4 : 2)).map { artist.draw(pose, frame: $0) }
        let top = drawn.map(\.emptyRows).min() ?? 0
        return Sprite(drawn.indices.contains(frame) ? drawn[frame] : artist.draw(pose, frame: frame), from: top)
    }

    // MARK: Food

    public enum Treat: Sendable {
        case fish, bone, seeds, berries, carrot, bamboo, fly

        public var words: String {
            switch self {
            case .fish: "A little fish, nice."
            case .bone: "A little bone, nice."
            case .seeds: "A few seeds, nice."
            case .berries: "A few berries, nice."
            case .carrot: "A little carrot, nice."
            case .bamboo: "A bit of bamboo, nice."
            case .fly: "Got it."
            }
        }

        public var picture: Sprite {
            switch self {
            case .fish: Sprite(rows: ["..bbbb..b", ".bbbbbbbb", "bkbbbbbb.", ".bbbbbbbb", "..bbbb..b"], palette: ["b": 0x6FB7E9, "k": 0x1E1512])
            case .bone: Sprite(rows: ["ww....ww", "wwwwwwww", ".wwwwww.", "wwwwwwww", "ww....ww"], palette: ["w": 0xFFF6E6])
            case .seeds: Sprite(rows: [".ss..ss.", ".ss..ss.", "........", "...ss...", "...ss..."], palette: ["s": 0xF2C14E])
            case .berries: Sprite(rows: ["...g....", "..rgrr..", ".rrrrlr.", ".rlrrrr.", "..rr.rr."], palette: ["r": 0xD6455D, "l": 0xF59AAA, "g": 0x5CA84A])
            case .carrot: Sprite(rows: ["......g.g", ".....oog.", "...ooodgg", ".oodoo...", "ooo......"], palette: ["o": 0xF2862E, "d": 0xCC6418, "g": 0x5CB84A])
            case .bamboo: Sprite(rows: ["gg...gl.", ".ggggl..", "...gldd.", "..gl..gg", ".gl....."], palette: ["g": 0x6DB04A, "l": 0xA6D67A, "d": 0x4A8A38])
            case .fly: Sprite(rows: ["ww..ww", ".wwww.", "..kk..", ".kkkk.", "..kk.."], palette: ["w": 0xD8E8F4, "k": 0x3A3844])
            }
        }
    }

    public var treat: Treat {
        switch self {
        case .cat, .penguin: .fish
        case .dog: .bone
        case .parrot, .hamster, .duck: .seeds
        case .fox, .hedgehog: .berries
        case .rabbit: .carrot
        case .panda, .redPanda: .bamboo
        case .frog, .owl: .fly
        }
    }

    public static let heart = Sprite(rows: [".pp.pp.", "ppppppp", "ppppppp", ".ppppp.", "..ppp..", "...p..."], palette: ["p": 0xFF6B81])
    public static let snooze = Sprite(rows: ["zzzzzz", "zzzzzz", "...zz.", "..zz..", ".zz...", "zzzzzz", "zzzzzz"], palette: ["z": 0x8FC7FF])
    public static let glass = Sprite(rows: ["g....g", "gwwwwg", "gbbbbg", "gbbbbg", ".gbbg.", ".gggg."], palette: ["g": 0xDCEBF5, "w": 0xBFE3FA, "b": 0x5AA9E6])
}
