import Foundation
import LedgeKit

/// How often Homebrew refreshes its package list.
public enum Every: String, Codable, Sendable, CaseIterable {
    case day, week, never

    var title: String {
        switch self {
        case .day: "Every day"
        case .week: "Every week"
        case .never: "Only when I ask"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .day: 86_400
        case .week: 604_800
        case .never: nil
        }
    }
}

/// What the security check found, while it's on.
public struct Security: Codable, Sendable, Equatable {
    /// By `Package.build`. One that isn't here hasn't been checked yet.
    public var verdicts: [String: Verdict] = [:]
    /// The builds the person has been told about beside the notch.
    public var told: [String] = []
    public init() {}
}

/// What's saved in Ledge's settings, so the widget has something to show as soon as Ledge starts.
public struct Saved: Codable, Sendable, Equatable {
    public var every = Every.day
    /// When Homebrew last refreshed its package list for this add-on.
    public var checkedAt: Date?
    public var report: Report?
    /// The formulae that were linked before an update, kept until every one is known to be linked after it.
    public var linked: [String]?
    /// Nil while the security check is off, as it is until the person turns it on.
    public var security: Security?
    public init() {}
}

/// Everything the surfaces show, built from brew's last answers and what the person did.
public struct HomebrewModel: Sendable {
    public static let site = URL(string: "https://brew.sh")!
    static let retry: TimeInterval = 3_600

    public var saved: Saved
    /// Where `brew` is; nil when Homebrew isn't installed.
    public var brew: String?
    public private(set) var isChecking = false
    public var failure: Failure?
    /// The answer to the last click, like "Copied brew upgrade gh", until the next one.
    public var notice: String?
    /// What's updating now.
    public private(set) var updating: Target?
    /// The last update, once it's over, and what went wrong with it.
    private var updated: Target?
    public private(set) var trouble: Trouble?
    /// The builds the row beside the notch is about, until Ledge has shown it.
    private var alerted: [String] = []
    /// The screens open over the list.
    var places: [Place] = []
    private var failedAt: Date?

    public init(saved: Saved = Saved(), brew: String? = nil) {
        self.saved = saved
        self.brew = brew
    }

    enum Place: Equatable, Sendable {
        case libraries, all, trouble
        /// A package's page, by its command.
        case package(String)
    }

    /// The package whose page is open, if Homebrew still lists it.
    var openPackage: Package? {
        guard case .package(let command) = places.last else { return nil }
        return package(command)
    }

    private func package(_ command: String?) -> Package? {
        saved.report.flatMap { ($0.tools + $0.apps + $0.libraries).first { $0.command == command } }
    }

    // MARK: What the person did

    /// What to do outside the model.
    public enum Effect: Equatable, Sendable {
        case check, copy(String), open(URL), showPage, update(Target)
    }

    public mutating func handle(_ event: SurfaceEvent) -> Effect? {
        notice = nil
        switch (event.control, event.action) {
        case ("check", .pressed): return .check
        case ("site", .pressed): return .open(Self.site)
        case ("open", .pressed):
            if places != [.trouble] { places = [] }
            return .showPage
        case ("updates", .pressed) where event.item == "libraries": places = [.libraries]
        case ("updates", .pressed), ("libraries", .pressed):
            // Only a package Homebrew listed, never whatever the event says.
            if let package = package(event.item) { places.append(.package(package.command)) }
        case (PageScreen.backControl, .pressed):
            if places.popLast() == .trouble { trouble = nil }
        case ("copy", .pressed): return openPackage.map { .copy($0.command) }
        case ("update", .pressed):
            guard updating == nil, let package = openPackage, package.isUpdatable else { return nil }
            return .update(.one(package))
        case ("all", .pressed): places = [.all]
        case ("update-all", .pressed):
            // Only from the page that says what it will do.
            guard updating == nil, places.last == .all, let names = saved.report?.updatable, !names.isEmpty else { return nil }
            return .update(.all(names))
        case ("again", .pressed):
            guard updating == nil, let target = trouble?.target else { return nil }
            return .update(target)
        case ("security", .toggled(let on)):
            guard on != (saved.security != nil) else { return nil }
            saved.security = on ? Security() : nil
            return on ? .check : nil
        case ("every", .picked(let value)): saved.every = Every(rawValue: value) ?? saved.every
        default: break
        }
        return nil
    }

    // MARK: Checking

    /// When to refresh the package list next; nil while checking, without Homebrew, or when it's left to the person.
    public func nextCheck(now: Date) -> Date? {
        guard brew != nil, !isChecking, updating == nil, let interval = saved.every.seconds else { return nil }
        // A clock set back can't put the next check further off than one interval.
        let due = saved.checkedAt.map { min($0, now).addingTimeInterval(interval) } ?? now
        return failedAt.map { max(due, $0.addingTimeInterval(Self.retry)) } ?? due
    }

    public mutating func started() {
        isChecking = true
    }

    /// `refreshed` is whether this check asked Homebrew to refresh its list, rather than only reading it again.
    /// A report can come with a failure: the list couldn't be refreshed, but the old one was read.
    /// `verdicts` is nil when nothing was checked for security problems.
    public mutating func finished(_ report: Report?, failure: Failure?, refreshed: Bool, verdicts: [String: Verdict]? = nil, now: Date) {
        isChecking = false
        if let report { saved.report = report }
        if let verdicts, var security = saved.security {
            // A check that couldn't be made doesn't take back a problem that was found.
            security.verdicts = verdicts.merging(security.verdicts.filter { $0.value == .vulnerable }) { new, old in new == .unknown ? old : new }
                .filter { verdicts[$0.key] != nil }
            security.told.removeAll { verdicts[$0] == nil }
            saved.security = security
        }
        // Reading the old list again doesn't settle why it couldn't be refreshed.
        if refreshed || failure != nil || self.failure == .unreadable { self.failure = failure }
        guard refreshed else { return }
        failedAt = failure == nil ? nil : now
        if failure == nil { saved.checkedAt = now }
    }

    // MARK: Security

    func verdict(_ package: Package) -> Verdict? { saved.security?.verdicts[package.build] }
    func isVulnerable(_ package: Package) -> Bool { !package.isApp && verdict(package) == .vulnerable }

    /// Tools with known problems, pinned ones too: holding a version back is a reason to hear about it.
    var vulnerable: [Package] { (saved.report?.tools ?? []).filter(isVulnerable) }
    /// Tools the check has no answer for.
    var unchecked: [Package] {
        saved.security == nil ? [] : (saved.report?.tools ?? []).filter { verdict($0) ?? .unknown == .unknown }
    }

    /// The row beside the notch for problems the person hasn't been told about, or none. Once for each installed
    /// version, and never over an update's own row.
    public mutating func alert() -> [LiveActivity] {
        let new = vulnerable.filter { !(saved.security?.told.contains($0.build) ?? true) }
        guard updating == nil, let first = new.first else { return [] }
        alerted = new.map(\.build)
        let text = new.count == 1 ? "Security update: " + first.name.prefix(40) : "\(new.count) security updates"
        return [LiveActivity("security", symbol: Self.shield, text: text, importance: .high, lasts: 20)]
    }

    /// Told only once Ledge has really shown it: a row that never got a place comes back after the next check.
    public mutating func placed(_ change: ActivityPlacementChange) {
        guard change.activity == "security", change.placement == .center || change.placement == .side else { return }
        saved.security?.told += alerted
        alerted = []
    }

    // MARK: Updating

    public mutating func startedUpdate(_ target: Target) {
        updating = target
        updated = nil
        trouble = nil
        places = []
    }

    public mutating func finishedUpdate(_ report: Report?, trouble: Trouble?) {
        updated = updating
        updating = nil
        if let report { saved.report = report } else { failure = .unreadable }
        show(trouble)
    }

    public mutating func show(_ trouble: Trouble?) {
        self.trouble = trouble
        if trouble != nil { places = [.trouble] }
    }

    /// The row beside the notch. Sent when an update starts and when it ends, not on every change: sending it again
    /// would bring back one that has had its time.
    public func activities() -> [LiveActivity] {
        if let updating {
            return [LiveActivity("update", symbol: Self.symbol, text: "Updating \(updating.label)", progress: .indeterminate)]
        }
        guard let updated else { return [] }
        if trouble != nil {
            return [LiveActivity("update", symbol: "exclamationmark.triangle", text: "Problem updating \(updated.label)", importance: .high, lasts: 8)]
        }
        return [LiveActivity("update", symbol: Self.symbol, text: "Updated \(updated.label)", progress: .done, lasts: 4)]
    }
}
