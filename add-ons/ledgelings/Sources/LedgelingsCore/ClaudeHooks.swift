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
        ("UserPromptSubmit", false), ("PreToolUse", true), ("PostToolUse", true), ("PermissionRequest", true),
        ("Notification", false), ("Stop", false), ("SessionEnd", false),
    ]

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
    public static func connect(_ data: Data?, command: String) throws -> Data {
        var settings = try without(object(data))
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if event.matcher { entry["matcher"] = "*" }
            hooks[event.name] = (hooks[event.name] as? [Any] ?? []) + [entry]
        }
        settings["hooks"] = hooks
        return try serialize(settings)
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
