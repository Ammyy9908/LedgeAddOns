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
        let engines = [SettingsRow.Option("apple", "Apple"), .init("parakeet", "Parakeet"), .init("whisper", "Whisper")]
        var engineRows: [SettingsRow] = [.picker("engine", "Engine", detail: Self.engineDetail[preferences.engine], options: engines, selected: preferences.engine.rawValue)]
        if let model = status.model, preferences.engine != .apple {
            let size = model.bytes.map { " of about " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
            switch model.state {
            case .downloading:
                engineRows.append(.note("model", "Downloading the model: \(Int((model.progress ?? 0) * 100))%\(size). Until it's ready, dictation uses Apple's engine."))
            case .ready:
                engineRows.append(.note("model", "The model is downloaded and ready."))
            case .failed:
                engineRows.append(.note("model", (model.problem ?? "The model couldn't be downloaded.") + " Dictation uses Apple's engine for now."))
                engineRows.append(.button("retry", "Try Again", detail: "Download the model again"))
            }
        }
        if preferences.engine != .apple {
            engineRows.append(.textField("vocabulary", "Words", detail: "Names and terms to spell your way, separated by commas",
                                         text: preferences.vocabulary.joined(separator: ", "), placeholder: "Ledge, Sumit, SwiftUI"))
        }
        var textRows: [SettingsRow] = []
        if preferences.engine == .parakeet {
            textRows.append(.note("language", "Parakeet hears which of its 25 European languages you speak. For others, pick Apple or Whisper."))
        } else {
            textRows.append(.picker("language", "Language", options: languageOptions(), selected: preferences.language ?? Self.macLanguage))
        }
        textRows.append(.toggle("spaceAfter", "Space after each dictation", detail: "So the next one doesn't run into it", isOn: preferences.spaceAfter))
        let footer = preferences.engine == .apple
            ? "While you talk the notch shows your newest words. When you finish, Ledge types them where you're typing, or copies them if nothing there takes text. Press Escape to drop what you said."
            : "While you talk the notch shows that it's listening; when you finish, the model turns it all into text and Ledge types it where you're typing, or copies it if nothing there takes text. Press Escape to drop what you said."
        var sections = [
            SettingsSection("dictate", title: "Dictate", footer: footer, rows: dictateRows),
            SettingsSection("engine", title: "Speech to text", footer: "Every engine runs on this Mac. The audio is never saved or sent, and the add-on never hears you or sees the text.", rows: engineRows),
            SettingsSection("text", title: "Text", rows: textRows),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Voice Transcribe isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["voice", "dictation", "dictate", "transcribe", "speech", "microphone", "language", "shortcut",
                                                 "engine", "parakeet", "whisper", "vocabulary", "words"])
    }

    static let engineDetail: [VoiceTranscribe.Engine: String] = [
        .apple: "Built in. Shows your words as you speak, in 54 languages",
        .parakeet: "Fast and spells your Words. 25 European languages. Downloads about 600 MB",
        .whisper: "Spells your Words, in about 99 languages. The slowest. Downloads about 650 MB",
    ]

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
