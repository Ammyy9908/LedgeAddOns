/// A pet's colours: most of it, its front, and its ears, wings or markings.
public struct Coat: Equatable, Sendable {
    public let name: String
    public let base, belly, mark: UInt32

    init(_ name: String, _ base: UInt32, _ belly: UInt32, _ mark: UInt32) { (self.name, self.base, self.belly, self.mark) = (name, base, belly, mark) }
}

extension Companion {
    /// Three each. The first is the one it comes in.
    public var coats: [Coat] {
        switch self {
        case .cat:
            [Coat("Seal point", 0xF3DDBB, 0xFFF6E6, 0x7A5340), Coat("Ginger", 0xF09A4A, 0xFFF1DC, 0xC96A2A), Coat("Smoke", 0x5B5F70, 0xE9E9EF, 0x3B3E4C)]
        case .dog: [Coat("Tan", 0xDF9B52, 0xFFF3E2, 0x9C5A30), Coat("Tricolour", 0x5D4A45, 0xF4E3CC, 0x3A2C2A), Coat("Cream", 0xF1DCB8, 0xFFFAF0, 0xD9B27C)]
        case .fox: [Coat("Red", 0xEC7A35, 0xFFF4E6, 0x4A2E2C), Coat("Snow", 0xE9EDF3, 0xFFFFFF, 0x8E9BB0), Coat("Silver", 0x6B7080, 0xE4E6EE, 0x33343F)]
        case .rabbit: [Coat("Grey", 0xC9BDB4, 0xFBF6F0, 0xF0A9A6), Coat("White", 0xFAF4EC, 0xFFFFFF, 0xF5AFAE), Coat("Brown", 0xA9764F, 0xF6E5CE, 0xE9A596)]
        case .hamster:
            [Coat("Golden", 0xF0B36A, 0xFFF8EC, 0xE59A8C), Coat("Silver", 0xB9BAC6, 0xFFFFFF, 0xE59A8C), Coat("Cream", 0xFBEFDC, 0xFFFFFF, 0xEFA79B)]
        case .panda: [Coat("Classic", 0xFAF7F0, 0xFFFFFF, 0x3A3844), Coat("Brown", 0xF7E9D3, 0xFFF8EA, 0x7A4E38), Coat("Violet", 0xF3F1FA, 0xFFFFFF, 0x5A4F8A)]
        case .redPanda: [Coat("Rust", 0xC9552F, 0x4A2B2C, 0xFFF0DC), Coat("Amber", 0xE08A3C, 0x5A3828, 0xFFF4E0), Coat("Plum", 0x8E4A4A, 0x33232B, 0xF6E2D8)]
        case .hedgehog:
            [Coat("Brown", 0xEBCDA2, 0xFFF2DC, 0x7B5B4C), Coat("Blonde", 0xF6E8D2, 0xFFFAF0, 0xB98A5E), Coat("Slate", 0xD9C4B4, 0xF6EBE0, 0x4C4550)]
        case .frog: [Coat("Green", 0x74BF4E, 0xEAF3B8, 0x4C9440), Coat("Teal", 0x3FA7A0, 0xD9F2DC, 0x2C7C7C), Coat("Orange", 0xF2A03D, 0xFFEBC0, 0xC9742A)]
        case .parrot: [Coat("Green", 0x4FBE62, 0xFBDB55, 0x3478D8), Coat("Scarlet", 0xE5504A, 0xFFE07A, 0x2F6FD0), Coat("Blue", 0x5AA9E6, 0xF4F7FB, 0x3E5FB8)]
        case .penguin: [Coat("Navy", 0x3C4A66, 0xFFFDF6, 0xF7A63B), Coat("Ice", 0x8FA9C4, 0xFFFFFF, 0xF7A63B), Coat("Plum", 0x6A4C5E, 0xFFF3EC, 0xF7A63B)]
        case .duck: [Coat("Yellow", 0xFBD34C, 0xFFEFA6, 0xF2893A), Coat("White", 0xF7F5EE, 0xFFFFFF, 0xF2893A), Coat("Brown", 0x8C6E54, 0xE7D2B4, 0xF2893A)]
        case .owl: [Coat("Brown", 0x9A7355, 0xF2DFC0, 0x6B4B3A), Coat("Snowy", 0xEDE8E0, 0xFFFFFF, 0xB9AFA4), Coat("Midnight", 0x55607C, 0xDCE1EC, 0x3C4560)]
        }
    }
}
