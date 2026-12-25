/// Who can live on the desktop. Each has the same poses, drawn 15 pixels tall.
public enum Companion: String, CaseIterable, Codable, Sendable {
    case cat, dog, parrot

    public enum Pose: CaseIterable, Sendable { case sit, walk, work, leap, sleep }

    public var defaultName: String { switch self { case .cat: "Miso"; case .dog: "Biscuit"; case .parrot: "Pip" } }
    public var kind: String { switch self { case .cat: "Cat"; case .dog: "Dog"; case .parrot: "Parrot" } }
    public var treatName: String { switch self { case .cat: "fish"; case .dog: "bone"; case .parrot: "seeds" } }
    /// What it says when it's stroked.
    public var purr: String { switch self { case .cat: "Purrr."; case .dog: "Woof!"; case .parrot: "Chirp!" } }

    /// Every pose has two frames. Walking and leaping face right.
    public func sprite(_ pose: Pose, frame: Int = 0) -> Sprite {
        Sprite(rows: self == .parrot ? parrot(pose, frame % 2) : fourLegged(pose, frame % 2), palette: palette)
    }

    public var treat: Sprite {
        switch self {
        case .cat: Sprite(rows: ["..bbbb..b", ".bbbbbbbb", "bkbbbbbb.", ".bbbbbbbb", "..bbbb..b"], palette: ["b": 0x6FB7E9, "k": 0x1E1512])
        case .dog: Sprite(rows: ["ww....ww", "wwwwwwww", ".wwwwww.", "wwwwwwww", "ww....ww"], palette: ["w": 0xFFF6E6])
        case .parrot: Sprite(rows: [".ss..ss.", ".ss..ss.", "........", "...ss...", "...ss..."], palette: ["s": 0xF2C14E])
        }
    }

    public static let heart = Sprite(rows: [".pp.pp.", "ppppppp", "ppppppp", ".ppppp.", "..ppp..", "...p..."], palette: ["p": 0xFF6B81])
    public static let snooze = Sprite(rows: ["zzzzzz", "zzzzzz", "...zz.", "..zz..", ".zz...", "zzzzzz", "zzzzzz"], palette: ["z": 0x8FC7FF])

    /// Coat, ears or markings, chest, eyes, nose, inner ear, collar, feet, tail, and the laptop.
    var palette: [Character: UInt32] {
        var colours: [Character: UInt32] = ["g": 0xA9B2BF, "l": 0xFFFFFF, "s": 0x7A8494, "k": 0x2B1B14]
        let own: [Character: UInt32] = switch self {
        case .cat: ["o": 0xF1DCBD, "#": 0x6E4C3B, "w": 0xFFF8EC, "e": 0x3E9BE0, "n": 0xF29CA3, "p": 0xF29CA3, "c": 0xFF5B1F, "F": 0x6E4C3B, "T": 0x6E4C3B]
        case .dog: ["o": 0xE3A25B, "#": 0x9A5B32, "w": 0xFFF3DF, "e": 0x2B1B14, "n": 0x2B1B14, "p": 0xFF7D92, "c": 0x22B8A6, "F": 0xFFF3DF, "T": 0xE3A25B]
        case .parrot: ["o": 0x5CC46A, "#": 0x2F7FD6, "w": 0xFFE06B, "e": 0x2B1B14, "n": 0xFF8A3D, "c": 0xFF5B4A, "F": 0xFF8A3D]
        }
        colours.merge(own) { $1 }
        return colours
    }

    // MARK: Cat and dog

    /// The first eight rows, eyes in the fifth and sixth.
    private var head: [String] {
        self == .cat ? [
            "...#........#...",
            "...##......##...",
            "...#p#oooo#p#...",
            "...oooooooooo...",
            "...ooeo##oeoo...",
            "...ooe####eoo...",
            "...oo##nn##oo...",
            "....oo####oo....",
        ] : [
            "................",
            "....oooooooo....",
            "..##oooooooo##..",
            ".###ooowwooo###.",
            ".###oeowwoeo###.",
            ".###oeowwoeo###.",
            ".###owwnnwwo###.",
            "..##owwwwwwo##..",
        ]
    }

    private static let neck = [".....owwwwo.....", ".....cccccc....."]
    private static let laptop = [
        "..gggggggggggg..",
        "..gggggllggggg..",
        "..gggggllggggg..",
        "..gggggggggggg..",
    ]

    /// The head with its upper row of eyes shut.
    private func lookingDown(_ head: [String]) -> [String] {
        var rows = head
        rows[4] = rows[4].replacingE(with: self == .parrot ? "w" : "o")
        return rows
    }

    private func fourLegged(_ pose: Pose, _ frame: Int) -> [String] {
        switch pose {
        case .sit:
            return head + Self.neck + (frame == 0 ? [
                "....oowwwwoo....",
                "....oowwwwoo....",
                "....oowwwwoo..T.",
                "....oowwwwooTTT.",
                "....FFo..oFF....",
            ] : [
                "....oowwwwoo....",
                "....oowwwwoo..T.",
                "....oowwwwooTTT.",
                "....oowwwwoo....",
                "....FFo..oFF....",
            ])
        case .work:
            return lookingDown(head) + Self.neck + Self.laptop + [frame == 0 ? ".ssFFssssssFFss." : ".sssFFssssFFsss."]
        case .sleep:
            let breath = frame == 0 ? [".........ooooo..", "..oooooo.oooooo."] : ["................", "..oooooo.ooooo.."]
            let empty = [String](repeating: "................", count: 5)
            return self == .cat ? empty + ["..#....#........", "..##..##........"] + breath + [
                ".oooooooooooooo.",
                ".okkookkooooooo.",
                ".ooo##ooooooooo.",
                ".oo####oooooooo.",
                "..oooooo..ooooT.",
                "..FFooFFTTTTTTT.",
            ] : empty + ["................", "................"] + breath + [
                "##oooooo##ooooo.",
                "##kkwwkk##oooooo",
                "##oowwoo##oooooo",
                "##ownnwo##oooooo",
                "..owwwwo..oooooo",
                "..wwwwwwwwoooooo",
            ]
        case .walk:
            return side + (frame == 0 ? ["...oo.oo...oo.oo....", "..FF...FF.FF...FF..."] : ["....ooo.....ooo.....", "....FFF.....FFF....."])
        case .leap:
            return side + (frame == 0 ? ["oooo..........oooo..", "FF..............FF.."] : ["..ooo........ooo....", "..FF..........FF...."])
        }
    }

    /// Side on, down to the belly.
    private var side: [String] {
        (self == .cat ? [
            "....................",
            "....................",
            "...........#...#....",
            "...........##.##....",
            "...........oooooo...",
            "...........oooeo#...",
            "T..........ooo####..",
            "TT.........ooo##n...",
            ".TT........ccccc....",
            "..Tooooooooooooo....",
        ] : [
            "....................",
            "....................",
            "....................",
            "............ooooo...",
            "...........ooooooo..",
            "..........##oooeoo..",
            "T.........##ooooown.",
            "TT........##ooowwww.",
            ".TT.......##cccww...",
            "..Tooooooooooocc....",
        ]) + [
            "...oooooooooooo.....",
            "...oooooooooooo.....",
            "...ooowwwwwwooo.....",
        ]
    }

    // MARK: Parrot

    private static let parrotHead = [
        ".......cc.......",
        "......cc........",
        ".....oooooo.....",
        "....owwwwwwo....",
        "....wewwwwew....",
        "....wewnnwew....",
        "....owwnnwwo....",
        "....oowwwwoo....",
    ]

    private func parrot(_ pose: Pose, _ frame: Int) -> [String] {
        let head = Self.parrotHead
        switch pose {
        case .sit, .sleep:
            var top = head
            if pose == .sleep { top[4] = top[4].replacingE(with: "w"); top[5] = "....wkknnkkw...." }
            // Asleep it breathes with its wings, awake it ruffles them.
            return top + ["...#oooooooo#...", "...##oooooo##...", frame == 0 ? "...##oooooo##..." : "..###oooooo###..",
                          "...##oooooo##...", "....#oooooo#....", ".....oooooo.....", "......FF.FF....."]
        case .work:
            return lookingDown(head) + ["...#oooooooo#...", "...##oooooo##..."] + Self.laptop + [frame == 0 ? ".ss##ssssss##ss." : ".sss##ssss##sss."]
        case .walk:
            return Self.parrotSide + [".....#######oo..", "...######oooo...", "..######ooooo...", ".######.oooo....", "###......oo....."]
                + (frame == 0 ? ["........F..F....", ".......FF..FF..."] : [".........FF.....", ".........FFF...."])
        case .leap:
            return (frame == 0 ? Self.parrotSide[..<5] + ["##....owwwwwnn..", "###...oowwww.n..", "####.oooooooo..."]
                               : Self.parrotSide[...]) + [frame == 0 ? "..#######ooooo.." : "....#####ooooo..",
                ".#######oooo....", frame == 0 ? "....###.oooo...." : "..#####.oooo....", frame == 0 ? "####...ooo......" : "#####..ooo......",
                "##..............", "................", "................"]
        }
    }

    private static let parrotSide = [
        "........cc......",
        ".......cc.......",
        ".......oooo.....",
        "......owwwwo....",
        "......owwewnn...",
        "......owwwwwnn..",
        "......oowwww.n..",
        ".....oooooooo...",
    ]
}

private extension String {
    func replacingE(with other: Character) -> String { String(map { $0 == "e" ? other : $0 }) }
}
