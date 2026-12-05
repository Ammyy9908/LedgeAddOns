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

    /// Applies a settings change, returning whether the options should go to Ledge: they changed, or a failed
    /// download is to be tried again.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        var next = preferences
        switch (event.control, event.action) {
        case ("retry", .pressed): return status.model?.state == .failed
        case ("engine", .picked(let raw)):
            guard let engine = VoiceTranscribe.Engine(rawValue: raw) else { return false }
            next.engine = engine
        case ("vocabulary", .edited(let text)):
            next.vocabulary = Self.words(text)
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

    /// The words typed in the Words field: split at commas and new lines, trimmed, without repeats, within limits.
    static func words(_ text: String) -> [String] {
        var seen = Set<String>()
        let words = text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(VoiceTranscribe.maximumWordLength)) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return Array(words.prefix(VoiceTranscribe.maximumWords))
    }

    /// Laid out like Droppy's Voice Transcribe: one group of choices, then the speech model, then the vocabulary.
    public func settingsPage() -> SettingsPage {
        let engine = preferences.engine
        let engines = [SettingsRow.Option("apple", "Apple"), .init("parakeet", "Parakeet"), .init("whisper", "Whisper")]
        let shortcuts = [SettingsRow.Option("off", "Off"), .init("controlOptionCommandSpace", "⌃⌥⌘Space"), .init("controlOptionV", "⌃⌥V")]
        let keys = [SettingsRow.Option("off", "Off"), .init("rightOption", "Right ⌥"), .init("rightCommand", "Right ⌘"), .init("fn", "Fn")]
        var rows: [SettingsRow] = [
            .picker("engine", "Backend", options: engines, selected: engine.rawValue),
            .value("modelName", "Model", Self.modelName[engine] ?? ""),
            // Parakeet tells the language itself, so like Droppy the row shows that instead of a picker.
            engine == .parakeet ? .value("language", "Language", "Auto Detect")
                : .picker("language", "Language", options: languageOptions(), selected: preferences.language ?? Self.macLanguage),
            .picker("shortcut", "Keyboard shortcut", options: shortcuts, selected: preferences.shortcut.rawValue),
            .picker("holdKey", "Hold to talk", options: keys, selected: preferences.holdKey.rawValue),
            .toggle("spaceAfter", "Space after each dictation", isOn: preferences.spaceAfter),
        ]
        if let taken = status.takenShortcut, preferences.shortcut != .off {
            rows.append(.note("taken", "\(taken) is already used by another shortcut, so it does nothing here. Pick the other shortcut, or hold a key instead."))
        }
        if preferences.shortcut == .off && preferences.holdKey == .off {
            rows.append(.note("off", "Pick a shortcut or a key to hold to start dictating."))
        }
        let footer = (Self.engineDetail[engine] ?? "") + " Every engine runs on this Mac: the audio is never saved or sent. Press Escape to drop what you said."
        var sections = [SettingsSection("dictate", footer: footer, rows: rows)]
        if engine != .apple {
            var modelRows: [SettingsRow] = []
            switch status.model?.state {
            case .downloading?:
                let size = status.model?.bytes.map { " of " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
                modelRows.append(.value("model", "Speech model", "Downloading \(Int((status.model?.progress ?? 0) * 100))%\(size)"))
            case .ready?: modelRows.append(.value("model", "Speech model", "Installed"))
            case .failed?:
                modelRows.append(.value("model", "Speech model", "Not downloaded"))
                modelRows.append(.note("modelProblem", status.model?.problem ?? "The model couldn't be downloaded."))
                modelRows.append(.button("retry", "Try Again"))
            case nil: modelRows.append(.value("model", "Speech model", "Getting ready"))
            }
            sections.append(SettingsSection("model", title: "Speech model", footer: "Until the model is installed, dictation uses Apple's engine.", rows: modelRows))
            sections.append(SettingsSection("settings", title: "Settings", rows: [
                .textField("vocabulary", "Custom vocabulary", detail: "Words and names it should spell your way, separated by commas",
                           text: preferences.vocabulary.joined(separator: ", "), placeholder: "Ledge, Sumit, SwiftUI"),
            ]))
        }
        if let problem { sections.insert(SettingsSection("problem", title: "Voice Transcribe isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["voice", "dictation", "dictate", "transcribe", "speech", "microphone", "language", "shortcut",
                                                 "engine", "parakeet", "whisper", "vocabulary", "words"])
    }

    static let engineDetail: [VoiceTranscribe.Engine: String] = [
        .apple: "Apple's engine is built in and shows your words as you speak, in 54 languages.",
        .parakeet: "Parakeet is the fastest and spells your custom vocabulary, in 25 European languages. It downloads about 600 MB once.",
        .whisper: "Whisper spells your custom vocabulary in about 99 languages, and is the slowest. It downloads about 650 MB once.",
    ]

    static let modelName: [VoiceTranscribe.Engine: String] = [.apple: "Built in", .parakeet: "Multilingual v3", .whisper: "Large v3 Turbo"]

    /// Whether the page should ask Ledge how the download is going.
    public var isDownloading: Bool { preferences.engine != .apple && status.model?.state == .downloading }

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
