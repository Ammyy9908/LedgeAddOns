import Foundation
import LedgeKit

/// Everything kept between launches. Off until a sound is chosen, so nothing listens before the person asks.
public struct Saved: Codable, Sendable, Equatable {
    public var on = false
    public var sound = Sound.smooth
    /// 0 to 1.
    public var volume = 0.6
    /// A quieter sound as each key comes back up.
    public var releases = true
    public var quietWithMusic = false
    public var headphonesOnly = false
    public init() {}

    public init(from decoder: Decoder) throws {
        // Every field optional, and one that no longer reads is dropped, so a change never throws away the rest.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Saved()
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        on = read(.on, d.on)
        sound = read(.sound, d.sound)
        volume = min(max(read(.volume, d.volume), 0), 1)
        releases = read(.releases, d.releases)
        quietWithMusic = read(.quietWithMusic, d.quietWithMusic)
        headphonesOnly = read(.headphonesOnly, d.headphonesOnly)
    }

    /// Whether a key should sound now.
    public func sounds(_ press: KeyPress, musicPlaying: Bool, headphones: Bool) -> Bool {
        on && (press.isDown || releases) && !(quietWithMusic && musicPlaying) && (!headphonesOnly || headphones)
    }
}

public struct ClackModel: Sendable, Equatable {
    public var saved: Saved
    /// Why Ledge can't listen, in its words, until it can.
    public var problem: String?

    public init(saved: Saved = Saved()) { self.saved = saved }

    /// Applies what the person did and returns the sound to play as a sample, if any.
    public mutating func handle(_ event: SurfaceEvent) -> Sound? {
        switch (event.control, event.action) {
        case ("sounds", .pressed):
            guard let sound = event.item.flatMap(Sound.init) else { return nil }
            return choose(sound)
        case ("sound", .picked(let id)):
            guard let sound = Sound(rawValue: id) else { return nil }
            return choose(sound)
        case ("power", .pressed): saved.on.toggle()
        case ("on", .toggled(let on)): saved.on = on
        case ("level", .changed(let level)): saved.volume = min(max(level, 0), 1)
        case ("volume", .changed(let percent)): saved.volume = min(max(percent / 100, 0), 1)
        case ("sample", .pressed): return saved.sound
        case ("releases", .toggled(let on)): saved.releases = on
        case ("music", .toggled(let on)): saved.quietWithMusic = on
        case ("headphones", .toggled(let on)): saved.headphonesOnly = on
        default: break
        }
        return nil
    }

    private mutating func choose(_ sound: Sound) -> Sound {
        saved.sound = sound
        saved.on = true
        return sound
    }

    // MARK: What it shows

    private var status: String {
        if problem != nil { return "Not listening" }
        return saved.on ? saved.sound.feel : "Pick a sound to start"
    }

    public func page() -> NotchPage {
        let tiles = Sound.allCases.map { sound in
            let chosen = saved.on && sound == saved.sound
            return PageTile(sound.rawValue, title: sound.name, image: Keycap.png(sound, chosen: chosen),
                            detail: sound.feel + (chosen ? ", on" : ""))
        }
        let power = PageAction("power", symbol: saved.on ? "speaker.wave.2.fill" : "speaker.slash.fill",
                               label: saved.on ? "Turn sounds off" : "Turn sounds on", selected: saved.on)
        return NotchPage(title: "Clack", symbol: "keyboard", size: .small,
                         screen: PageScreen("sounds", title: "Clack", caption: status, actions: [power], content: .vstack(spacing: 10, children: [
                            .tiles(id: "sounds", columns: Sound.allCases.count, tiles: tiles, emptyNote: nil),
                            problem.map { .text($0, style: .caption) }
                                ?? .slider(id: "level", value: saved.volume, maximum: 1, label: "Volume", image: nil),
                         ])))
    }

    public func settingsPage() -> SettingsPage {
        SettingsPage([
            SettingsSection("sound", footer: "Ledge tells Clack only that a key was pressed, and whether it was Space, Return or Delete. It never learns which letter. Password fields stay silent.", rows:
                (problem.map { [SettingsRow.note("problem", $0)] } ?? []) + [
                .toggle("on", "Sound for each key", isOn: saved.on),
                .picker("sound", "Keyboard", options: Sound.allCases.map { .init($0.rawValue, "\($0.name): \($0.feel.lowercased())") }, selected: saved.sound.rawValue),
                .button("sample", "Play", detail: "Hear it without typing."),
                .slider("volume", "Volume", range: 0...100, step: 5, value: (saved.volume * 100).rounded(), unit: "%"),
                .toggle("releases", "Sound as keys come back up", isOn: saved.releases),
            ]),
            SettingsSection("quiet", title: "Keep quiet", footer: "A Bluetooth or USB speaker counts as headphones, since the Mac can't tell them apart.", rows: [
                .toggle("music", "While Music or Spotify plays", isOn: saved.quietWithMusic),
                .toggle("headphones", "Without headphones", isOn: saved.headphonesOnly),
            ]),
            SettingsSection("credits", title: "Sounds", rows: [
                .link("mechvibes", "Keyboard sounds from Mechvibes", url: "https://mechvibes.com"),
                .link("licence", "CC BY 4.0, trimmed for Clack", url: "https://creativecommons.org/licenses/by/4.0/"),
            ]),
        ], keywords: ["keyboard", "typing", "sound", "mechanical", "click", "switch"])
    }
}
