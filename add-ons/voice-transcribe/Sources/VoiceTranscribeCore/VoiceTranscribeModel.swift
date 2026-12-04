import Foundation
import LedgeKit

public struct VoiceTranscribeModel: Sendable {
    /// What the person chose, saved as Ledge's options are, since the two are the same choices.
    public var preferences: VoiceTranscribe
    /// What Ledge said: whether the shortcut is taken, and the languages it can dictate.
    public var status = VoiceTranscribe.Status()
    public var problem: String?

    /// The language picker's choice for the Mac's own language.
    static let macLanguage = "mac"

    public init(preferences: VoiceTranscribe = .init()) { self.preferences = preferences }

    /// Applies a settings change, returning whether the options changed and should go to Ledge.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        var next = preferences
        switch (event.control, event.action) {
        case ("shortcut", .picked(let raw)):
            guard let shortcut = VoiceTranscribe.Shortcut(rawValue: raw) else { return false }
            next.shortcut = shortcut
        case ("holdKey", .picked(let raw)):
            guard let key = VoiceTranscribe.HoldKey(rawValue: raw) else { return false }
            next.holdKey = key
        case ("language", .picked(let raw)):
            guard raw == Self.macLanguage || status.languages.contains(raw) else { return false }
            next.language = raw == Self.macLanguage ? nil : raw
        case ("spaceAfter", .toggled(let on)): next.spaceAfter = on
        default: return false
        }
        guard (try? next.validate()) != nil, next != preferences else { return false }
        preferences = next
        problem = nil
        return true
    }

    public func settingsPage() -> SettingsPage {
        let shortcuts = [SettingsRow.Option("off", "Off"), .init("controlOptionCommandSpace", "⌃⌥⌘Space"), .init("controlOptionV", "⌃⌥V")]
        let keys = [SettingsRow.Option("off", "Off"), .init("rightOption", "Right ⌥"), .init("rightCommand", "Right ⌘"), .init("fn", "Fn")]
        var dictateRows: [SettingsRow] = [
            .picker("shortcut", "Shortcut", detail: "Press to start, and again to finish", options: shortcuts, selected: preferences.shortcut.rawValue),
            .picker("holdKey", "Hold to talk", detail: "Hold while you talk, and let go to finish", options: keys, selected: preferences.holdKey.rawValue),
        ]
        if let taken = status.takenShortcut, preferences.shortcut != .off {
            dictateRows.append(.note("taken", "\(taken) is already used by another shortcut, so it does nothing here. Pick the other shortcut, or hold a key instead."))
        }
        if preferences.shortcut == .off && preferences.holdKey == .off {
            dictateRows.append(.note("off", "Pick a shortcut or a key to hold to start dictating."))
        }
        var sections = [
            SettingsSection("dictate", title: "Dictate", footer: "While you talk the notch shows your newest words. When you finish, Ledge types them where you're typing, or copies them if nothing there takes text. Press Escape to drop what you said.", rows: dictateRows),
            SettingsSection("text", title: "Text", footer: "Speech becomes text on this Mac with Apple's dictation model. The first dictation in a language may wait while macOS downloads it. The audio is never saved or sent, and the add-on never hears you or sees the text.", rows: [
                .picker("language", "Language", options: languageOptions(), selected: preferences.language ?? Self.macLanguage),
                .toggle("spaceAfter", "Space after each dictation", detail: "So the next one doesn't run into it", isOn: preferences.spaceAfter),
            ]),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Voice Transcribe isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["voice", "dictation", "dictate", "transcribe", "speech", "microphone", "language", "shortcut"])
    }

    /// The Mac's language first, then those Ledge can dictate, by name. Pickers hold at most 50 choices and Ledge
    /// knows more, so the Mac's own language keeps all its regions and every other language keeps one, its home
    /// region's when there is one. A saved language stays even if Ledge didn't list it.
    func languageOptions(macLanguage: String? = Locale.current.language.languageCode?.identifier) -> [SettingsRow.Option] {
        var kept: [String: String] = [:]  // other languages: base code -> the variant kept
        var ids: [String] = []
        for id in status.languages.sorted() {
            let locale = Locale(identifier: id)
            let base = locale.language.languageCode?.identifier ?? id
            if base == macLanguage { ids.append(id); continue }
            let home = locale.region?.identifier.lowercased() == base
            if kept[base] == nil || home { kept[base] = id }
        }
        ids += kept.values
        if let language = preferences.language, !ids.contains(language) { ids.append(language) }
        // The saved language first, so the cap can't drop the one that's selected.
        let saved: [String] = ids.filter { $0 == preferences.language }
        let capped: [String] = Array((saved + ids.filter { $0 != preferences.language }).prefix(49))
        let named: [SettingsRow.Option] = capped.map { SettingsRow.Option($0, Locale.current.localizedString(forIdentifier: $0) ?? $0) }
        let sorted = named.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return [SettingsRow.Option(Self.macLanguage, "Mac's language")] + sorted
    }
}
