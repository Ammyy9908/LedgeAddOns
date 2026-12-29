import Foundation
import LedgeKit

/// The person's choices, kept between launches. Whether captions are on isn't: they only start when asked for.
public struct Choices: Codable, Equatable, Sendable {
    public var options: LedgeKit.Captions
    /// The languages used last, newest first, one click away on the page.
    public var spoken: [String]
    public var translations: [String]

    public init(options: LedgeKit.Captions = .init(), spoken: [String] = [], translations: [String] = []) {
        (self.options, self.spoken, self.translations) = (options, spoken, translations)
    }
}

public enum Effect: Equatable, Sendable {
    case start(LedgeKit.Captions), stop, openSettings
}

public struct CaptionsModel: Sendable {
    public var choices = Choices()
    public var status = LedgeKit.Captions.Status()
    static let recent = 2

    public init() {}

    public var isOn: Bool { status.state != .off }

    /// Fills in a language when there's none yet, or when the chosen one is gone: the Mac's own, or English.
    public mutating func settle(macLanguage: String = Locale.current.identifier(.bcp47)) {
        let ids = status.languages.map(\.id)
        guard !ids.isEmpty else { return }
        if let chosen = choices.options.language, ids.contains(chosen) { return }
        let code = macLanguage.prefix { $0 != "-" }
        pick(spoken: ids.first { $0 == macLanguage } ?? ids.first { $0.prefix { $0 != "-" } == code } ?? ids.first { $0 == "en-US" } ?? ids[0])
    }

    public mutating func handle(_ event: SurfaceEvent) -> [Effect] {
        switch (event.control, event.action) {
        case ("toggle", .pressed): return [isOn ? .stop : .start(choices.options)]
        case ("more:spoken", .pressed), ("more:into", .pressed): return [.openSettings]
        case ("language", .picked(let id)): pick(spoken: id)
        case ("translate", .picked(let id)): pick(translation: id == "off" ? nil : id)
        case ("size", .picked(let size)): choices.options.textSize = .init(rawValue: size) ?? .medium
        case ("original", .toggled(let on)): choices.options.showsOriginal = on
        case (let control, .pressed) where control.hasPrefix("spoken:"): pick(spoken: String(control.dropFirst(7)))
        case (let control, .pressed) where control.hasPrefix("into:"):
            let id = String(control.dropFirst(5))
            pick(translation: id == "off" ? nil : id)
        default: return []
        }
        // Captions that are on take the change straight away.
        return isOn ? [.start(choices.options)] : []
    }

    private mutating func pick(spoken id: String) {
        choices.options.language = id
        choices.spoken = Self.adding(id, to: choices.spoken, among: status.languages.map(\.id))
    }

    private mutating func pick(translation id: String?) {
        choices.options.translateTo = id
        if let id { choices.translations = Self.adding(id, to: choices.translations, among: status.translations) }
    }

    /// Choosing one of the two on the page leaves them where they are, so buttons don't move under the pointer.
    private static func adding(_ id: String, to list: [String], among known: [String]) -> [String] {
        let list = Array(list.filter { known.contains($0) }.prefix(recent))
        return list.contains(id) ? list : Array(([id] + list).prefix(recent))
    }

    // MARK: Surfaces

    public static func name(_ language: String) -> String {
        Locale(identifier: "en_US").localizedString(forIdentifier: language) ?? language
    }

    /// A button's name for a language: "English", or "English (GB)" beside another English.
    static func shortName(_ language: String, among others: [String]) -> String {
        let code = language.prefix { $0 != "-" }
        guard others.contains(where: { $0 != language && $0.prefix { $0 != "-" } == code }) else { return name(String(code)) }
        return Locale(identifier: language).region.map { "\(name(String(code))) (\($0.identifier))" } ?? name(language)
    }

    /// Set to translate a language into itself, usually because the one being spoken was never picked. Ledge would hear
    /// it as the wrong language and have nothing to translate.
    private var needsSpokenLanguage: Bool {
        guard let spoken = choices.options.language, let into = choices.options.translateTo else { return false }
        let (from, to) = (Locale.Language(identifier: spoken), Locale.Language(identifier: into))
        return from.languageCode == to.languageCode && from.script == to.script
    }
    private var needsSpokenText: String {
        "Both are \(Self.shortName(choices.options.translateTo ?? "", among: [])). Pick the language you'll hear."
    }

    /// Like "German → English".
    private var pair: String {
        if needsSpokenLanguage { return needsSpokenText }
        let spoken = choices.options.language.map(Self.name) ?? "Your Mac's language"
        return choices.options.translateTo.map { "\(spoken) → \(Self.name($0))" } ?? spoken
    }

    private var title: String { status.state == .starting ? "Getting ready…" : isOn ? "Captions are on" : "Captions are off" }

    public func page() -> NotchPage {
        let options = choices.options
        var children: [PageNode] = [
            .hstack(spacing: 8, children: [
                .text(title, style: .body), .spacer,
                .control(PageButton("toggle", title: isOn ? "Stop" : "Start", role: .accent, symbol: isOn ? "stop.fill" : "play.fill",
                                    accessibilityLabel: isOn ? "Stop captions" : "Start captions")),
            ]),
            .panel(.vstack(spacing: 8, children: [
                Self.row("They're speaking", choices.spoken.map {
                    PageButton("spoken:" + $0, title: Self.shortName($0, among: choices.spoken), role: $0 == options.language ? .selected : .secondary,
                               accessibilityLabel: Self.name($0))
                } + [PageButton("more:spoken", title: "Other…", role: needsSpokenLanguage ? .accent : .secondary, accessibilityLabel: "Choose another spoken language in Settings")]),
                Self.row("Translate into", [PageButton("into:off", title: "Off", role: options.translateTo == nil ? .selected : .secondary, accessibilityLabel: "Don't translate")]
                    + choices.translations.map {
                        PageButton("into:" + $0, title: Self.shortName($0, among: choices.translations), role: $0 == options.translateTo ? .selected : .secondary,
                                   accessibilityLabel: Self.name($0))
                    } + [PageButton("more:into", title: "Other…", role: .secondary, accessibilityLabel: "Choose another translation in Settings")]),
            ])),
        ]
        if needsSpokenLanguage { children.append(.label(PageLabel(needsSpokenText, symbol: "exclamationmark.triangle.fill", tint: .orange))) }
        if let problem = status.problem { children.append(.label(PageLabel(problem, symbol: "exclamationmark.triangle", style: .secondary))) }
        return NotchPage(title: "Captions", symbol: "captions.bubble", preferredWidth: 460, screen: PageScreen(
            "captions", title: "Captions", content: .vstack(spacing: 10, children: children)))
    }

    /// A name at the left, its choices at the right.
    private static func row(_ name: String, _ buttons: [PageButton]) -> PageNode {
        .hstack(spacing: 6, children: [.text(name, style: .secondary), .spacer] + buttons.map { .control($0) })
    }

    public func widget() -> Widget {
        let button = WidgetNode.button(id: "toggle", title: isOn ? "Stop" : "Start", symbol: isOn ? "stop.fill" : "play.fill")
        return Widget("captions", title: "Captions", symbol: "captions.bubble", size: .medium,
                      content: .vstack(spacing: 8, children: [.text(title, style: .body), .text(pair, style: .secondary), button]),
                      compactContent: .vstack(spacing: 6, children: [.text(isOn ? "On" : "Off", style: .body), button]))
    }

    public func shortcuts() -> [AddOnShortcut] { [AddOnShortcut("toggle", title: "Start or stop captions", key: "C")] }

    public func settingsPage() -> SettingsPage {
        let options = choices.options
        let languages = status.languages.map { SettingsRow.Option($0.id, Self.name($0.id) + ($0.isInstalled ? "" : " (downloads)")) }
            .sorted { $0.title < $1.title }
        let translations = [SettingsRow.Option("off", "Don't translate")]
            + status.translations.map { SettingsRow.Option($0, Self.name($0)) }.sorted { $0.title < $1.title }.prefix(49)
        guard !languages.isEmpty else {
            return SettingsPage([SettingsSection("none", rows: [.note("unavailable", "This Mac can't make captions yet. They need macOS 26 and Apple's speech model.")])])
        }
        return SettingsPage([
            SettingsSection("languages", title: "Languages", footer: (needsSpokenLanguage ? needsSpokenText + " " : "") + "Pick the language you'll hear: captions can't tell by themselves, and the wrong one gives nonsense. Your Mac gets the ones marked “downloads” from Apple the first time, and asks before getting a translation.", rows: [
                .picker("language", "They're speaking", options: languages, selected: options.language ?? languages[0].id),
                .picker("translate", "Translate into", options: Array(translations), selected: options.translateTo ?? "off"),
                .toggle("original", "Show the original too", detail: "A small line above the translation", isOn: options.showsOriginal),
            ]),
            SettingsSection("look", footer: "Captions cover everything your Mac plays, calls included, and stop when it sleeps. Nothing is saved. Some places have rules about tools like this on calls.", rows: [
                .picker("size", "Text size", options: [.init("small", "Small"), .init("medium", "Medium"), .init("large", "Large")], selected: options.textSize.rawValue),
            ]),
        ], keywords: ["captions", "subtitles", "translate", "language", "live"])
    }
}
