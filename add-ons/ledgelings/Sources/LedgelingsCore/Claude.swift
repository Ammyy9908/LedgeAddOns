import Foundation

/// What Claude Code is doing across its sessions, from its hooks: enough for a pet to act on, and nothing kept.
public struct ClaudeWatch: Sendable {
    /// A step in a few words, with an SF Symbol: "Editing Foo.swift".
    public struct Step: Equatable, Sendable {
        public let text: String
        public let symbol: String
    }

    public enum Work: Equatable, Sendable {
        case idle
        case working(Step?)
        /// Waiting for the person to allow or answer something.
        case asking
    }

    private var sessions: [String: (work: Work, at: Date)] = [:]

    public init() {}

    /// The session that needs the person, else the latest at work. One quiet for half an hour was closed without saying.
    public func work(at now: Date = Date()) -> Work {
        let live = sessions.values.filter { now.timeIntervalSince($0.at) < 30 * 60 }.sorted { $0.at > $1.at }
        return live.first { $0.work == .asking }?.work ?? live.first?.work ?? .idle
    }

    /// Takes one hook event. True when it finished a turn.
    public mutating func apply(_ event: [String: Any], at now: Date = Date()) -> Bool {
        guard let id = event["session_id"] as? String, let name = event["hook_event_name"] as? String else { return false }
        let tool = event["tool_name"] as? String ?? ""
        switch name {
        case "UserPromptSubmit", "PostToolUse": sessions[id] = (.working(nil), now)
        // These two are questions for the person, asked as tools.
        case "PreToolUse" where ["AskUserQuestion", "ExitPlanMode"].contains(tool): sessions[id] = (.asking, now)
        case "PreToolUse": sessions[id] = (.working(Self.step(tool, event["tool_input"] as? [String: Any] ?? [:])), now)
        case "PermissionRequest": sessions[id] = (.asking, now)
        case "Notification" where event["notification_type"] as? String == "permission_prompt": sessions[id] = (.asking, now)
        case "Stop": return sessions.removeValue(forKey: id) != nil
        case "SessionEnd": sessions[id] = nil
        default: break
        }
        return false
    }

    /// Commands show only their first two words: the rest can hold a password, and this is on the desktop.
    static func step(_ tool: String, _ input: [String: Any]) -> Step {
        let file = ((input["file_path"] ?? input["notebook_path"]) as? String).map { String(($0 as NSString).lastPathComponent.prefix(32)) }
        switch tool {
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return Step(text: "Editing \(file ?? "a file")", symbol: "pencil")
        case "Read": return Step(text: "Reading \(file ?? "a file")", symbol: "doc.text")
        case "Grep", "Glob": return Step(text: "Searching", symbol: "magnifyingglass")
        case "WebFetch", "WebSearch": return Step(text: "Browsing", symbol: "globe")
        case "Bash": return Step(text: "Running \(commandName(input["command"] as? String ?? ""))", symbol: "terminal")
        default: return Step(text: "Working", symbol: "sparkle")
        }
    }

    /// "swift build" from "cd x && FOO=1 swift build -c release": plain words only, so no path, setting or secret.
    static func commandName(_ command: String) -> String {
        let last = command.split(separator: "\n").first?.components(separatedBy: "&&").last ?? ""
        let words = last.split(separator: " ").drop { $0.contains("=") }.prefix(2)
        let plain = words.prefix { $0.count <= 16 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0 == "-") } && !$0.hasPrefix("-") }
        return plain.isEmpty ? "a command" : plain.joined(separator: " ")
    }
}
