import Foundation
import LedgeKit

/// "$87.62". A spend too small to show says so rather than reading as nothing.
func money(_ dollars: Double) -> String {
    if dollars > 0, dollars < 0.01 { return "<$0.01" }
    // Adding 0 turns -0 into 0.
    return ((dollars * 100).rounded() / 100 + 0).formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
}

private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

extension Failure {
    var title: String {
        switch self {
        case .badKey: "OpenRouter refused the key"
        case .notAllowed: "This key can't read usage"
        case .offline: "Can't reach OpenRouter"
        case .limited: "OpenRouter asked to wait"
        case .unavailable: "OpenRouter isn't answering"
        case .unreadable: "OpenRouter's answer didn't make sense"
        case .keychain: "Can't read the key"
        }
    }

    var detail: String {
        switch self {
        case .badKey: "It may be deleted or expired. Add another in settings."
        case .notAllowed: "Add a key with read access in settings."
        case .offline: "Check your connection, then refresh."
        case .limited(let until): "Too many requests. Ready again at \(clock(until))."
        case .unavailable: "Try again in a few minutes."
        case .unreadable: "This add-on may need an update."
        case .keychain: "Allow it in the Keychain, or add the key again."
        }
    }

    /// Whether settings is where it's fixed.
    var isAboutKey: Bool { [.badKey, .notAllowed, .keychain].contains(self) }
}

/// The large number and what it means.
struct Headline: Equatable {
    var amount: String
    var meaning: String
    /// How much of the credits or limit is used, 0 to 1, and in words; nil when there's no total to measure against.
    var used: Double?
    var usedText: String?

    /// The account's credits when the key may read them, else the key's own limit, else what it spent.
    init(_ account: Account) {
        let total: Double, spent: Double
        if let credits = account.credits {
            amount = money(credits.left)
            meaning = "left of \(money(credits.bought))"
            (total, spent) = (credits.bought, credits.used)
        } else if let limit = account.key.limit, let left = account.key.limitRemaining {
            amount = money(left)
            meaning = "left of its \(money(limit)) limit"
            (total, spent) = (limit, limit - left)
        } else {
            amount = money(account.spend.total)
            meaning = account.keys == nil ? "spent by this key" : "spent by all keys"
            return
        }
        guard total > 0 else { return }
        used = min(max(spent / total, 0), 1)
        usedText = "\(money(spent)) of \(money(total)) used"
    }
}

extension APIKey {
    /// ", resets monthly", or nothing for a limit that never does.
    var resets: String { limitReset.map { ", resets " + $0 } ?? "" }

    var limitLine: String {
        guard let limit, let limitRemaining else { return "No spending limit" }
        return "\(money(limitRemaining)) left of its \(money(limit)) limit" + resets
    }
}

extension UsageModel {
    static let symbol = "creditcard"

    /// The key the widget shows, or all of them.
    private var shown: APIKey? { key(saved.shownKey) }

    private func scope(_ account: Account) -> String { shown?.title ?? (account.keys == nil ? "This key" : "All keys") }

    /// "Updated 2:30 PM", or why the numbers are older than they should be.
    private func status(_ account: Account) -> String {
        if isReading { return "Refreshing…" }
        return (failure.map { $0.title + " · " } ?? "Updated ") + clock(account.readAt)
    }

    // MARK: Widget (also the iPhone tile)

    public func widget() -> Widget {
        guard let account else {
            let (title, detail, button) = waiting
            let node = WidgetNode.vstack(spacing: 6, children: [.text(title, style: .body), .text(detail, style: .secondary)]
                + (button.map { [.button(id: $0.id, title: $0.title, symbol: nil)] } ?? []))
            return Widget("usage", title: "OpenRouter", symbol: Self.symbol, size: .medium, content: node, compactContent: node)
        }
        let head = Headline(account), spend = shown?.spend ?? account.spend
        func column(_ title: String, _ amount: Double) -> WidgetNode {
            .vstack(spacing: 1, children: [.text(title, style: .caption), .text(money(amount), style: .monospaced)])
        }
        // Three rows are all a medium widget has room for, so a failure takes the bar's place.
        let middle: [WidgetNode] = failure != nil ? [.text(status(account), style: .caption)] : head.used.map { [.progress($0, label: nil)] } ?? []
        let full: WidgetNode = .vstack(spacing: 6, children: [
            .hstack(spacing: 6, children: [.text(head.amount, style: .title), .text(head.meaning, style: .secondary), .spacer,
                                           .text(scope(account) + " · " + (isReading ? "Refreshing…" : clock(account.readAt)), style: .caption)]),
        ] + middle + [
            .hstack(spacing: 20, children: [column("Today", spend.today), column("This week", spend.week), column("This month", spend.month),
                                            .spacer, .button(id: "refresh", title: "Refresh", symbol: nil)]),
        ])
        let compact: WidgetNode = .vstack(spacing: 4, children: [
            .text(head.amount, style: .title),
            .text(head.meaning, style: .caption),
        ] + (shown.map { [.text($0.title, style: .body)] } ?? []) + [
            .hstack(spacing: 6, children: [.text("Today", style: .secondary), .spacer, .text(money(spend.today), style: .body)]),
            .hstack(spacing: 6, children: [.text("This month", style: .secondary), .spacer, .text(money(spend.month), style: .body)]),
            .text(status(account), style: .caption),
        ])
        return Widget("usage", title: "OpenRouter", symbol: Self.symbol, size: .medium, content: full, compactContent: compact)
    }

    /// What there is to say with no numbers yet: no key, the first read, or a failure.
    private var waiting: (title: String, detail: String, button: (id: String, title: String)?) {
        let setUp = (id: "set-up", title: "Open Settings")
        guard hasKey else { return ("Add your OpenRouter key", "Your credits and spend show up here.", setUp) }
        guard let failure, !isReading else { return ("Asking OpenRouter…", "Reading your credits and spend.", nil) }
        return (failure.title, failure.detail, failure.isAboutKey ? setUp : (id: "refresh", title: "Refresh"))
    }

    // MARK: Notch page

    public func page() -> NotchPage {
        NotchPage(title: "OpenRouter", symbol: Self.symbol, size: .large, screen: screen())
    }

    private func screen() -> PageScreen {
        guard let account else {
            let (title, detail, button) = waiting
            return PageScreen("waiting", content: .vstack(spacing: 8, children: [
                .empty(symbol: failure == nil ? Self.symbol : "exclamationmark.triangle", title: title, detail: detail),
            ] + (button.map { [.hstack(spacing: 0, children: [
                .spacer, .control(PageButton($0.id, title: $0.title, role: .accent)), .spacer,
            ])] } ?? [])))
        }
        if let key = key(openKey) { return keyScreen(key) }

        let head = Headline(account)
        var rows: [PageNode] = [
            .hstack(spacing: 8, children: [.display(head.amount, tint: nil), .text(head.used == nil ? head.meaning : "left", style: .secondary), .spacer]
                + (head.used.map { [.progress($0, label: head.usedText)] } ?? [])),
            spendPanel(account.spend),
        ]
        if let keys = account.keys, !keys.isEmpty {
            rows.append(.list(id: "keys", rows: keys.filter { $0.hash != nil }.prefix(Surface.maximumListRows).map { key in
                ListRow(key.hash ?? "", title: key.title,
                        subtitle: "\(money(key.spend.month)) this month · \(money(key.spend.today)) today",
                        symbol: key.disabled == true ? "key.slash" : key.hash == saved.shownKey ? "key.fill" : "key")
            }))
        } else {
            let lines = account.keys != nil ? ["No API keys yet."] : account.key.isManagement == true ? ["This key can't list your API keys."]
                : [account.key.limitLine + ".", "A management key also shows each API key."]
            rows += lines.map { .text($0, style: .secondary) }
        }
        return PageScreen("account", title: "Usage", caption: status(account), actions: [
            PageAction("credits", symbol: "plus", label: "Add credits on OpenRouter"),
            PageAction("refresh", symbol: "arrow.clockwise", label: "Refresh"),
        ], content: .vstack(spacing: 8, children: rows))
    }

    private func keyScreen(_ key: APIKey) -> PageScreen {
        let pinned = saved.shownKey == openKey
        return PageScreen("key-" + String((key.hash ?? "").prefix(100)), depth: 1, title: "Key", back: true, content: .vstack(spacing: 10, children: [
            .text(key.title, style: .title),
            spendPanel(key.spend),
            .hstack(spacing: 8, children: [.text("\(money(key.spend.total)) in all · " + key.limitLine, style: .secondary), .spacer]),
        ] + (key.disabled == true ? [.label(PageLabel("Disabled", symbol: "key.slash", tint: .yellow))] : []) + [
            .control(PageButton("show", title: pinned ? "On the widget" : "Show on the widget", role: pinned ? .selected : .secondary)),
        ]))
    }

    private func spendPanel(_ spend: Spend) -> PageNode {
        func column(_ title: String, _ amount: Double) -> PageNode {
            .vstack(spacing: 1, children: [.text(title, style: .caption), .text(money(amount), style: .monospaced)])
        }
        return .panel(.hstack(spacing: 12, children: [column("Today", spend.today), .spacer, column("This week", spend.week), .spacer,
                                                      column("This month", spend.month)]))
    }

    // MARK: Settings

    private var keyStatus: String {
        guard hasKey else { return "None yet" }
        if isReading { return "Checking…" }
        if let failure { return failure.title }
        guard let account else { return "Saved" }
        return account.key.isManagement == true ? "Management key" : "Regular key"
    }

    public func settingsPage() -> SettingsPage {
        var key: [SettingsRow] = [
            .value("status", "Key", keyStatus),
            .textField("key", "API key", text: "", placeholder: hasKey ? "Paste to replace" : "Paste your key"),
        ]
        if let line = problem ?? failure?.detail { key.append(.note("problem", line)) }
        key += [
            .link("management", "Create a management key: credits and every API key", url: "https://openrouter.ai/settings/management-keys"),
            .link("regular", "Create a regular key: that key's own spend and limit", url: "https://openrouter.ai/settings/keys"),
        ]
        if hasKey {
            key.append(.button("remove", "Remove Key", destructive: true,
                               confirm: .init("Remove the OpenRouter key?", message: "It's deleted from this Mac's Keychain. The key itself stays on OpenRouter.",
                                              confirmTitle: "Remove")))
        }
        return SettingsPage([
            SettingsSection("key", footer: "Kept in this Mac's Keychain, sent only to openrouter.ai. Management keys can change your account: pick Read only if offered, and an expiry.",
                            rows: key),
            SettingsSection("refresh", footer: "OpenRouter's day, week and month start at midnight UTC, and weeks on Monday.", rows: [
                .picker("every", "Refresh every", detail: "Only while the widget or page is open.",
                        options: Self.refreshChoices.map { .init(String($0), $0 == 1 ? "Minute" : $0 == 60 ? "Hour" : "\($0) minutes") },
                        selected: String(Self.refreshChoices.contains(saved.refreshMinutes) ? saved.refreshMinutes : 5)),
            ]),
        ], keywords: ["openrouter", "credits", "balance", "usage", "spend", "api key", "ai", "llm", "tokens"])
    }
}
