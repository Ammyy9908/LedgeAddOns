import Foundation
import LedgeKit

extension ReaderModel {
    // MARK: Notch page

    public func page() -> NotchPage {
        NotchPage(title: "Read Aloud", symbol: "text.bubble", preferredWidth: 460, screen: shown)
    }

    private var shown: PageScreen {
        if isLocked {
            return PageScreen("locked", title: "Read Aloud", content: .empty(
                symbol: "exclamationmark.triangle", title: "Can't read your queue",
                detail: "It's still there and nothing is being saved over it. Turn the add-on off and on to try again."))
        }
        if screen == .player, let current { return player(current) }
        return queue
    }

    private var queue: PageScreen {
        var children: [PageNode] = [.hstack(spacing: 6, children: [
            .search(PageSearch(entryID, text: draft, placeholder: "Paste a link or some text", symbol: "link")),
            // For the iPhone too, whose Return key doesn't reach the add-on.
            .control(PageButton("add", title: "Add")),
        ])]
        children += voiceOffer
        var rows = saved.items.map { item in
            ListRow(item.id, title: item.title, subtitle: subtitle(item), symbol: symbol(item), acceptsFiles: true)
        }
        rows.append(ListRow("drop", title: rows.isEmpty ? "Drop a file here to hear it" : "Drop another file here",
                            subtitle: "PDF, Word, RTF, text or Markdown", symbol: "arrow.down.doc", acceptsFiles: true))
        children.append(.list(id: "queue", rows: rows))
        return PageScreen("queue", title: "Read Aloud", caption: notice, content: .vstack(spacing: 8, children: children))
    }

    /// Shown until the natural voices are here. Without them it's the Mac's own voice.
    private var voiceOffer: [PageNode] {
        switch status.model?.state {
        case .notInstalled, .failed:
            [.hstack(spacing: 6, children: [
                .label(PageLabel(status.model?.state == .failed ? "The voices didn't download" : "Natural English voices", symbol: "waveform", style: .secondary)), .spacer,
                .control(PageButton("voice-download", title: status.model?.state == .failed ? "Try again" : "Download…")),
            ])]
        case .downloading: [.progress(status.model?.progress ?? 0, label: "Downloading the voices")]
        case .ready, nil: []
        }
    }

    private func subtitle(_ item: Item) -> String {
        if item.isFinished { return "Heard" }
        let left = Self.minutes(left(item))
        if item.id == saved.current { return (isPlaying ? "Reading" : isStarting ? "Starting" : "Paused") + " · \(left) left" }
        return item.at == 0 ? left : left + " left"
    }

    private func symbol(_ item: Item) -> String {
        if item.isFinished { return "checkmark.circle" }
        return item.id == saved.current ? (isPlaying ? "speaker.wave.2.fill" : "pause.circle") : "doc.text"
    }

    private func player(_ item: Item) -> PageScreen {
        let playing = isPlaying || isStarting
        // Above the text, so the buttons stay put as sentences change length.
        var children: [PageNode] = [.hstack(spacing: 6, children: [
            .control(PageButton("earlier", title: "", symbol: "backward.fill", accessibilityLabel: "Back a sentence")),
            .control(PageButton("toggle", title: "", role: .accent, symbol: playing ? "pause.fill" : "play.fill", accessibilityLabel: playing ? "Pause" : "Play")),
            .control(PageButton("later", title: "", symbol: "forward.fill", accessibilityLabel: "Next sentence")),
            .spacer,
        ] + Self.speeds.map { speed in
            .control(PageButton("speed:\(speed)", title: Self.name(speed), role: speed == saved.speed ? .selected : .secondary,
                                accessibilityLabel: "\(Self.name(speed)) speed"))
        }), .progress(item.isFinished ? 1 : Double(item.at) / Double(max(item.count, 1)), label: item.isFinished ? "Heard" : Self.minutes(left(item)) + " left")]
        if isLoaded, sentences.indices.contains(item.at) {
            if item.at > 0 { children.append(.text(Self.short(sentences[item.at - 1], 60), style: .secondary)) }
            children.append(.panel(.vstack(spacing: 2, children: Self.lines(sentences[item.at]).map { .text($0, style: .body) })))
            if item.at + 1 < sentences.count { children.append(.text(Self.short(sentences[item.at + 1], 60), style: .secondary)) }
        }
        return PageScreen("player-" + item.id, depth: 1, title: Self.short(item.title, 34),
                          caption: notice ?? (isStarting ? "Getting the voice ready…" : nil), back: true,
                          actions: [PageAction("again", symbol: "arrow.counterclockwise", label: "Start over"),
                                    PageAction("delete", symbol: "trash", label: "Remove from the queue", destructive: true)],
                          content: .vstack(spacing: 10, children: children))
    }

    static func name(_ speed: Double) -> String { speed.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))) + "×" }

    /// The sentence broken between words: Ledge draws each text on a page as one line.
    static func lines(_ text: String) -> [String] {
        text.split(separator: " ").reduce(into: [String]()) { lines, word in
            if let last = lines.last, last.count + word.count < 46 { lines[lines.count - 1] = last + " " + word } else { lines.append(String(word)) }
        }
    }

    static func short(_ text: String, _ length: Int) -> String { text.count > length ? text.prefix(length - 1) + "…" : text }

    // MARK: Widget (also the iPhone tile)

    public func widget() -> Widget {
        func content(_ length: Int) -> WidgetNode {
            guard let item = current, !item.isFinished || next == nil else {
                guard let next else { return .text("Nothing to read", style: .secondary) }
                return .vstack(spacing: 8, children: [.text(Self.short(next.title, length), style: .body), .text(Self.minutes(left(next)), style: .secondary),
                                                      .button(id: "toggle", title: "Play", symbol: "play.fill")])
            }
            let playing = isPlaying || isStarting
            var buttons: [WidgetNode] = [.button(id: "toggle", title: playing ? "Pause" : "Play", symbol: playing ? "pause.fill" : "play.fill")]
            if next != nil { buttons.append(.button(id: "skip", title: "Next", symbol: "forward.end.fill")) }
            return .vstack(spacing: 8, children: [
                .text(Self.short(item.title, length), style: .body),
                .text(item.isFinished ? "Heard" : Self.minutes(left(item)) + " left", style: .secondary),
                .hstack(spacing: 6, children: buttons),
            ])
        }
        return Widget("read-aloud", title: "Read Aloud", symbol: "text.bubble", size: .medium, content: content(36), compactContent: content(16))
    }

    // MARK: Beside the notch

    public func activities() -> [LiveActivity] {
        guard isPlaying, let item = current else { return [] }
        let left = Self.minutes(left(item))
        return [LiveActivity("reading", symbol: "text.bubble", text: left + " · " + Self.short(item.title, 24),
                             progress: .fraction(Double(item.at) / Double(max(item.count, 1))),
                             accessibilityValue: "Reading \(Self.short(item.title, 60)), \(left) left")]
    }

    // MARK: Shelf menu

    public func shareTarget() -> ShareTarget {
        ShareTarget(title: "Read Aloud", symbol: "text.bubble", destinations: [ShareDestination("queue", title: "Read it aloud", symbol: "speaker.wave.2")])
    }

    // MARK: Settings

    public func settingsPage() -> SettingsPage {
        let natural = hasNatural ? status.voices.filter(\.isNatural) : []
        // Ledge draws 50 choices. Other languages get their voice without being chosen, so only English and the Mac's own are listed.
        let own = Set(["en", Locale.current.language.languageCode?.identifier ?? "en"])
        let mac = status.voices.filter { !$0.isNatural && ($0.id == saved.voice || own.contains(String($0.language.prefix { $0 != "-" }))) }
            .sorted { ($0.language, $0.name) < ($1.language, $1.name) }.prefix(49 - natural.count)
        let options = [SettingsRow.Option("auto", "Best for the text")] + (natural + mac).map { voice in
            let place = Locale(identifier: "en_US").localizedString(forIdentifier: voice.language) ?? voice.language
            return SettingsRow.Option(voice.id, "\(voice.name), \(voice.isNatural ? "natural, " : "")\(place)")
        }
        var sections = [SettingsSection("voice", title: "Voice", footer: "Text in another language gets a voice your Mac has for it.", rows: [
            .picker("voice", "Voice", options: options, selected: options.contains { $0.id == saved.voice } ? saved.voice! : "auto"),
            .picker("speed", "Speed", options: Self.speeds.map { .init("\($0)", Self.name($0)) }, selected: "\(saved.speed)"),
        ])]
        if let model = status.model {
            let size = model.bytes.map { ", " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
            let rows: [SettingsRow] = switch model.state {
            case .notInstalled: [.button("voice-download", "Download…", detail: "Natural English voices" + size)]
            case .downloading: [.value("voice-progress", "Downloading", "\(Int((model.progress ?? 0) * 100))%"),
                                .button("voice-delete", "Cancel", detail: "Stop and remove what's downloaded")]
            case .ready: [.button("voice-delete", "Delete…", detail: "Natural English voices" + size, destructive: true,
                                  confirm: .init("Delete the natural voices?", message: "Read Aloud uses your Mac's voices until you download them again.", confirmTitle: "Delete"))]
            case .failed: [.note("voice-problem", model.problem ?? "The voices couldn't be downloaded."),
                           .button("voice-download", "Try Again…", detail: "Download the voices again")]
            }
            sections.append(SettingsSection("natural", title: "Natural voices", footer: "Ledge asks before downloading, and says where the voices come from and their licence.", rows: rows))
        }
        sections.append(SettingsSection("queue", rows: [
            .button("clear", "Clear Queue…", detail: saved.items.count == 1 ? "1 text" : "\(saved.items.count) texts", destructive: true,
                    confirm: .init("Clear the queue?", message: "This removes every text and where you were in it. Your files stay as they are.", confirmTitle: "Clear")),
        ]))
        return SettingsPage(sections, keywords: ["read", "listen", "voice", "speech", "article", "pdf"])
    }
}
