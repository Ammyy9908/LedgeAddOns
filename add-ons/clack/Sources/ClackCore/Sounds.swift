import Foundation
import LedgeKit

/// The keyboards to choose from, named by how they feel.
public enum Sound: String, Codable, Sendable, CaseIterable {
    case smooth, bumpy, clicky, heavy, tight, mellow, full, deep
    // Installed from kbsim when asked for.
    case panda, alpaca, blackInk, redInk, turquoise, cream, boxNavy, buckling, topre, blueAlps

    public var name: String {
        switch self {
        case .panda: "Holy Panda"
        case .blackInk: "Black Ink"
        case .redInk: "Red Ink"
        case .boxNavy: "Box Navy"
        case .buckling: "Buckling Spring"
        case .blueAlps: "Blue Alps"
        default: rawValue.capitalized
        }
    }
    public var feel: String {
        switch self {
        case .smooth: "Soft and quick"
        case .bumpy: "A small bump"
        case .clicky: "A sharp click"
        case .heavy: "Low and firm"
        case .tight: "Short and dry"
        case .mellow: "Warm and gentle"
        case .full: "Big, with a low thud"
        case .deep: "Low and round"
        case .panda: "Round, with a clear bump"
        case .alpaca: "Smooth and light"
        case .blackInk: "Smooth and dark"
        case .redInk: "Smooth and bright"
        case .turquoise: "Smooth and clean"
        case .cream: "Dry and creamy"
        case .boxNavy: "A thick, loud click"
        case .buckling: "An old office keyboard"
        case .topre: "A soft thock"
        case .blueAlps: "A vintage click"
        }
    }

    public var author: String { source == nil ? "Hai Nguyen" : "Thomas Lai" }

    /// Where an installed sound comes from, and what brings it to the loudness of the others. Nil for Clack's own.
    var source: (folder: String, gain: Double)? {
        switch self {
        case .panda: ("holypanda", 1.38)
        case .alpaca: ("alpaca", 3.95)
        case .blackInk: ("blackink", 2.05)
        case .redInk: ("redink", 1.55)
        case .turquoise: ("turquoise", 1.71)
        case .cream: ("cream", 3.28)
        case .boxNavy: ("boxnavy", 5.41)
        case .buckling: ("buckling", 1.85)
        case .topre: ("topre", 8.62)
        case .blueAlps: ("bluealps", 1.04)
        default: nil
        }
    }

    private var packed: String {
        switch self {
        case .smooth: smoothSound
        case .bumpy: bumpySound
        case .clicky: clickySound
        case .heavy: heavySound
        case .tight: tightSound
        case .mellow: mellowSound
        case .full: fullSound
        case .deep: deepSound
        default: ""
        }
    }

    /// Samples a second in every clip: mono, 16-bit.
    public static let rate = 48_000.0

    /// The recordings Clack comes with, by name, such as "3.down" or "space.up".
    public func clips() -> [String: [Int16]] { Data(base64Encoded: packed).map(Clip.unpack) ?? [:] }
}

public enum Clip {
    /// The same recording a little higher or lower: `speed` 1.1 is a tenth faster and higher.
    public static func shifted(_ samples: [Float], speed: Double) -> [Float] {
        guard samples.count > 1, speed > 0 else { return samples }
        return (0..<max(Int(Double(samples.count - 1) / speed), 1)).map { index in
            let at = Double(index) * speed, before = Int(at), part = Float(at - Double(before))
            return samples[before] * (1 - part) + samples[min(before + 1, samples.count - 1)] * part
        }
    }

    /// How many different letter keys each keyboard was recorded with.
    public static let letters = 12
    /// Every clip in the order of `names`, each its length in bytes, then its samples. Nil when one is missing.
    static func pack(_ clips: [String: [Int16]]) -> Data? {
        var data = Data()
        for name in names {
            guard let samples = clips[name] else { return nil }
            withUnsafeBytes(of: UInt32(samples.count * 2).littleEndian) { data.append(contentsOf: $0) }
            for sample in samples { withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) } }
        }
        return data
    }

    /// Empty when it doesn't read as `pack` wrote it.
    static func unpack(_ data: Data) -> [String: [Int16]] {
        var clips: [String: [Int16]] = [:]
        var at = 0
        for name in names {
            guard at + 4 <= data.count else { return [:] }
            let length = (0..<4).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
            at += 4
            guard length % 2 == 0, at + length <= data.count else { return [:] }
            clips[name] = stride(from: at, to: at + length, by: 2).map { Int16(bitPattern: UInt16(data[$0]) | UInt16(data[$0 + 1]) << 8) }
            at += length
        }
        return clips
    }

    static let names = ((0..<letters).map(String.init) + ["space", "return", "delete"]).flatMap { ["\($0).down", "\($0).up"] }
}

/// Picks the recording for each key. Ledge says only that some letter went down, so each takes a recording at random,
/// never the same twice running, and gives it back as that key comes up.
public struct Hands: Sendable {
    /// Kept apart, since Caps Lock never says it came up.
    private var down: [KeyPress.Key: [String]] = [:]
    private var last: Int?

    public init() {}

    public mutating func clip(for press: KeyPress) -> String? {
        guard [.other, .modifier, .click].contains(press.key) else { return "\(press.key.rawValue).\(press.isDown ? "down" : "up")" }
        if press.isDown {
            let pick = (0..<Clip.letters).filter { $0 != last }.randomElement()!
            last = pick
            down[press.key, default: []].append(String(pick))
            // A release can go missing, such as when a password field takes the keyboard. Nobody holds more than ten.
            if down[press.key]!.count > 10 { down[press.key]!.removeFirst() }
            return "\(pick).down"
        }
        guard down[press.key]?.isEmpty == false else { return nil }
        return down[press.key]!.removeFirst() + ".up"
    }
}
