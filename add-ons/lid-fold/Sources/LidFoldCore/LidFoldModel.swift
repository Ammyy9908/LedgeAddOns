import Foundation
import LedgeKit

public struct LidFoldPreferences: Codable, Sendable, Equatable {
    public var followsLid: Bool
    public var tempo: LidFold.Tempo
    public init(followsLid: Bool = true, tempo: LidFold.Tempo = .duo) {
        self.followsLid = followsLid; self.tempo = tempo
    }
}

public struct LidFoldModel: Sendable {
    public enum Effect: Sendable, Equatable { case configure, play }
    public var preferences: LidFoldPreferences
    public var problem: String?

    public init(preferences: LidFoldPreferences = .init()) { self.preferences = preferences }

    /// What Ledge should do as the lid closes. Turning the add-on off in Ledge leaves the lid alone.
    public var options: LidFold { LidFold(followsLid: preferences.followsLid, tempo: preferences.tempo) }

    public mutating func handle(_ event: SurfaceEvent) -> Effect? {
        guard event.surface == Surface.settingsPage else { return nil }
        switch (event.control, event.action) {
        case ("followsLid", .toggled(let on)): preferences.followsLid = on
        case ("tempo", .picked(let raw)):
            guard let tempo = LidFold.Tempo(rawValue: raw) else { return nil }
            preferences.tempo = tempo
        case ("play", .pressed): return .play
        default: return nil
        }
        problem = nil
        return .configure
    }

    public func settingsPage() -> SettingsPage {
        let tempos = [SettingsRow.Option("duo", "Duo"), .init("brisk", "Brisk"), .init("quick", "Quick")]
        var sections = [
            SettingsSection("fold", title: "Lid Fold", footer: "Ledge draws the fold from a picture of the screen, so allow Ledge in System Settings → Privacy & Security → Screen Recording. Without it the lid closes as usual. The add-on never sees the screen, and the fold never shows over the lock screen.", rows: [
                .toggle("followsLid", "Follow the lid", detail: "The fold tracks the hinge as you move the lid. Off plays it on its own once the lid starts closing", isOn: preferences.followsLid),
                .picker("tempo", "Tempo", detail: "How fast it plays on its own and when you press Play. Duo is the pace of Apple's iPhone Duo", options: tempos, selected: preferences.tempo.rawValue),
                .button("play", "Play fold", detail: "See it without closing the lid"),
            ]),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Lid Fold isn't available", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["lid", "fold", "close", "animation", "hinge", "tempo", "duo"])
    }
}
