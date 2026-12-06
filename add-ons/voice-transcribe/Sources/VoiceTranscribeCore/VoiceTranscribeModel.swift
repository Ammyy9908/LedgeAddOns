import Foundation
import LedgeKit

public struct VoiceTranscribeModel: Sendable {
    /// What the person chose, saved as Ledge's options are, since the two are the same choices.
    public var preferences: VoiceTranscribe
    /// What Ledge said: whether the shortcut is taken, and the languages it can dictate.
    public var status = VoiceTranscribe.Status()
    public var problem: String?
    /// What the Statistics card shows: "overview" (the numbers for `period`) or "activity" (a year of days).
    public var statisticsView = "overview"
    /// "all", "today", "week" (last 7 days), "month" (last 30 days) or "year" (since 1 January).
    public var period = "all"

    /// The language picker's choice for the Mac's own language.
    static let macLanguage = "mac"

    public init(preferences: VoiceTranscribe = .init()) { self.preferences = preferences }

    /// Applies a settings change, returning whether the options should go to Ledge.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        var next = preferences
        switch (event.control, event.action) {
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

    /// Applies a change to what the page shows, not to Ledge's options: the Statistics card's view or period.
    /// Returns whether the page should be drawn again.
    public mutating func show(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage, case .picked(let raw) = event.action else { return false }
        switch event.control {
        case "statisticsView" where Self.views.map(\.id).contains(raw) && raw != statisticsView: statisticsView = raw
        case "period" where Self.periods.map(\.id).contains(raw) && raw != period: period = raw
        default: return false
        }
        return true
    }

    /// What a Speech model button asks Ledge to do with the model, if it's one of them. Ledge asks the person
    /// before any download.
    public func modelAction(_ event: SurfaceEvent) -> VoiceTranscribe.ModelAction? {
        guard event.surface == Surface.settingsPage, event.action == .pressed, preferences.engine != .apple else { return nil }
        return switch event.control {
        case "download", "reinstall": .download
        case "deleteModel", "cancelDownload": .delete
        default: nil
        }
    }

    static let views = [SettingsRow.Option("overview", "Overview"), .init("activity", "Activity")]
    static let periods = [SettingsRow.Option("all", "All time"), .init("today", "Today"), .init("week", "Last 7 days"),
                          .init("month", "Last 30 days"), .init("year", "This year")]

    /// The words typed in the Words field: split at commas and new lines, trimmed, without repeats, within limits.
    static func words(_ text: String) -> [String] {
        var seen = Set<String>()
        let words = text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(VoiceTranscribe.maximumWordLength)) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return Array(words.prefix(VoiceTranscribe.maximumWords))
    }

    /// Laid out like Droppy's Voice Transcribe: statistics, one group of choices, then the speech model, then the vocabulary.
    public func settingsPage(today: Date = Date()) -> SettingsPage {
        let engine = preferences.engine
        let engines = [SettingsRow.Option("apple", "Apple"), .init("parakeet", "Parakeet"), .init("whisper", "Whisper")]
        let shortcuts = [SettingsRow.Option("off", "Off"), .init("controlOptionCommandSpace", "⌃⌥⌘Space"), .init("controlOptionV", "⌃⌥V")]
        let keys = [SettingsRow.Option("off", "Off"), .init("rightOption", "Right ⌥"), .init("rightCommand", "Right ⌘"), .init("fn", "Fn")]
        // Each detail is long enough for Ledge to put it behind an ⓘ, as Droppy does.
        var rows: [SettingsRow] = [
            .picker("engine", "Backend", detail: (Self.engineDetail[engine] ?? "") + " Every engine runs on this Mac: the audio is never saved or sent.",
                    options: engines, selected: engine.rawValue),
            .value("modelName", "Model", Self.modelName[engine] ?? "", detail: "The speech model the backend uses. Parakeet and Whisper keep theirs in Ledge's Application Support folder."),
            // Parakeet tells the language itself, so like Droppy the row shows that instead of a picker.
            engine == .parakeet
                ? .value("language", "Language", "Auto Detect", detail: "Parakeet hears which of its 25 European languages you speak. For others, pick Apple or Whisper.")
                : .picker("language", "Language", detail: "The language you speak. The Mac's language follows System Settings, so it changes when that does.",
                          options: languageOptions(), selected: preferences.language ?? Self.macLanguage),
            .picker("shortcut", "Keyboard shortcut", detail: "Press to start dictating and again to finish. Press Escape to drop what you said instead.",
                    options: shortcuts, selected: preferences.shortcut.rawValue),
            .picker("holdKey", "Hold to talk", detail: "Hold the key while you talk and let go to finish. A quick tap, or using it with another key, does nothing.",
                    options: keys, selected: preferences.holdKey.rawValue),
            .toggle("spaceAfter", "Space after each dictation", detail: "Types a space after the text, so the next dictation doesn't run into the last one.",
                    isOn: preferences.spaceAfter),
        ]
        if let taken = status.takenShortcut, preferences.shortcut != .off {
            rows.append(.note("taken", "\(taken) is already used by another shortcut, so it does nothing here. Pick the other shortcut, or hold a key instead."))
        }
        if preferences.shortcut == .off && preferences.holdKey == .off {
            rows.append(.note("off", "Pick a shortcut or a key to hold to start dictating."))
        }
        var sections = [SettingsSection("dictate", rows: rows)]
        if let statistics = status.statistics { sections.insert(statisticsSection(statistics, today: today), at: 0) }
        if engine != .apple {
            let help = "A third-party model Ledge downloads from Hugging Face, only after you agree, and keeps on this Mac. Until it's installed, dictation uses Apple's engine."
            let name = engine == .parakeet ? "Parakeet" : "Whisper"
            let size = status.model?.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            var modelRows: [SettingsRow] = []
            switch status.model?.state {
            case .downloading?:
                let text = status.model?.progress.map { "Downloading \(Int($0 * 100))%" + (size.map { " of " + $0 } ?? "") } ?? "Loading"
                modelRows.append(.value("model", "Speech model", text, detail: help))
                if status.model?.progress != nil { modelRows.append(.button("cancelDownload", "Cancel", detail: "Stop downloading and remove what's downloaded")) }
            case .ready?:
                modelRows.append(.value("model", "Speech model", "✓ Installed  \(Self.modelName[engine] ?? "")", detail: help))
                modelRows.append(.button("reinstall", "Reinstall…", detail: "Download the model again"))
                modelRows.append(.button("deleteModel", "Delete…", detail: "Remove the model from this Mac", destructive: true,
                                         confirm: .init("Delete the \(name) model?", message: "Dictation uses Apple's engine until you download it again.", confirmTitle: "Delete")))
            case .failed?:
                modelRows.append(.value("model", "Speech model", "Not installed", detail: help))
                modelRows.append(.note("modelProblem", status.model?.problem ?? "The model couldn't be downloaded."))
                modelRows.append(.button("download", "Try Again…", detail: "Download the model again"))
            case .notInstalled?, nil:
                modelRows.append(.value("model", "Speech model", "Not installed", detail: help))
                modelRows.append(.button("download", "Download…", detail: "\(Self.modelName[engine] ?? name)" + (size.map { ", about " + $0 } ?? "")))
            }
            sections.append(SettingsSection("model", title: "Speech model", footer: "Ledge asks before downloading, and says where the model comes from and its licence.", rows: modelRows))
            sections.append(SettingsSection("settings", title: "Settings", rows: [
                .textField("vocabulary", "Custom vocabulary", detail: "Words and names it should spell your way, separated by commas",
                           text: preferences.vocabulary.joined(separator: ", "), placeholder: "Ledge, Sumit, SwiftUI"),
            ]))
        }
        if let problem { sections.insert(SettingsSection("problem", title: "Voice Transcribe isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["voice", "dictation", "dictate", "transcribe", "speech", "microphone", "language", "shortcut",
                                                 "engine", "parakeet", "whisper", "vocabulary", "words", "statistics"])
    }

    /// Droppy's Statistics card: Overview shows the period's numbers side by side, Activity a year of days.
    func statisticsSection(_ statistics: VoiceTranscribe.Statistics, today: Date) -> SettingsSection {
        let accessory = SettingsRow.picker("statisticsView", "View", options: Self.views, selected: statisticsView)
        if statisticsView == "activity" {
            let words = Dictionary(statistics.days.map { ($0.date, Double($0.words)) }, uniquingKeysWith: +)
            let counts = (0..<VoiceTranscribe.Statistics.maximumDays).reversed().map { back in
                words[Self.day(Calendar.current.date(byAdding: .day, value: -back, to: today) ?? today)] ?? 0
            }
            return SettingsSection("statistics", title: "Statistics", rows: [.activity("activity", counts: counts, lastDay: Self.day(today))],
                                   accessory: accessory)
        }
        let shown = period(of: statistics, today: today)
        return SettingsSection("statistics", title: "Statistics", rows: [
            .picker("period", "Period", detail: "Counted by Ledge on this Mac, never the words. Time saved compares typing the same words at 40 a minute.",
                    options: Self.periods, selected: period),
            .figures("figures", [
                .init("Words per minute", shown.wordsPerMinute.map { String(Int($0.rounded())) } ?? "–"),
                .init("Time saved", Self.duration(shown.secondsSaved())),
                .init("Total words", shown.words.formatted()),
            ]),
        ], accessory: accessory)
    }

    /// The totals for the chosen period, from Ledge's days; all time is Ledge's own totals.
    func period(of statistics: VoiceTranscribe.Statistics, today: Date) -> VoiceTranscribe.Statistics {
        let calendar = Calendar.current
        let first: Date? = switch period {
        case "today": today
        case "week": calendar.date(byAdding: .day, value: -6, to: today)
        case "month": calendar.date(byAdding: .day, value: -29, to: today)
        case "year": calendar.date(from: calendar.dateComponents([.year], from: today))
        default: nil
        }
        guard let first else { return statistics }
        let from = Self.day(first)
        return statistics.days.filter { $0.date >= from }.reduce(into: VoiceTranscribe.Statistics()) {
            $0.words += $1.words; $0.seconds += $1.seconds; $0.dictations += $1.dictations
        }
    }

    /// Like "2026-12-05", on the Mac's calendar, as Ledge names its days.
    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        (formatter.dateFormat, formatter.locale) = ("yyyy-MM-dd", Locale(identifier: "en_US_POSIX"))
        return formatter.string(from: date)
    }

    static let engineDetail: [VoiceTranscribe.Engine: String] = [
        .apple: "Apple's engine is built in and shows your words as you speak, in 54 languages.",
        .parakeet: "Parakeet is the fastest and spells your custom vocabulary, in 25 European languages. Its model is about 600 MB.",
        .whisper: "Whisper spells your custom vocabulary in about 99 languages, and is the slowest. Its model is about 650 MB.",
    ]

    /// Like "11 sec", "3 min 20 sec" or "2 hr 5 min".
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        if hours > 0 { return minutes > 0 ? "\(hours) hr \(minutes) min" : "\(hours) hr" }
        if minutes > 0 { return rest > 0 ? "\(minutes) min \(rest) sec" : "\(minutes) min" }
        return "\(rest) sec"
    }

    static let modelName: [VoiceTranscribe.Engine: String] = [.apple: "Built in", .parakeet: "Multilingual v3", .whisper: "Large v3 Turbo"]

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
