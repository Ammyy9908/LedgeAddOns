import Foundation
import LedgeKit

public struct WindowPreviewsModel: Sendable {
    /// What the person chose, saved as Ledge's options are, since the two are the same choices.
    public var preferences: WindowPreviews
    public var problem: String?

    public init(preferences: WindowPreviews = .init()) { self.preferences = preferences }

    /// Applies a settings change, returning whether the options changed and should go to Ledge.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        switch (event.control, event.action) {
        case ("dockPreviews", .toggled(let on)): preferences.dockPreviews = on
        case ("switcher", .toggled(let on)): preferences.switcher = on
        case ("showsTitles", .toggled(let on)): preferences.showsTitles = on
        case ("shortcut", .picked(let raw)):
            guard let shortcut = WindowPreviews.Shortcut(rawValue: raw) else { return false }
            preferences.shortcut = shortcut
        case ("size", .picked(let raw)):
            guard let size = WindowPreviews.Size(rawValue: raw) else { return false }
            preferences.size = size
        default: return false
        }
        problem = nil
        return true
    }

    public func settingsPage() -> SettingsPage {
        let shortcuts = [SettingsRow.Option("optionTab", "⌥Tab"), .init("controlOptionTab", "⌃⌥Tab")]
        let sizes = [SettingsRow.Option("small", "Small"), .init("medium", "Medium"), .init("large", "Large")]
        let keys = preferences.shortcut == .optionTab ? "⌥" : "⌃⌥"
        var sections = [
            SettingsSection("dock", title: "Dock", rows: [
                .toggle("dockPreviews", "Dock previews", detail: "Hover an app's Dock icon to see its windows. Click one to switch to it", isOn: preferences.dockPreviews),
            ]),
            SettingsSection("switcher", title: "Switcher", footer: "Hold \(keys) and press Tab to step through every window, Shift to go back, or ` for the front app's. Let go to switch. Type to search by title, then press Return; Esc cancels. ⌘Tab stays macOS's.", rows: [
                .toggle("switcher", "Window switcher", isOn: preferences.switcher),
                .picker("shortcut", "Shortcut", detail: "⌃⌥Tab is there for when another app uses ⌥Tab", options: shortcuts, selected: preferences.shortcut.rawValue),
            ]),
            SettingsSection("look", title: "Pictures", footer: "Ledge finds your windows with Accessibility and draws them with Screen Recording, so allow Ledge in both. The add-on never sees a window, its title or its picture.", rows: [
                .picker("size", "Picture size", options: sizes, selected: preferences.size.rawValue),
                .toggle("showsTitles", "Show titles", isOn: preferences.showsTitles),
            ]),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Window Previews isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["window", "dock", "preview", "switcher", "tab", "shortcut", "search"])
    }
}
