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
    /// How much each press differs in pitch, 0 to 1.
    public var pitch = 0.0
    public var modifiers = true
    public var clicks = false
    public var quietWithMusic = false
    /// `Output.system`, `Output.headphonesOnly`, or the UID of one sound output.
    public var output = Output.system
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
        pitch = min(max(read(.pitch, d.pitch), 0), 1)
        modifiers = read(.modifiers, d.modifiers)
        clicks = read(.clicks, d.clicks)
        output = read(.output, d.output)
    }

    /// Whether a key should sound now.
    public func sounds(_ press: KeyPress, musicPlaying: Bool, headphones: Bool) -> Bool {
        on && (press.isDown || releases) && (press.key != .modifier || modifiers) && (press.key != .click || clicks)
            && !(quietWithMusic && musicPlaying) && (output != Output.headphonesOnly || headphones)
    }

    /// How fast to play a press, given a random number from -1 to 1. At most about three semitones either way.
    public func speed(_ random: Double) -> Double { 1 + random * pitch * 0.18 }
}

public struct ClackModel: Sendable, Equatable {
    public var saved: Saved
    /// Why Ledge can't listen, in its words, until it can.
    public var problem: String?
    /// The Mac's sound outputs, as last looked up.
    public var outputs: [Output.Device] = []

    public var installed = Set(Sound.allCases.filter { $0.source == nil })
    public var installing: Set<Sound> = []
    /// Sounds whose last install didn't work.
    public var failed: Set<Sound> = []

    public init(saved: Saved = Saved()) { self.saved = saved }

    /// What's left to do after an event.
    public enum Effect: Sendable, Equatable {
        /// Play a few keys of it.
        case sample(Sound)
        /// Play it on the little keyboard on screen.
        case preview(Sound)
        case install(Sound)
        case remove(Sound)
    }

    /// Applies what the person did and returns what else it asks for.
    public mutating func handle(_ event: SurfaceEvent) -> Effect? {
        switch (event.control, event.action) {
        case ("sounds", .pressed):
            guard let sound = event.item.flatMap(Sound.init) else { return nil }
            return choose(sound)
        case ("sound", .picked(let id)):
            guard let sound = Sound(rawValue: id) else { return nil }
            return choose(sound)
        // The button on Clack's page, and its keyboard shortcut.
        case ("power", .pressed): saved.on.toggle()
        case ("on", .toggled(let on)): saved.on = on
        case ("level", .changed(let level)): saved.volume = min(max(level, 0), 1)
        case ("volume", .changed(let percent)): saved.volume = min(max(percent / 100, 0), 1)
        case ("pitch", .changed(let percent)): saved.pitch = min(max(percent / 100, 0), 1)
        // The play button beside the picker.
        case ("sound", .pressed): return .preview(saved.sound)
        case ("releases", .toggled(let on)): saved.releases = on
        case ("music", .toggled(let on)): saved.quietWithMusic = on
        case ("modifiers", .toggled(let on)): saved.modifiers = on
        case ("clicks", .toggled(let on)): saved.clicks = on
        case ("output", .picked(let id)): saved.output = id
        case (let row, .pressed) where row.hasPrefix(Self.row):
            guard let sound = Sound(rawValue: String(row.dropFirst(Self.row.count))) else { return nil }
            return listed(sound, event.item)
        default: break
        }
        return nil
    }

    /// A button beside a sound in the list.
    private mutating func listed(_ sound: Sound, _ button: String?) -> Effect? {
        guard installed.contains(sound) else {
            guard button == "install", installing.insert(sound).inserted else { return nil }
            failed.remove(sound)
            return .install(sound)
        }
        switch button {
        case "play": return .preview(sound)
        case "use": return choose(sound)
        case "remove":
            guard sound.source != nil else { return nil }
            forget(sound)
            return .remove(sound)
        default: return nil
        }
    }

    /// Takes a sound off the list of installed ones. The one in use goes back to the first.
    public mutating func forget(_ sound: Sound) {
        installed.remove(sound)
        if saved.sound == sound { saved.sound = .smooth }
    }

    private mutating func choose(_ sound: Sound) -> Effect? {
        guard installed.contains(sound) else { return nil }
        saved.sound = sound
        saved.on = true
        return .sample(sound)
    }

    private static let row = "sound."
    private var choices: [Sound] { Sound.allCases.filter(installed.contains) }

    // MARK: What it shows

    private var status: String {
        if problem != nil { return "Not listening" }
        return saved.on ? saved.sound.feel : "Pick a sound to start"
    }

    public func page() -> NotchPage {
        let tiles = choices.map { sound in
            let chosen = saved.on && sound == saved.sound
            return PageTile(sound.rawValue, title: sound.name, image: Keycap.png(sound, chosen: chosen),
                            detail: sound.feel + (chosen ? ", on" : ""))
        }
        let power = PageAction("power", symbol: saved.on ? "speaker.wave.2.fill" : "speaker.slash.fill",
                               label: saved.on ? "Turn sounds off" : "Turn sounds on", selected: saved.on)
        return NotchPage(title: "Clack", symbol: "keyboard", size: .medium,
                         screen: PageScreen("sounds", title: "Clack", caption: status, actions: [power], content: .vstack(spacing: 10, children: [
                            .tiles(id: "sounds", columns: 4, tiles: tiles, emptyNote: nil),
                            problem.map { .text($0, style: .caption) }
                                ?? .slider(id: "level", value: saved.volume, maximum: 1, label: "Volume", image: nil),
                         ])))
    }

    public static let shortcut = AddOnShortcut("power", title: "Turn key sounds on or off", key: "K")

    public func settingsPage() -> SettingsPage {
        // An output that's unplugged plays through the Mac's own until it's back, so that's what shows.
        let playable = [Output.system, Output.headphonesOnly] + outputs.map(\.uid)
        let keyboards = choices.map { SettingsRow.Option($0.rawValue, "\($0.name): \($0.feel.lowercased())") }
        let list = SettingsSection("list", footer: "Install downloads a sound, about 30 KB, from the open-source project kbsim on GitHub. Nothing about you or your typing is sent.",
                                   rows: Sound.allCases.map(row))
        let sounds = SettingsRow.page("sounds", "Keyboard sounds", detail: "Play, use and install more",
                                      image: Keycap.png(saved.sound, chosen: false), sections: [list])
        return SettingsPage([
            SettingsSection("sound", title: "Sound", rows: (problem.map { [SettingsRow.note("problem", $0)] } ?? []) + [
                .toggle("on", "Key sounds", detail: "The speaker button on Clack's page does the same, and so can a keyboard shortcut you set under Shortcuts.", isOn: saved.on),
                .picker("sound", "Keyboard", options: keyboards,
                        selected: saved.sound.rawValue, preview: true),
                sounds,
                .slider("volume", "Volume", range: 0...100, value: (saved.volume * 100).rounded(), unit: "%"),
                .slider("pitch", "Pitch variation", detail: "Makes each press a little higher or lower than the last, as on a real keyboard.",
                        range: 0...100, step: 5, value: (saved.pitch * 100).rounded(), unit: "%"),
            ]),
            SettingsSection("behavior", title: "Behavior", footer: "Ledge tells Clack only that you pressed a key or clicked, and whether it was Space, Return, Delete, a modifier or another key. It never learns which letter. Password fields stay silent.", rows: [
                .toggle("releases", "Sounds as keys come back up", isOn: saved.releases),
                .toggle("modifiers", "Sounds for modifier keys", detail: "⌘, ⇧, ⌥, ⌃, fn and Caps Lock.", isOn: saved.modifiers),
                .toggle("clicks", "Sounds for mouse clicks", isOn: saved.clicks),
                .toggle("music", "Quiet while music plays", detail: "Stays silent while Music, Spotify or VLC plays. Needs macOS 14.2 or later.", isOn: saved.quietWithMusic),
                .picker("output", "Play through", detail: "Headphones only stays silent on speakers. A Bluetooth or USB speaker counts as headphones, since the Mac can't tell them apart.",
                        options: [.init(Output.system, "System output"), .init(Output.headphonesOnly, "Headphones only")] + outputs.map { .init($0.uid, $0.name) },
                        selected: playable.contains(saved.output) ? saved.output : Output.system),
            ]),
            SettingsSection("credits", title: "Credits", rows: [
                .link("kbsim", "Sounds you install, from kbsim (MIT)", url: "https://github.com/tplai/kbsim"),
                .link("mechvibes", "Keyboard sounds from Mechvibes", url: "https://mechvibes.com"),
                .link("licence", "CC BY 4.0, trimmed for Clack", url: "https://creativecommons.org/licenses/by/4.0/"),
            ]),
        ], keywords: ["keyboard", "typing", "sound", "mechanical", "click", "switch", "volume", "pitch"])
    }

    private func row(_ sound: Sound) -> SettingsRow {
        let chosen = saved.on && sound == saved.sound
        var detail = "\(sound.feel) · by \(sound.author)", buttons: [SettingsRow.ItemButton] = []
        if installed.contains(sound) {
            buttons = [.init("play", "Play", symbol: "play.fill")]
            if !chosen { buttons.append(.init("use", "Use")) }
            if sound.source != nil { buttons.append(.init("remove", "Remove", symbol: "trash")) }
            if chosen { detail = "In use · " + detail }
        } else if installing.contains(sound) {
            detail = "Installing…"
        } else {
            if failed.contains(sound) { detail = "Couldn't download it. Check your connection and try again." }
            buttons = [.init("install", "Install")]
        }
        return .item(Self.row + sound.rawValue, sound.name, detail: detail, image: Keycap.png(sound, chosen: chosen), buttons: buttons)
    }
}
