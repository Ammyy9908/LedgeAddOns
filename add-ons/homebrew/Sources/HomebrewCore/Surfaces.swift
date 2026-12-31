import Foundation
import LedgeKit

func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number) \(number == 1 ? one : many)" }

private func when(_ date: Date) -> String {
    Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
        : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
}

extension Package {
    /// Apps can ask for a password, and a pinned formula is held back on purpose.
    var isUpdatable: Bool { !isApp && !isPinned }

    var versions: String { isPinned ? "Pinned at \(installed) · \(current) is out" : "\(installed) → \(current)" }

    /// Its id is its command, which also tells apart an app and a formula of the same name.
    func row(isVulnerable: Bool = false) -> ListRow {
        ListRow(command, title: name, subtitle: (isVulnerable ? "Security · " : "") + versions,
                symbol: isVulnerable ? HomebrewModel.shield : isPinned ? "pin" : isApp ? "macwindow" : "terminal")
    }
}

extension Report {
    /// What the person chose and could update: pinned ones are held back on purpose.
    var updates: [Package] { (tools + apps).filter { !$0.isPinned } }
    var pinned: [Package] { (tools + apps).filter(\.isPinned) }
    /// What Update All would update.
    var updatable: [String] { (tools + libraries).filter(\.isUpdatable).map(\.name) }
    var isEmpty: Bool { tools.isEmpty && apps.isEmpty && libraries.isEmpty }

    var headline: String {
        updates.isEmpty ? "Your tools are up to date" : count(updates.count, "update", "updates")
    }
}

extension Failure {
    var text: String {
        switch self {
        case .busy: "Homebrew is busy"
        case .notRefreshed: "Couldn't refresh the list"
        case .unreadable: "Couldn't read Homebrew"
        }
    }

    var detail: String {
        switch self {
        case .busy: "Another brew command is running. Check again when it's done."
        case .notRefreshed: "Homebrew couldn't refresh its package list. Check your connection, or run brew update in a terminal to see why."
        case .unreadable: "Homebrew didn't answer as expected. Run brew outdated in a terminal to see why."
        }
    }
}

extension HomebrewModel {
    static let symbol = "shippingbox"
    static let shield = "exclamationmark.shield"

    private var checked: String { saved.checkedAt.map { "Checked " + when($0) } ?? "Not checked yet" }
    private var status: String { updating.map { "Updating \($0.label)…" } ?? (isChecking ? "Checking…" : failure?.text ?? checked) }

    /// What there is to say with nothing read yet.
    private var waiting: (title: String, detail: String, button: (id: String, title: String)?) {
        guard brew != nil else {
            return ("Homebrew isn't installed", "Install it from brew.sh and its updates show up here.", ("site", "Open brew.sh"))
        }
        if let failure, !isChecking { return (failure.text, failure.detail, ("check", "Check Again")) }
        return ("Asking Homebrew…", "Looking for updates to your tools.", nil)
    }

    private var report: Report? { brew == nil ? nil : saved.report }

    // MARK: Widget

    public func widget() -> Widget {
        let content: WidgetNode, compact: WidgetNode
        if let report {
            let urgent = vulnerable.map(\.name), names = urgent.isEmpty ? report.updates.map(\.name) : urgent
            let headline = urgent.isEmpty ? report.headline : count(urgent.count, "security update", "security updates")
            let more = names.count > 2 ? " and \(names.count - 2) more" : ""
            let line = names.isEmpty ? report.isEmpty ? "Nothing to update" : report.others : names.prefix(2).joined(separator: ", ") + more
            content = .vstack(spacing: 4, children: [
                .hstack(spacing: 6, children: [.text(headline, style: .title), .spacer, .text(status, style: .caption)]),
                .hstack(spacing: 6, children: [.text(line, style: .secondary), .spacer, .button(id: "open", title: "Open", symbol: nil)]),
            ])
            compact = .vstack(spacing: 4, children: [.text(names.isEmpty ? "Up to date" : headline, style: .title),
                                                     .text(line, style: .secondary), .text(status, style: .caption)])
        } else {
            let (title, detail, button) = waiting
            let words: [WidgetNode] = [.text(title, style: .body), .text(detail, style: .secondary)]
            content = .vstack(spacing: 4, children: words + (button.map { [.button(id: $0.id, title: $0.title, symbol: nil)] } ?? []))
            compact = .vstack(spacing: 4, children: words)
        }
        return Widget("updates", title: "Homebrew", symbol: Self.symbol, content: content, compactContent: compact)
    }

    // MARK: Notch page

    public func page() -> NotchPage {
        NotchPage(title: "Homebrew", symbol: Self.symbol, size: .large, screen: screen())
    }

    private func screen() -> PageScreen {
        guard let report else {
            let (title, detail, button) = waiting
            return PageScreen("waiting", content: .vstack(spacing: 8, children: [.empty(symbol: Self.symbol, title: title, detail: detail)]
                + (button.map { [.hstack(spacing: 0, children: [.spacer, .control(PageButton($0.id, title: $0.title, role: .accent)), .spacer])] } ?? [])))
        }
        switch places.last {
        case .trouble: if let trouble { return screen(trouble) }
        case .package: if let package = openPackage { return screen(package) }
        case .all: if !report.updatable.isEmpty { return confirmation(report) }
        case .libraries:
            if !report.libraries.isEmpty {
                return PageScreen("libraries", depth: 1, title: "Libraries", caption: status, back: true,
                                  content: list("libraries", report.libraries.map { $0.row() }, last: nil))
            }
        case nil: break
        }
        // One brew at a time: nothing to press while it works.
        let check = updating != nil ? [] : [PageAction("check", symbol: "arrow.clockwise", label: "Check for updates")]
        let all = updating != nil || report.updatable.isEmpty ? [] : [PageAction("all", symbol: "square.and.arrow.down.on.square", label: "Update all")]
        guard !report.isEmpty else {
            return PageScreen("updates", title: "Homebrew", caption: notice ?? status, actions: check,
                              content: .empty(symbol: "checkmark.circle", title: "Everything is up to date", detail: failure?.detail))
        }
        let libraries = report.libraries.isEmpty ? nil
            : ListRow("libraries", title: count(report.libraries.count, "library", "libraries"),
                      subtitle: "Installed because your tools need them", symbol: "books.vertical")
        // Security first, and otherwise as Homebrew lists them.
        let rows = vulnerable.map { $0.row(isVulnerable: true) } + (report.updates + report.pinned).filter { !isVulnerable($0) }.map { $0.row() }
        return PageScreen("updates", title: report.headline, caption: notice ?? status, actions: all + check,
                          content: list("updates", rows, last: libraries))
    }

    /// Which tools the security check couldn't answer for, so silence about them isn't taken for safe.
    private var uncheckedLine: String {
        let names = unchecked.map(\.name)
        guard !names.isEmpty, !isChecking else { return "" }
        return " Not checked for security: " + names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " and \(names.count - 3) more." : ".")
    }

    private func screen(_ package: Package) -> PageScreen {
        let why = package.isApp ? "Apps can ask for your password, so they're updated in a terminal."
            : package.isPinned ? "It's pinned in Homebrew. Run brew unpin \(package.name) to let it update."
            : "Updates what it needs too."
        let update: [PageNode] = package.isUpdatable && updating == nil ? [.control(PageButton("update", title: "Update", role: .accent))] : []
        return PageScreen("package", depth: places.count, title: String(package.name.prefix(60)), caption: notice ?? status, back: true,
                          content: .vstack(spacing: 10, children: [.text(package.versions, style: .title)] + (isVulnerable(package) ? [
                              .label(PageLabel("This version has known security problems", symbol: Self.shield, tint: .yellow, tintsText: false)),
                              .text("The update may not fix them all.", style: .secondary),
                          ] : []) + [
                              paragraph(why),
                              .hstack(spacing: 8, children: update + [.control(PageButton("copy", title: "Copy command", role: .secondary)), .spacer]),
                          ]))
    }

    private func confirmation(_ report: Report) -> PageScreen {
        let tools = (vulnerable + report.tools.filter { !isVulnerable($0) }).filter(\.isUpdatable).map(\.name), libraries = report.libraries.filter(\.isUpdatable).count
        let named = tools.prefix(6).joined(separator: ", ") + (tools.count > 6 ? " and \(tools.count - 6) more" : "")
        let what = [tools.isEmpty ? nil : named, libraries == 0 ? nil : count(libraries, "library", "libraries")].compactMap { $0 }
        return PageScreen("all", depth: 1, title: "Update all", caption: status, back: true, content: .vstack(spacing: 10, children: [
            paragraph(what.joined(separator: ", and "), style: .body),
            paragraph("A project that relies on an older version may need changes afterwards." + (report.apps.isEmpty ? "" : " Apps aren't included.")),
        ] + (updating != nil ? [] : [
            .hstack(spacing: 8, children: [.control(PageButton("update-all", title: "Update " + count(report.updatable.count, "package", "packages"), role: .accent)), .spacer]),
        ])))
    }

    private func screen(_ trouble: Trouble) -> PageScreen {
        PageScreen("trouble", depth: 1, title: "Update", back: true, content: .vstack(spacing: 8, children: [
            .label(PageLabel(String(trouble.title.prefix(200)), symbol: "exclamationmark.triangle", tint: .yellow, tintsText: false)),
            paragraph(trouble.detail),
        ] + (trouble.lines.isEmpty ? [] : [.panel(paragraph(trouble.lines.joined(separator: "\n"), style: .caption))])
          + (trouble.target == nil ? [] : [.hstack(spacing: 8, children: [.control(PageButton("again", title: "Try Again", role: .accent)), .spacer])])))
    }

    /// Text in as many lines as it needs, up to eight: Ledge cuts each one short at the page's edge.
    private func paragraph(_ text: String, style: WidgetNode.TextStyle = .secondary) -> PageNode {
        .vstack(spacing: 2, children: wrapped(text).prefix(8).map { .text($0, style: style) })
    }

    /// The rows, kept to what Ledge takes, over a line saying what a click does.
    private func list(_ id: String, _ rows: [ListRow], last: ListRow?) -> PageNode {
        let room = Surface.maximumListRows - (last == nil ? 0 : 1)
        let hidden = rows.count - room
        let hint = hidden > 0 ? "\(hidden) more aren't shown. Run brew outdated to see them all." : (updating != nil || saved.report?.updatable.isEmpty != false ? "Click one for its command." : "Click one to update it.") + (id == "updates" ? uncheckedLine : "")
        return .vstack(spacing: 6, children: [.list(id: id, rows: rows.prefix(room) + (last.map { [$0] } ?? []))]
            + (rows.isEmpty ? [] : [.text(hint, style: .caption)]))
    }

    // MARK: Settings

    private var found: String {
        guard let report = saved.report else { return "Not checked yet" }
        if report.tools.isEmpty { return "Nothing outdated to check" }
        if unchecked.count == report.tools.count { return isChecking ? "Checking…" : "Couldn't be checked" }
        return (vulnerable.isEmpty ? "None known" : count(vulnerable.count, "tool", "tools"))
            + (unchecked.isEmpty ? "" : " · \(unchecked.count) not checked")
    }

    public func settingsPage() -> SettingsPage {
        var rows: [SettingsRow] = [.value("brew", "Homebrew", brew.map { ($0 as NSString).deletingLastPathComponent } ?? "Not installed")]
        if brew == nil {
            rows.append(.link("site", "Get Homebrew", url: Self.site.absoluteString))
        } else {
            rows += [
                .value("checked", "Last check", isChecking ? "Checking…" : saved.checkedAt.map(when) ?? "Not yet"),
                .button("check", "Check Now"),
            ]
            if let failure, !isChecking { rows.append(.note("problem", failure.detail)) }
        }
        return SettingsPage([
            SettingsSection("check", footer: "A check runs brew update, which also updates Homebrew itself, as it does in a terminal. Your packages stay as they are.", rows: [
                .picker("every", "Check for updates", options: Every.allCases.map { .init($0.rawValue, $0.title) }, selected: saved.every.rawValue),
            ]),
            SettingsSection("security", footer: "Homebrew sends the names and versions of your outdated tools to OSV.dev, a public list of security problems, at each check. Libraries and apps aren't checked, and none known doesn't mean a tool is safe.",
                            rows: [.toggle("security", "Look for security updates", isOn: saved.security != nil)]
                                + (saved.security == nil || brew == nil ? [] : [.value("found", "Known problems", found)])),
            SettingsSection("homebrew", rows: rows),
        ], keywords: ["homebrew", "brew", "updates", "packages", "outdated", "casks", "formulae", "security", "vulnerabilities"])
    }
}

extension Report {
    /// The line under "Your tools are up to date" when something else is outdated.
    var others: String {
        [pinned.isEmpty ? nil : "\(pinned.count) pinned", libraries.isEmpty ? nil : count(libraries.count, "library", "libraries") + " outdated"]
            .compactMap { $0 }.joined(separator: " · ")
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
