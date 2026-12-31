import Foundation

/// A formula or app with a newer version.
public struct Package: Codable, Sendable, Equatable {
    public var name: String
    public var installed: String
    public var current: String
    public var isPinned: Bool
    public var isApp: Bool

    /// The version that's installed, which is what a security check is about.
    var build: String { name + " " + installed }

    /// The command that updates it, for the person to paste into a terminal.
    public var command: String { "brew upgrade \(isApp ? "--cask" : "--formula") \(name)" }
}

/// What Homebrew's security check said about a tool's installed version.
public enum Verdict: String, Codable, Sendable {
    /// It has known problems, and there's a newer version.
    case vulnerable
    /// None are known, which isn't the same as safe.
    case noneKnown
    /// Homebrew couldn't tell.
    case unknown
}

/// What's outdated, sorted by whether the person asked for it.
public struct Report: Codable, Sendable, Equatable {
    /// Formulae installed by name.
    public var tools: [Package]
    /// Casks.
    public var apps: [Package]
    /// Formulae installed only because something else needs them.
    public var libraries: [Package]

    /// Reads `brew outdated --json=v2` and `brew list --installed-on-request --formula`. Throws when the JSON isn't
    /// what Homebrew documents, so a changed format never reads as "up to date".
    public init(outdated: Data, onRequest: String) throws {
        struct Answer: Decodable {
            struct Item: Decodable {
                var name: String
                var installed_versions: [String]
                var current_version: String
                var pinned: Bool?
            }
            var formulae: [Item]
            var casks: [Item]
        }
        let answer = try JSONDecoder().decode(Answer.self, from: outdated)
        func packages(_ items: [Answer.Item], isApp: Bool) -> [Package] {
            items.filter { Self.isName($0.name) }.map {
                Package(name: $0.name, installed: $0.installed_versions.last ?? "", current: $0.current_version,
                        isPinned: $0.pinned ?? false, isApp: isApp)
            }
        }
        // One list may say "user/tap/tool" where the other says "tool".
        let chosen = Set(onRequest.split(whereSeparator: \.isWhitespace).map { Self.short($0) })
        let formulae = packages(answer.formulae, isApp: false)
        tools = formulae.filter { chosen.contains(Self.short($0.name)) }
        libraries = formulae.filter { !chosen.contains(Self.short($0.name)) }
        apps = packages(answer.casks, isApp: true)
    }

    static func short(_ name: some StringProtocol) -> String { String(name.split(separator: "/").last ?? "") }

    /// Whether a name is safe in a command, here or pasted into a shell.
    static func isName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9@+._\/-]*/) != nil
    }
}

/// Why a check didn't work.
public enum Failure: Error, Equatable, Sendable {
    /// Another `brew` is using Homebrew.
    case busy
    /// Homebrew couldn't refresh its package list; what it already knew was still read.
    case notRefreshed
    /// Homebrew's answer couldn't be read.
    case unreadable

    /// What `brew update` meant by failing.
    public static func updating(_ errors: String) -> Failure {
        errors.contains("already running") || errors.contains("already locked") ? .busy : .notRefreshed
    }
}

/// What the person asked to update.
public enum Target: Equatable, Sendable {
    case one(Package)
    /// Every outdated formula that isn't pinned, by name.
    case all([String])

    var names: [String] {
        switch self {
        case .one(let package): [package.name]
        case .all(let names): names
        }
    }

    /// "gh", or "23 packages".
    var label: String {
        switch self {
        case .one(let package): String(package.name.prefix(36))
        case .all(let names): count(names.count, "package", "packages")
        }
    }
}

/// The person's Homebrew.
public struct Brew: Sendable {
    public let path: String
    /// Building from source can take this long; a prebuilt package takes seconds.
    static let upgradeDeadline: TimeInterval = 7_200

    public init(path: String) { self.path = path }

    /// Apple silicon's place, then Intel's.
    public static func find() -> String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var prefix: URL { URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent() }

    /// Refreshes the package list. Nil when it worked.
    public func refresh() async throws -> Failure? {
        let update = try await Command.run(path, ["update", "--quiet"], deadline: 300)
        return update.status == 0 ? nil : .updating(update.errors)
    }

    public func report() async throws -> Report {
        let outdated = try await Command.run(path, ["outdated", "--json=v2"], deadline: 60)
        let chosen = try await Command.run(path, ["list", "--installed-on-request", "--formula"], deadline: 60)
        guard outdated.status == 0, chosen.status == 0 else { throw Failure.unreadable }
        return try Report(outdated: outdated.output, onRequest: String(decoding: chosen.output, as: UTF8.self))
    }

    /// Asks which of these have known security problems, by `Package.build`. Homebrew sends their names and versions to
    /// OSV.dev. It refuses a whole question when it can't answer for one tool, so then each is asked about alone.
    public func scan(_ tools: [Package]) async -> [String: Verdict] {
        let end = Date().addingTimeInterval(120)
        func ask(_ asked: [Package]) async -> [String: Verdict]? {
            // The exit status is 1 both when it finds something and when it can't answer; only the JSON tells them apart.
            guard !asked.isEmpty, !Task.isCancelled, Date() < end,
                  let answer = try? await Command.run(path, ["outdated", "--vulnerable", "--json=v2"] + asked.map(\.name), deadline: 60),
                  let found = try? Report(outdated: answer.output, onRequest: "") else { return nil }
            let names = Set(found.libraries.map { Report.short($0.name) })
            return Dictionary(asked.map { ($0.build, names.contains(Report.short($0.name)) ? .vulnerable : .noneKnown) }) { $1 }
        }
        if let verdicts = await ask(tools) { return verdicts }
        var verdicts: [String: Verdict] = [:]
        for tool in tools { verdicts[tool.build] = tools.count == 1 ? .unknown : await ask([tool])?[tool.build] ?? .unknown }
        return verdicts
    }

    /// Updates these formulae and what they need. Never apps, which can ask for a password.
    public func upgrade(_ names: [String]) async throws -> Command {
        try await Command.run(path, ["upgrade", "--formula"] + names, deadline: Self.upgradeDeadline)
    }

    public func upgrade(_ target: Target) async throws -> Command { try await upgrade(target.names) }

    /// The formulae whose commands are in place.
    public func linked() -> Set<String> {
        let names = try? FileManager.default.contentsOfDirectory(atPath: prefix.appendingPathComponent("var/homebrew/linked").path)
        return Set((names ?? []).filter(Report.isName))
    }

    /// Puts back the commands of formulae that were linked before an update and no longer are, which is what an update
    /// killed halfway leaves. Returns the ones it couldn't.
    public func repair(_ before: some Sequence<String>) async -> [String] {
        let now = linked()
        // One that's gone was removed on purpose, by the update or the person.
        let missing = before.filter { !now.contains($0) && FileManager.default.fileExists(atPath: prefix.appendingPathComponent("Cellar/\($0)").path) }.sorted()
        guard !missing.isEmpty else { return [] }
        guard let report = try? await report() else { return missing }
        // Still outdated means its new version is only half there. Linking that would leave a broken command that
        // Homebrew calls up to date, so the update is finished first.
        let outdated = Set((report.tools + report.libraries).map { Report.short($0.name) })
        let unfinished = missing.filter(outdated.contains)
        var broken: [String] = []
        if !unfinished.isEmpty, (try? await upgrade(unfinished))?.status != 0 { broken = unfinished }
        for name in missing where !broken.contains(name) {
            // Homebrew answers 0 without linking for one that's now keg-only, which is as it should be.
            if (try? await Command.run(path, ["link", name], deadline: 60))?.status != 0 { broken.append(name) }
        }
        return broken
    }
}

/// An update that didn't work, for the page.
public struct Trouble: Equatable, Sendable {
    public var title: String
    public var detail: String
    /// What brew printed.
    public var lines: [String]
    /// What to try again; nil when trying again wouldn't help.
    public var target: Target?

    /// Nil when everything asked for is updated and in place. `report` is what's outdated now, nil if that couldn't be
    /// read.
    public init?(_ target: Target, _ result: Command, report: Report?, broken: [String]) {
        if !broken.isEmpty {
            self.init(broken: broken)
            lines = result.status == 0 ? [] : result.lastLines
            return
        }
        let left = Set(((report?.tools ?? []) + (report?.libraries ?? [])).filter { !$0.isPinned }.map(\.name))
        let isLeft = target.names.contains(where: left.contains)
        guard result.status != 0 || isLeft else { return nil }
        var title = isLeft ? "Couldn't update \(target.label)" : "Updated \(target.label), with a problem"
        var again = isLeft ? target : nil
        if case .all(let names) = target, isLeft {
            let rest = names.filter(left.contains)
            title = "\(rest.count) of \(target.label) not updated"
            again = .all(rest)
        }
        self.init(title: title, detail: result.status == -1 ? "The update was stopped before it finished." : "This is what Homebrew said:",
                  lines: result.lastLines, target: again)
    }

    private init(title: String, detail: String, lines: [String] = [], target: Target? = nil) {
        self.title = title
        self.detail = detail
        self.lines = lines
        self.target = target
    }

    /// Commands that are missing and couldn't be put back.
    public init(broken: [String]) {
        let names = broken.prefix(3).joined(separator: ", ") + (broken.count > 3 ? " and \(broken.count - 3) more" : "")
        self.init(title: "Commands missing: \(names)",
                  detail: "Homebrew couldn't put them back after an update. Check for updates to try again, or run brew link \(broken.first ?? "") in a terminal to see why.")
    }

    /// Nothing ran.
    public init(_ target: Target, notStarted detail: String) {
        self.init(title: "Couldn't update \(target.label)", detail: detail, target: target)
    }
}
