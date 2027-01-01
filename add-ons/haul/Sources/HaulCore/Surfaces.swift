import Foundation
import LedgeKit

private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

private func length(_ seconds: Double) -> String {
    Duration.seconds(seconds.rounded()).formatted(seconds >= 3600 ? .time(pattern: .hourMinuteSecond) : .time(pattern: .minuteSecond))
}

extension Problem {
    var canRetry: Bool {
        switch self {
        case .refused, .offline, .full, .cannotSave, .stopped, .unreadable: true
        default: false
        }
    }

    var isStop: Bool { if case .stopped = self { true } else { false } }

    var title: String {
        switch self {
        case .notALink: "That isn't a web link"
        case .youTube: "YouTube isn't supported"
        case .noVideo: "Can't find a video at that link"
        case .silent: "This video has no sound"
        case .several: "That link has several videos"
        case .live: "Live video isn't supported"
        case .signIn: "This one needs you to sign in"
        case .protected: "This video is copy-protected"
        case .refused: "The site is refusing downloads"
        case .gone: "Nothing is at that link"
        case .offline: "Couldn't reach the site"
        case .full: "Not enough space"
        case .cannotSave: "Couldn't save the file"
        case .stopped(let percent): percent.map { $0 > 0 ? "Stopped at \($0)%" : "Stopped before it started" } ?? "Stopped partway"
        case .unreadable: "Couldn't read this site"
        }
    }

    var detail: String {
        switch self {
        case .notALink: "Links start with https://"
        case .youTube: "Links from other sites may work."
        case .noVideo: "Open the video's own page and use its link."
        case .silent: "Use its link again and choose Video."
        case .several: "Open the one you want and use its link."
        case .live: "Try again once it's over and the site has a recording."
        case .signIn: "Signing in isn't supported, so this video can't be saved."
        case .protected: "It can't be saved."
        case .refused: "It may be busy, or not allow it. Try later."
        case .gone: "The video may have been taken down."
        case .offline: "Check your connection. What's already here is kept."
        case .full: "Make some room and try again. What's already here is kept."
        case .cannotSave: "Check that the folder in Settings is there, and that Ledge may use it, in System Settings, Privacy & Security."
        case .stopped: "Ledge quit. Continue picks up from what's already here."
        case .unreadable: "Sites change, and yt-dlp catches up in its updates."
        }
    }
}

extension Kind {
    var title: String {
        switch self {
        case .video: "Video"
        case .best: "Best quality"
        case .audio: "Audio"
        }
    }

    var symbol: String {
        switch self {
        case .video: "film"
        case .best: "sparkles.tv"
        case .audio: "waveform"
        }
    }
}

extension Choice {
    var subtitle: String {
        if isFromVideo { return "M4A, taken from the video" + (size.map { " (a \(HaulCore.size($0)) download)" } ?? "") }
        return [height.map { "\($0)p" }, ext.isEmpty ? nil : ext.uppercased(), size.map(HaulCore.size)].compactMap { $0 }.joined(separator: " · ")
    }
}

extension HaulModel {
    static let symbol = "arrow.down.to.line"

    public static let shortcut = AddOnShortcut("paste", title: "Save the video at the copied link", key: "D")

    var isHomeEmpty: Bool { current == nil && waiting.isEmpty && failed.isEmpty && saved.recent.isEmpty }

    public func page() -> NotchPage {
        NotchPage(title: "Haul", symbol: Self.symbol, size: isHomeEmpty || missing != nil ? .medium : .large, screen: screen())
    }

    private func screen() -> PageScreen {
        if let missing, current == nil {
            return PageScreen("missing", title: "Haul", caption: notice, content: .vstack(spacing: 8, children: [
                .empty(symbol: "shippingbox", title: "Needs " + missing.names.joined(separator: " and "),
                       detail: "Haul uses the copies Homebrew installs. Run this in a terminal, then open this page again."),
                .panel(.text(missing.command, style: .body)),
                buttons(PageButton("install", title: "Copy command", role: .accent)),
            ]))
        }
        switch front {
        case .home: return home()
        case .looking(let url):
            return PageScreen("looking", depth: 1, title: "Haul", caption: notice, content: .vstack(spacing: 8, children: [
                .empty(symbol: "magnifyingglass", title: "Looking at \(String(Link.site(url).prefix(60)))…", detail: nil),
                buttons(PageButton("stop", title: "Cancel", role: .secondary)),
            ]))
        case .choosing(let video):
            let about = [Link.site(video.url), video.seconds.map(length)].compactMap { $0 }.joined(separator: " · ")
            return PageScreen("choosing", depth: 2, caption: notice ?? about, back: true, content: .vstack(spacing: 8, children: [
                name(video.title),
                .list(id: "choices", rows: video.choices.map { ListRow($0.kind.rawValue, title: $0.kind.title, subtitle: $0.subtitle, symbol: $0.kind.symbol) }),
            ]))
        case .refused(let problem, let url):
            return trouble(problem, about: Link.site(url), buttons: (problem.canRetry ? [PageButton("again", title: "Try Again", role: .accent)] : [])
                + [PageButton("paste", title: "Paste another link", role: problem.canRetry ? .secondary : .accent)])
        case .item(let id): return item(id) ?? home()
        }
    }

    private func home() -> PageScreen {
        guard !isHomeEmpty else {
            return PageScreen("home", title: "Haul", caption: notice, content: .vstack(spacing: 8, children: [
                .empty(symbol: Self.symbol, title: "Drop a video's link on the notch",
                       detail: "Only save videos you made, or have permission to keep."),
                buttons(PageButton("paste", title: "Paste link", role: .accent)),
            ]))
        }
        let rows = waiting.map { ListRow($0.id, title: $0.video.title, subtitle: "Waiting · " + $0.choice.kind.title, symbol: "clock") }
            + failed.map { ListRow($0.download.id, title: $0.download.video.title, subtitle: ($0.problem.isStop ? "" : "Not saved · ") + $0.problem.title, symbol: $0.problem.isStop ? "pause.circle" : "exclamationmark.triangle") }
            + saved.recent.map { ListRow($0.id, title: $0.title, subtitle: "Saved " + $0.date.formatted(date: .abbreviated, time: .shortened), symbol: $0.kind.symbol) }
        let again = failed.filter(\.problem.canRetry)
        return PageScreen("home", title: "Haul", caption: notice,
                          actions: [PageAction("paste", symbol: "doc.on.clipboard", label: "Paste link")]
                            + (again.count < 2 ? [] : [PageAction("all", symbol: "arrow.clockwise", label: again.allSatisfy(\.problem.isStop) ? "Continue all" : "Try all again")])
                            + (saved.recent.isEmpty ? [] : [PageAction("clear", symbol: "xmark.bin", label: "Clear saved videos from this list. The files stay.")]),
                          content: .vstack(spacing: 10, children: (current.map { [progress($0)] } ?? [])
                            + (rows.isEmpty ? [] : [.list(id: "items", rows: rows)])))
    }

    private func progress(_ download: Download) -> PageNode {
        .vstack(spacing: 6, children: [name(download.video.title)]
            + (headway.fraction.map { [.progress($0, label: nil)] } ?? [])
            + [.hstack(spacing: 8, children: [.text(line(download.choice), style: .secondary), .spacer,
                                              .control(PageButton("cancel-" + download.id, title: "Cancel", role: .secondary))])])
    }

    /// One row's own screen. Nil when it has just started downloading, or was cleared.
    private func item(_ id: String) -> PageScreen? {
        if let file = saved.recent.first(where: { $0.id == id }) {
            let url = URL(fileURLWithPath: file.path)
            return PageScreen("item-" + id, depth: 1, title: "Saved", caption: notice, back: true, content: .vstack(spacing: 10, children: [
                name(file.title),
                .label(PageLabel("In " + String(url.deletingLastPathComponent().lastPathComponent.prefix(60)), symbol: "checkmark.circle.fill", tint: .green, tintsText: false)),
            ] + (file.plays ? [] : [paragraph("QuickTime can't play \(url.pathExtension.uppercased()) like this. It may need another player.")]) + [
                buttons(PageButton("open", title: "Open", role: .accent), PageButton("finder", title: "Show in Finder", role: .secondary)),
            ]))
        }
        if let failure = failed.first(where: { $0.download.id == id }) {
            return trouble(failure.problem, about: failure.download.video.title, buttons:
                (failure.problem.canRetry ? [PageButton("again", title: failure.problem.isStop ? "Continue" : "Try Again", role: .accent)] : []) + [PageButton("remove", title: "Remove", role: .secondary)])
        }
        guard let download = waiting.first(where: { $0.id == id }) else { return nil }
        return PageScreen("item-" + id, depth: 1, title: "Waiting", caption: notice, back: true, content: .vstack(spacing: 10, children: [
            name(download.video.title), .text(download.choice.kind.title + " · " + download.choice.subtitle, style: .secondary),
            buttons(PageButton("remove", title: "Remove", role: .secondary)),
        ]))
    }

    private func trouble(_ problem: Problem, about: String, buttons all: [PageButton]) -> PageScreen {
        var lines: [String] = []
        var all = all
        if case .unreadable(let said) = problem {
            lines = said
            if case .success(let tools) = tools, tools.isOld() {
                all.append(PageButton("update", title: "Copy update command", role: .secondary))
            }
        }
        return PageScreen("trouble", depth: 2, title: problem.isStop ? "Stopped" : "Not saved", caption: notice, back: true, content: .vstack(spacing: 8, children: [
            .label(PageLabel(problem.title, symbol: problem.isStop ? "pause.circle" : "exclamationmark.triangle", tint: .yellow, tintsText: false)),
            name(about, style: .secondary), paragraph(problem.detail),
        ] + (lines.isEmpty ? [] : [.panel(paragraph(lines.joined(separator: "\n"), style: .caption))])
          + [.hstack(spacing: 8, children: [.spacer] + all.map { .control($0) } + [.spacer])]))
    }

    private var percent: String? { headway.fraction.map { "\(Int($0 * 100))%" } }

    /// "42% of 44 MB · 3.1 MB/s · 8 sec left".
    private func line(_ choice: Choice) -> String {
        if headway.isFinishing { return "Putting the file together" }
        let speed = headway.speed.flatMap { $0 > 0 && $0 < 1e12 ? size(Int64($0)) + "/s" : nil }
        let left = headway.left.flatMap { $0 > 0 && $0 < 360_000
            ? Duration.seconds($0.rounded(.up)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 1)) + " left" : nil }
        let words = [percent.map { $0 + (choice.size.map { " of " + size($0) } ?? "") }, speed, left].compactMap { $0 }
        return words.isEmpty ? "Starting…" : words.joined(separator: " · ")
    }

    /// Beside the notch while it downloads, and for a moment after the last one.
    public func activities() -> [LiveActivity] {
        if current != nil {
            return [LiveActivity("download", symbol: Self.symbol, text: percent ?? "", progress: headway.fraction.map { .fraction($0) } ?? .indeterminate,
                                 accessibilityValue: headway.isFinishing ? "Finishing the download" : "Downloading " + (percent ?? ""))]
        }
        return switch ending {
        case .saved: [LiveActivity("download", symbol: Self.symbol, text: "Saved", progress: .done, lasts: 5)]
        case .failed: [LiveActivity("download", symbol: "exclamationmark.triangle", text: "Not saved", lasts: 8)]
        case nil: []
        }
    }

    // MARK: Widget

    public func widget() -> Widget {
        let title: String, detail: String
        var button: WidgetNode?
        if let missing, current == nil {
            (title, detail) = ("Needs " + missing.names.joined(separator: " and "), "Open Haul's page to see how")
        } else if let current {
            (title, detail) = (current.video.title, line(current.choice) + (waiting.isEmpty ? "" : " · \(waiting.count) waiting"))
        } else if let last = saved.recent.first {
            (title, detail) = (last.title, "Saved")
            button = .button(id: "last", title: "Open", symbol: nil)
        } else {
            (title, detail) = ("No videos yet", "Copy a video's link, then press Paste")
        }
        let words: [WidgetNode] = [.text(title, style: .body), .text(detail, style: .secondary)]
        let bar: [WidgetNode] = current == nil ? [] : headway.fraction.map { [.progress($0, label: nil)] } ?? []
        let paste: [WidgetNode] = missing == nil ? [.button(id: "paste", title: "Paste", symbol: nil)] : []
        return Widget("haul", title: "Haul", symbol: Self.symbol,
                      content: .hstack(spacing: 8, children: [.vstack(spacing: 4, children: words + bar), .spacer] + (button.map { [$0] } ?? []) + paste),
                      compactContent: .vstack(spacing: 4, children: words + (bar.isEmpty ? paste : bar)))
    }

    // MARK: Settings

    public func settingsPage() -> SettingsPage {
        let found: [SettingsRow] = switch tools {
        case .success(let tools): [.value("ytdlp", "yt-dlp", tools.ytdlp), .value("ffmpeg", "ffmpeg", tools.ffmpeg)]
        case .failure(let missing): [.value("missing", missing.names.joined(separator: " and "), "Not installed"),
                                     .button("install", "Copy Command", detail: missing.command)]
        }
        return SettingsPage([
            SettingsSection("files", footer: "Videos already saved stay where they are.", rows: [
                .button("folder", "Choose…", detail: "Save to " + (folder.path as NSString).abbreviatingWithTildeInPath),
            ] + (saved.folder == nil ? [] : [.button("downloads", "Use Downloads", detail: "Go back to the Downloads folder")]) + [
                .toggle("shelf", "Put saved videos on the shelf", isOn: saved.usesShelf),
            ]),
            SettingsSection("tools", footer: "Haul runs the copies Homebrew installs, as you. Update them with Homebrew.", rows: found),
        ], keywords: ["video", "download", "save", "audio", "yt-dlp", "ffmpeg", "link"])
    }

    private func buttons(_ all: PageButton...) -> PageNode {
        .hstack(spacing: 8, children: [.spacer] + all.map { .control($0) } + [.spacer])
    }

    private func name(_ text: String, style: WidgetNode.TextStyle = .title) -> PageNode {
        let lines = wrapped(text, width: style == .title ? 34 : 46)   // Title letters are wider.
        return .vstack(spacing: 2, children: lines.prefix(2).enumerated().map { .text($1 + ($0 == 1 && lines.count > 2 ? "…" : ""), style: style) })
    }

    /// Text in as many lines as it needs, up to six: Ledge cuts each one short at the page's edge.
    private func paragraph(_ text: String, style: WidgetNode.TextStyle = .secondary) -> PageNode {
        .vstack(spacing: 2, children: wrapped(text).prefix(6).map { .text($0, style: style) })
    }
}

/// Breaks text at spaces into lines that fit the narrowest notch page, and a longer word, like an address, anywhere.
func wrapped(_ text: String, width: Int = 46) -> [String] {
    text.split(whereSeparator: \.isNewline).flatMap { line in
        var lines = [""]
        for var word in line.split(separator: " ") {
            if !lines[lines.count - 1].isEmpty, lines[lines.count - 1].count + 1 + word.count > width { lines.append("") }
            while word.count > width {
                lines[lines.count - 1] = String(word.prefix(width))
                word = word.dropFirst(width)
                lines.append("")
            }
            lines[lines.count - 1] += (lines[lines.count - 1].isEmpty ? "" : " ") + word
        }
        return lines
    }
}
