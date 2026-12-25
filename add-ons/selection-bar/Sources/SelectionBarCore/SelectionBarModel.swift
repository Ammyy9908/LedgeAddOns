import Foundation
import LedgeKit

public struct SelectionBarModel: Sendable {
    /// What the person chose, saved as Ledge's options are. Unlike those, it may have no buttons, which is the bar off.
    public var preferences: SelectionActions
    public var problem: String?

    /// The order the bar shows its buttons in: the answer first, since it's only there when it's wanted.
    static let order: [SelectionActions.Button] = [.calculate, .copy, .search, .translate, .rewrite]

    public init(preferences: SelectionActions = .init()) {
        self.preferences = preferences
        self.preferences.buttons = Self.order.filter(preferences.buttons.contains)
    }

    /// What to ask Ledge for: nil turns the bar off.
    public var options: SelectionActions? { preferences.buttons.isEmpty ? nil : preferences }

    /// Applies a settings change, returning whether to configure Ledge again.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        switch (event.control, event.action) {
        case ("retry", .pressed): break
        case ("searchEngine", .picked(let raw)):
            guard let engine = SelectionActions.SearchEngine(rawValue: raw) else { return false }
            preferences.searchEngine = engine
        case (let id, .toggled(let on)):
            guard let button = SelectionActions.Button(rawValue: id) else { return false }
            preferences.buttons = Self.order.filter { $0 == button ? on : preferences.buttons.contains($0) }
        default: return false
        }
        problem = nil
        return true
    }

    public func settingsPage() -> SettingsPage {
        func toggle(_ button: SelectionActions.Button, _ title: String, _ detail: String) -> SettingsRow {
            .toggle(button.rawValue, title, detail: detail, isOn: preferences.buttons.contains(button))
        }
        var sections = [
            SettingsSection("buttons", title: "Buttons", footer: options == nil
                ? "Every button is off, so the bar doesn't show."
                : "Select text with the mouse in any app and the bar appears beside it. It closes when you type, scroll or click elsewhere.", rows: [
                toggle(.calculate, "Answer", "Works out a selected sum, like 1,250 / 5. Press it to copy the answer"),
                toggle(.copy, "Copy", "Copies the selected text"),
                toggle(.search, "Search", "Opens the selected text in your search engine"),
                toggle(.translate, "Translate", "Shows when the Quick Translate add-on is on"),
                toggle(.rewrite, "Rewrite", "Proofreads, shortens or rewords on your Mac. Needs macOS 26 with Apple Intelligence on"),
            ]),
            SettingsSection("search", title: "Search", footer: "Search sends the selected text to this search engine, only when you press it.", rows: [
                .picker("searchEngine", "Search engine", options: SelectionActions.SearchEngine.allCases.map { .init($0.rawValue, Self.name($0)) },
                        selected: preferences.searchEngine.rawValue),
            ]),
            SettingsSection("privacy", title: "Your text", rows: [
                .note("reads", "Ledge reads the selection with Accessibility, so allow Ledge there. This add-on never sees your text, and password fields are left alone."),
            ]),
        ]
        if let problem {
            sections.insert(SettingsSection("problem", title: "Selection Bar isn't on", rows: [
                .note("notice", problem), .button("retry", "Try again"),
            ]), at: 0)
        }
        return SettingsPage(sections, keywords: ["selection", "selected text", "copy", "search", "translate", "rewrite", "proofread", "calculate", "sum"])
    }

    static func name(_ engine: SelectionActions.SearchEngine) -> String {
        switch engine {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        case .bing: "Bing"
        case .brave: "Brave"
        }
    }
}
