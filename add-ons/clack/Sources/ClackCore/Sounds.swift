import Foundation
import LedgeKit

/// The keyboards to choose from, named by how they feel.
public enum Sound: String, Codable, Sendable, CaseIterable {
    case smooth, bumpy, clicky, heavy, tight, mellow, full, deep

    public var name: String { rawValue.capitalized }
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
        }
    }

    /// Samples a second in every clip: mono, 16-bit.
    public static let rate = 48_000.0

    /// The recordings by name, such as "3.down" or "space.up". Each is its length in bytes, then its samples.
    public func clips() -> [String: [Int16]] {
        guard let data = Data(base64Encoded: packed) else { return [:] }
        var clips: [String: [Int16]] = [:]
        var at = 0
        for name in Clip.names {
            guard at + 4 <= data.count else { return [:] }
            let length = (0..<4).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
            at += 4
            guard length % 2 == 0, at + length <= data.count else { return [:] }
            clips[name] = stride(from: at, to: at + length, by: 2).map { Int16(bitPattern: UInt16(data[$0]) | UInt16(data[$0 + 1]) << 8) }
            at += length
        }
        return clips
    }
}

public enum Clip {
    /// How many different letter keys each keyboard was recorded with.
    public static let letters = 12
    static let names = ((0..<letters).map(String.init) + ["space", "return", "delete"]).flatMap { ["\($0).down", "\($0).up"] }
}

/// Picks the recording for each key. Ledge says only that some letter went down, so each takes a recording at random,
/// never the same twice running, and gives it back as that key comes up.
public struct Hands: Sendable {
    private var down: [String] = []
    private var last: Int?

    public init() {}

    public mutating func clip(for press: KeyPress) -> String? {
        guard press.key == .other else { return "\(press.key.rawValue).\(press.isDown ? "down" : "up")" }
        if press.isDown {
            let pick = (0..<Clip.letters).filter { $0 != last }.randomElement()!
            last = pick
            down.append(String(pick))
            // A release can go missing, such as when a password field takes the keyboard. Nobody holds more than ten.
            if down.count > 10 { down.removeFirst() }
            return "\(pick).down"
        }
        return down.isEmpty ? nil : down.removeFirst() + ".up"
    }
}
