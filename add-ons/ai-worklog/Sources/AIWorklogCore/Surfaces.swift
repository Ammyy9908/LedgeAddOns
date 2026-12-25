import Foundation
import LedgeKit

let american = Locale(identifier: "en_US")

/// "$87.62". A cost too small to show says so rather than reading as nothing.
func money(_ dollars: Double) -> String {
    if dollars > 0, dollars < 0.01 { return "<$0.01" }
    return dollars.formatted(.currency(code: "USD").locale(american))
}

/// "42 min", "6.8 h", "318 h".
func hours(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    let hours = Double(minutes) / 60
    return hours.formatted(.number.precision(.fractionLength(hours < 100 ? 1 : 0)).locale(american)) + " h"
}

/// "354M", "7.5K".
private func short(_ number: Int) -> String {
    number.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(american))
}

func counted(_ number: Int, _ thing: String) -> String { "\(number.formatted(.number.locale(american))) \(thing)\(number == 1 ? "" : "s")" }

/// "Mon, Dec 21".
func dayLabel(_ key: String) -> String {
    Ledger.date(key)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? key
}

extension WorklogModel {
    static let symbol = "list.bullet.clipboard"

    private var status: String {
        if isReading { return "Adding up…" }
        return readAt.map { "Updated " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
    }

    /// What there is to say before there's anything counted.
    private var waiting: (title: String, detail: String)? {
        guard ledger.days.isEmpty else { return nil }
        return isReading || readAt == nil ? ("Adding it up…", "The first time can take a minute.")
            : ("Nothing to add up yet", "Use Claude Code or Codex on this Mac and it's counted here.")
    }

    // MARK: Widget (also the iPhone tile)

    public func widget(now: Date = Date()) -> Widget {
        if let waiting {
            let node = WidgetNode.vstack(spacing: 6, children: [.text(waiting.title, style: .body), .text(waiting.detail, style: .secondary)])
            return Widget("worklog", title: "AI Worklog", symbol: Self.symbol, size: .medium, content: node, compactContent: node)
        }
        let today = sum(.today, now: now), week = sum(.week, now: now)
        func column(_ title: String, _ value: String) -> WidgetNode {
            .vstack(spacing: 1, children: [.text(title, style: .caption), .text(value, style: .monospaced)])
        }
        func row(_ title: String, _ value: String) -> WidgetNode {
            .hstack(spacing: 6, children: [.text(title, style: .secondary), .spacer, .text(value, style: .body)])
        }
        let full: WidgetNode = .vstack(spacing: 10, children: [
            .hstack(spacing: 6, children: [.text(hours(today.minutes), style: .title), .text("with AI today", style: .secondary), .spacer,
                                           .text(status, style: .caption)]),
            .hstack(spacing: 20, children: [column("At API prices", money(today.cost)), column("Prompts", today.prompts.formatted()),
                                            column("This week", money(week.cost)), .spacer]),
        ])
        let compact: WidgetNode = .vstack(spacing: 4, children: [
            .text(hours(today.minutes), style: .title),
            .text("with AI today", style: .caption),
            row("At API prices", money(today.cost)),
            row("Prompts", today.prompts.formatted()),
            row("This week", money(week.cost)),
        ])
        return Widget("worklog", title: "AI Worklog", symbol: Self.symbol, size: .medium, content: full, compactContent: compact)
    }

    // MARK: Notch page

    public func page(now: Date = Date()) -> NotchPage {
        NotchPage(title: "AI Worklog", symbol: Self.symbol, size: .large, preferredWidth: 600, screen: screen(now: now))
    }

    private func screen(now: Date) -> PageScreen {
        if let waiting {
            return PageScreen("waiting", content: .empty(symbol: Self.symbol, title: waiting.title, detail: waiting.detail))
        }
        if let openDay, ledger.days[openDay] != nil {
            return PageScreen("day-" + openDay, depth: 2, title: "Day", caption: dayLabel(openDay), back: true,
                              content: .vstack(spacing: 12, children: bill([openDay], days: 1)))
        }
        if let openBadge, let badge = badges(now: now).first(where: { $0.id == openBadge }) { return badgeScreen(badge) }
        if showsBadges { return badgesScreen(now: now) }
        if showsDays {
            let rows = ledger.days.sorted { $0.key > $1.key }.prefix(Surface.maximumListRows).map { key, day in
                let sum = Sum([day])
                return ListRow(key, title: dayLabel(key), subtitle: "\(hours(sum.minutes)) · \(money(sum.cost)) · \(counted(sum.prompts, "prompt"))")
            }
            return PageScreen("days", depth: 1, title: "Days", back: true, content: .list(id: "days", rows: Array(rows)))
        }
        let titles: [Period: String] = [.today: "Today", .week: "This week", .all: "All"]
        let tabs = Period.allCases.map { tab in
            PageNode.control(PageButton(tab.rawValue, title: centred(titles[tab] ?? ""), role: tab == period ? .selected : .secondary,
                                        accessibilityLabel: titles[tab]))
        }
        let (keys, count) = days(in: period, now: now)
        return PageScreen("worklog-" + period.rawValue, title: "AI Worklog", caption: status, actions: [
            // Two at most: a third is cut off beside the camera.
            PageAction("days", symbol: "calendar", label: "Days"),
            PageAction("refresh", symbol: "arrow.clockwise", label: "Add up again"),
        ], content: .vstack(spacing: 12, children: [.hstack(spacing: 6, children: tabs + [.spacer])]
            + bill(keys, days: count, lastWeek: period == .week ? lastWeek(now: now) : nil, strip: strip(now: now))
            + records(now: now) + bestBadges(now: now)))
    }

    /// shortcut: Ledge pads a label with spaces and macOS drops the ones at its end, so the label sits right of centre.
    /// Spaces that end in a zero-width character are kept; use the bare title once Ledge pads evenly.
    private func centred(_ title: String) -> String { title + "\u{A0}\u{A0}\u{200C}" }

    /// The last seven days, each opening its own page.
    private func strip(now: Date) -> PageNode {
        .buttonGrid(columns: 7, rowHeight: 30, buttons: (0..<7).reversed().compactMap { back in
            guard let date = Ledger.calendar.date(byAdding: .day, value: -back, to: now) else { return nil }
            let key = Ledger.key(date), used = ledger.days[key] != nil
            return PageButton("open-" + key, title: centred(date.formatted(.dateTime.weekday(.abbreviated)) + " " + date.formatted(.dateTime.day())),
                              role: used ? .secondary : .normal, accessibilityLabel: dayLabel(key) + (used ? "" : ", nothing counted"))
        })
    }

    private func records(now: Date) -> [PageNode] {
        let rows = Record.all(ledger.days, now: now).map { record in
            PageNode.hstack(spacing: 8, children: [.text(record.title, style: .secondary), .spacer, .text(record.value, style: .body)])
        }
        return rows.isEmpty ? [] : [.text("Records", style: .title), .panel(.vstack(spacing: 6, children: rows))]
    }

    /// The highest tiers first, and among equals the nearest to its next.
    private func bestFirst(now: Date) -> [Badge] {
        badges(now: now).sorted { ($0.tier?.rawValue ?? 0, $0.next?.share ?? 1) > ($1.tier?.rawValue ?? 0, $1.next?.share ?? 1) }
    }

    private func bestBadges(now: Date) -> [PageNode] {
        let badges = bestFirst(now: now)
        return [.hstack(spacing: 8, children: [.text("Badges", style: .title), .text(earned(badges), style: .secondary), .spacer,
                                               .control(PageButton("badges", title: centred("See all"), role: .secondary, accessibilityLabel: "See all badges"))]),
                row(Array(badges.prefix(5)))]
    }

    private func earned(_ badges: [Badge]) -> String {
        let steps = badges.flatMap(\.steps)
        return "\(steps.count { $0.earned != nil }) of \(steps.count) tiers"
    }

    /// Five medals, each over its name, which opens it: a page's pictures can't be pressed.
    private func row(_ badges: [Badge]) -> PageNode {
        let medals = badges.map { PageNode.image(Medal.image($0), size: Medal.size, motion: nil) }
        return .vstack(spacing: 4, children: [
            .hstack(spacing: 0, children: Array(medals.flatMap { [$0, .spacer] }.dropLast())),
            .buttonGrid(columns: 5, rowHeight: 24, buttons: badges.map {
                PageButton("badge-" + $0.id, title: centred($0.title), role: .normal, accessibilityLabel: "\($0.title), \($0.tier?.name ?? "not earned yet"). \($0.progress)")
            }),
        ])
    }

    private func badgesScreen(now: Date) -> PageScreen {
        let badges = bestFirst(now: now), reached = badges.flatMap(\.steps).filter { $0.earned != nil }
        let tiers: [PageNode] = Tier.allCases.flatMap { tier -> [PageNode] in
            [.image(Medal.image("star.fill", tier: tier, size: 22), size: 22, motion: nil), .text(tier.name, style: .secondary),
             .text("\(reached.count { $0.tier == tier })", style: .monospaced), .spacer]
        }
        return PageScreen("badges", depth: 1, title: "Badges", caption: earned(badges), back: true, content: .vstack(spacing: 14, children: [
            .panel(.hstack(spacing: 6, children: Array(tiers.dropLast()))), row(Array(badges.prefix(5))), row(Array(badges.dropFirst(5))),
        ]))
    }

    /// One badge, large, and its four tiers.
    private func badgeScreen(_ badge: Badge) -> PageScreen {
        let rows = badge.steps.map { step in
            PageNode.hstack(spacing: 8, children: [
                .image(Medal.image(badge.symbol, tier: step.earned == nil ? nil : step.tier, size: 26), size: 26, motion: nil),
                .text(step.tier.name, style: .body), .text(step.goal, style: .secondary), .spacer,
                .text(step.earned.map(dayLabel) ?? "\(Int(step.share * 100))%", style: step.earned == nil ? .secondary : .body),
                .progress(step.earned == nil ? step.share : 1, label: nil),
            ])
        }
        return PageScreen("badge-" + badge.id, depth: 2, title: badge.title, back: true, content: .vstack(spacing: 12, children: [
            .hstack(spacing: 14, children: [.image(Medal.image(badge.symbol, tier: badge.tier, size: 84), size: 84, motion: nil), .vstack(spacing: 4, children: [
                .text(badge.tier?.name ?? "Not earned yet", style: .title), .text(badge.detail, style: .body),
                // Not secondary: Ledge cuts that first, to the width of the line above.
                .text(badge.hint.map { $0 + " in Settings." } ?? badge.next.map { "\(badge.have) so far, \($0.goal) for \($0.tier.name)." } ?? "All four tiers.", style: .caption),
            ]), .spacer]),
            .panel(.vstack(spacing: 8, children: rows)),
        ]))
    }

    /// The cost and the plan's side of it, then what it was for, each with what it comes to.
    private func bill(_ keys: [String], days: Int, lastWeek: Sum? = nil, strip: PageNode? = nil) -> [PageNode] {
        let sum = Sum(keys.compactMap { ledger.days[$0] })
        func percent(_ part: Int, of whole: Int) -> String { whole > 0 ? "\(Int((Double(part) / Double(whole) * 100).rounded()))%" : "0%" }
        func row(_ title: String, _ value: String, _ note: String?) -> PageNode {
            let line = PageNode.hstack(spacing: 8, children: [.text(title, style: .body), .spacer, .text(value, style: .monospaced)])
            return note.map { .vstack(spacing: 1, children: [line, .text($0, style: .secondary)]) } ?? line
        }

        var cost: [PageNode] = [.display(money(sum.cost), tint: nil), .text("at API prices", style: .secondary), .spacer]
        var under: [PageNode] = []
        if let price = saved.planPrice {
            let paid = price * 12 / 365 * Double(days), left = sum.cost - paid
            cost.append(.label(PageLabel(left >= 0 ? "Saved \(money(left))" : "\(money(-left)) unused", tint: left >= 0 ? .green : .orange)))
            under.append(.text("Your plan came to \(money(paid)) for \(counted(days, "day")).", style: .secondary))
        }
        if !sum.unpriced.isEmpty { under.append(.text("Not priced: " + sum.unpriced.prefix(3).joined(separator: ", "), style: .caption)) }

        let day = Double(sum.minutes) / 480
        var rows = [row("Hours with AI", hours(sum.minutes), day >= 1 ? "\(day.formatted(.number.precision(.fractionLength(1)).locale(american))) working days of 8 hours"
            : "\(percent(sum.minutes, of: 480)) of a working day")]
        if let lastWeek, !lastWeek.isEmpty { rows.append(row("Same days last week", hours(lastWeek.minutes), "\(money(lastWeek.cost)) at API prices")) }
        if let longest = longestStretch(keys) { rows.append(row("Longest stretch", hours(sum.longest), longest)) }
        rows.append(row("Prompts", sum.prompts.formatted(), sum.prompts > 0 ? "One every \(hours(max(1, sum.minutes / sum.prompts)))" : nil))
        rows.append(row("Tokens", short(sum.tokens), sum.tokens > 0 ? "\(percent(sum.cached, of: sum.tokens)) reread from the cache, the cheap part" : nil))
        let more = sum.added - sum.removed
        rows.append(row("Lines changed", "+\(sum.added.formatted()) −\(sum.removed.formatted())",
                        sum.added + sum.removed == 0 ? nil : more == 0 ? "As many as before" : "\(abs(more).formatted()) \(more > 0 ? "more" : "fewer") than before"))
        if saved.countsCommits {
            rows.append(row("Commits with AI", "\(sum.commitsWithAI.formatted()) of \(sum.commits.formatted())",
                            sum.commits > 0 ? "\(percent(sum.commitsWithAI, of: sum.commits)) of your commits" : nil))
        }
        if let model = sum.topModel { rows.append(row("Wrote the most", model, "\(percent(sum.topWritten, of: sum.written)) of what was written")) }

        return [.vstack(spacing: 2, children: [.hstack(spacing: 8, children: cost)] + under)] + [strip].compactMap { $0 } + [.panel(.vstack(spacing: 9, children: rows))]
    }

    /// When the longest stretch was: "Wed, Dec 23, 3:53 PM to 8:29 PM".
    private func longestStretch(_ keys: [String]) -> String? {
        let all = keys.sorted().flatMap { key in (ledger.days[key]?.minutes.stretches ?? []).map { (key: key, minutes: $0) } }
        guard let first = all.first, let start = Ledger.date(all.reduce(first) { $1.minutes.count > $0.minutes.count ? $1 : $0 }.key) else { return nil }
        let minutes = all.reduce(first) { $1.minutes.count > $0.minutes.count ? $1 : $0 }.minutes
        func time(_ minute: Int) -> String {
            (Ledger.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start) ?? start).formatted(date: .omitted, time: .shortened)
        }
        return "\(dayLabel(Ledger.key(start))), \(time(minutes.lowerBound)) to \(time(minutes.upperBound))"
    }

    // MARK: Settings

    public func settingsPage() -> SettingsPage {
        var plan: [SettingsRow] = [
            .textField("plan", "Your AI plans, a month", text: saved.planPrice.map { $0.formatted(.number.grouping(.never).locale(american)) } ?? "", placeholder: "200"),
        ]
        if let problem { plan.append(.note("problem", problem)) }
        return SettingsPage([
            SettingsSection("plan", footer: "What you pay for Claude and ChatGPT together, in US dollars. AI Worklog sets it against the same work at API prices. Leave it empty to hide that.",
                            rows: plan),
            SettingsSection("commits", footer: "Reads the git history of folders you've used AI in, and needs Xcode or its Command Line Tools. macOS may ask to let Ledge into those folders.", rows: [
                .toggle("commits", "Count commits", isOn: saved.countsCommits),
            ]),
            SettingsSection("tell", footer: "The day's hours, cost and prompts, once, in the notch.", rows: [
                .picker("tell", "Daily summary", options: [.init("off", "Off")] + Self.tellChoices.map { .init(String($0), "\($0 - 12) PM") },
                        selected: saved.tellAt.map(String.init) ?? "off"),
            ]),
            SettingsSection("counted", footer: "AI Worklog opens your sessions to count them and keeps the counts, never the words. Nothing leaves this Mac.", rows: [
                .value("since", "Counted since", ledger.days.keys.min().map(dayLabel) ?? "Nothing yet"),
            ]),
        ], keywords: ["claude", "claude code", "codex", "cost", "spend", "tokens", "hours", "stats", "usage", "commits"])
    }
}
