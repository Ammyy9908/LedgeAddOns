import Foundation

/// Ledge's hooks in Claude Code's `settings.json`: puts them in, takes them out, and says whether they're there.
/// Everything else in the file stays as it was, apart from key order and spacing.
///
/// Each hook pipes Claude Code's event to the add-on's socket with `nc` and prints nothing, so Claude Code decides as it
/// would without it. When Ledge isn't running, `nc` fails and `|| true` keeps that quiet.
public enum ClaudeHooks {
    /// Ends every command this add-on adds, so it finds its own and nobody else's. The Agents add-on has another.
    public static let marker = "# ledge-ledgelings"

    /// The events it listens to, and whether they take a tool matcher.
    static let events: [(name: String, matcher: Bool)] = [
        ("UserPromptSubmit", false), ("PreToolUse", true), ("PostToolUse", true), ("PostToolUseFailure", true),
        ("PermissionRequest", true), ("Notification", false), ("Stop", false), ("SessionEnd", false), ("Interrupt", false),
    ]

    /// Whether Claude Code at this path knows Interrupt. Before 2.1.335 it warns about the name each time it starts.
    /// shortcut: reads the version from the path, as its installer and Homebrew have it; an npm install counts as older.
    public static func knowsInterrupt(_ path: String) -> Bool {
        path.split(separator: "/").contains {
            let parts = $0.split(separator: ".").map { Int($0) }
            guard parts.count == 3, let major = parts[0], let minor = parts[1], let patch = parts[2] else { return false }
            return (major, minor, patch) >= (2, 1, 335)
        }
    }

    public struct Unreadable: Error, CustomStringConvertible {
        public var description: String { "Claude Code's settings.json isn't a JSON object Ledge can read" }
    }

    public static func command(socket: String) -> String {
        "/usr/bin/nc -U '\(socket.replacingOccurrences(of: "'", with: "'\\''"))' 2>/dev/null || true \(marker)"
    }

    public static func isConnected(_ data: Data?) -> Bool {
        guard let settings = try? object(data), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { ($0 as? [Any])?.contains(where: isOurs) == true }
    }

    /// The settings with Ledge's hooks, replacing any it added before.
    public static func connect(_ data: Data?, command: String, interrupt: Bool) throws -> Data {
        var settings = try without(object(data))
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events where interrupt || event.name != "Interrupt" {
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if event.matcher { entry["matcher"] = "*" }
            hooks[event.name] = (hooks[event.name] as? [Any] ?? []) + [entry]
        }
        settings["hooks"] = hooks
        return try serialize(settings)
    }

    /// The settings with the hooks this version listens to, or nil when they're there already or it isn't connected.
    public static func refreshed(_ data: Data?, interrupt: Bool) throws -> Data? {
        guard isConnected(data), let data else { return nil }
        let hooks = try object(data)["hooks"] as? [String: Any] ?? [:]
        let ours = hooks.compactMapValues { ($0 as? [Any])?.first(where: isOurs) as? [String: Any] }
        let wanted = Set(events.map(\.name)).subtracting(interrupt ? [] : ["Interrupt"])
        let command = (ours.values.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
        guard Set(ours.keys) != wanted, let command else { return nil }
        return try connect(data, command: command, interrupt: interrupt)
    }

    /// The settings without Ledge's hooks.
    public static func disconnect(_ data: Data?) throws -> Data {
        try serialize(without(object(data)))
    }

    static func object(_ data: Data?) throws -> [String: Any] {
        guard let data, data.contains(where: { !Set<UInt8>([0x20, 0x09, 0x0A, 0x0D]).contains($0) }) else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Unreadable() }
        if let hooks = object["hooks"], !(hooks is [String: Any]) { throw Unreadable() }
        return object
    }

    static func isOurs(_ entry: Any) -> Bool {
        ((entry as? [String: Any])?["hooks"] as? [Any])?.contains {
            (($0 as? [String: Any])?["command"] as? String)?.hasSuffix(marker) == true
        } == true
    }

    static func without(_ settings: [String: Any]) -> [String: Any] {
        var settings = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return settings }
        for (event, entries) in hooks {
            guard let list = entries as? [Any] else { continue }
            let kept = list.filter { !isOurs($0) }
            if kept.count != list.count { hooks[event] = kept.isEmpty ? nil : kept }
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        return settings
    }

    static func serialize(_ settings: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data("\n".utf8)
    }
}
