import Foundation

/// What was counted, by day. Claude Code deletes old sessions, so once counted a day stays here.
public struct Ledger: Codable, Sendable, Equatable {
    /// How far a file was read, and what its next lines need to know.
    struct Place: Codable, Sendable, Equatable {
        var offset = 0
        /// Codex names the model once a turn. Nil until it does: lines before it were imported, not run by Codex.
        var model: String?
        /// Codex versions that write a usage record also write the older count of the same tokens.
        var hasRecords: Bool?
    }

    var days: [String: Day] = [:]
    var places: [String: Place] = [:]
    /// Lines already counted, by day. Replies are logged more than once, and a resumed session copies the old one's.
    var seen: [String: Set<UInt64>] = [:]
    /// Folders the sessions ran in, to find their git history.
    var folders: Set<String> = []
    public var knownFolders: Set<String> { folders }

    public init() {}

    static let calendar = Calendar(identifier: .gregorian)

    static func key(_ date: Date, calendar: Calendar = calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(_ key: String, calendar: Calendar = calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    // MARK: Lines

    /// The day and minute of a line's timestamp, "2026-12-25T06:12:27.123Z".
    private static func moment(_ line: [String: Any]) -> (day: String, minute: Int)? {
        guard let text = line["timestamp"] as? String, let date = try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (key(date), (parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    }

    /// Whether this is the first time this line is counted.
    private mutating func isNew(_ id: String, on day: String) -> Bool {
        // FNV-1a: the same in every run, unlike Hasher.
        let hash = id.utf8.reduce(14_695_981_039_346_656_037 as UInt64) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return seen[day, default: []].insert(hash).inserted
    }

    mutating func addClaude(_ line: [String: Any]) {
        guard let type = line["type"] as? String, type == "assistant" || type == "user",
              let message = line["message"] as? [String: Any], let (day, minute) = Self.moment(line) else { return }
        if let folder = line["cwd"] as? String { folders.insert(folder) }
        if type == "assistant" {
            guard let model = message["model"] as? String, model != "<synthetic>", let usage = message["usage"] as? [String: Any] else { return }
            days[day, default: Day()].minutes.mark(minute)
            func count(_ name: String, in values: [String: Any]? = nil) -> Int { max((values ?? usage)[name] as? Int ?? 0, 0) }
            let written = count("cache_creation_input_tokens")
            let hour = min(count("ephemeral_1h_input_tokens", in: usage["cache_creation"] as? [String: Any] ?? [:]), written)
            let tokens = Tokens(input: count("input_tokens"), output: count("output_tokens"), cacheRead: count("cache_read_input_tokens"),
                                cacheWrite: written - hour, cacheWriteLong: hour,
                                searches: count("web_search_requests", in: usage["server_tool_use"] as? [String: Any] ?? [:]))
            // A reply can be logged with nothing in it before its real count, which is the one to keep.
            guard tokens.total > 0, let id = message["id"] as? String, isNew(id + (line["requestId"] as? String ?? ""), on: day) else { return }
            let rate = Rate(model: model, fast: usage["speed"] as? String == "fast", us: usage["inference_geo"] as? String == "us",
                            prompt: tokens.total - tokens.output)
            days[day, default: Day()].tokens[rate.key, default: Tokens()] += tokens
            return
        }
        days[day, default: Day()].minutes.mark(minute)
        guard let id = line["uuid"] as? String else { return }
        if let result = line["toolUseResult"] as? [String: Any], let patch = result["structuredPatch"] as? [[String: Any]] {
            guard isNew(id, on: day) else { return }
            let changed = patch.flatMap { $0["lines"] as? [String] ?? [] }
            days[day]?.added += changed.count { $0.hasPrefix("+") }
            days[day]?.removed += changed.count { $0.hasPrefix("-") }
            if result["type"] as? String == "create", let content = result["content"] as? String, !content.isEmpty {
                days[day]?.added += content.utf8.count { $0 == UInt8(ascii: "\n") } + (content.hasSuffix("\n") ? 0 : 1)
            }
        } else if Self.isPrompt(line, message), isNew(id, on: day) {
            days[day]?.prompts += 1
        }
    }

    /// Whether a person sent it, rather than a tool, a subagent or Claude Code itself.
    private static func isPrompt(_ line: [String: Any], _ message: [String: Any]) -> Bool {
        guard line["isSidechain"] as? Bool != true, line["isMeta"] as? Bool != true, line["toolUseResult"] == nil else { return false }
        let blocks = message["content"] as? [[String: Any]] ?? []
        guard !blocks.contains(where: { $0["type"] as? String == "tool_result" }) else { return false }
        if let origin = line["origin"] as? [String: Any] { return origin["kind"] as? String == "human" }
        // Older versions don't say. What Claude Code adds itself starts with a tag, like <command-name>.
        let text = message["content"] as? String ?? blocks.lazy.compactMap { $0["text"] as? String }.first ?? ""
        return line["promptSource"] as? String != "system" && !text.isEmpty && !text.hasPrefix("<")
    }

    mutating func addCodex(_ line: [String: Any], at place: inout Place) {
        guard let type = line["type"] as? String, let payload = line["payload"] as? [String: Any], let (day, minute) = Self.moment(line) else { return }
        if type == "turn_context" {
            guard let model = payload["model"] as? String else { return }
            place.model = model
            if let folder = payload["cwd"] as? String { folders.insert(folder) }
            if let turn = payload["turn_id"] as? String, isNew(turn, on: day) { days[day, default: Day()].prompts += 1 }
        }
        guard let model = place.model else { return }
        days[day, default: Day()].minutes.mark(minute)

        let usage: [String: Any], id: String
        if type == "token_usage_record", let record = payload["usage"] as? [String: Any], let response = payload["response_id"] as? String {
            place.hasRecords = true
            (usage, id) = (record, response)
        } else if place.hasRecords != true, payload["type"] as? String == "token_count", let info = payload["info"] as? [String: Any],
                  let last = info["last_token_usage"] as? [String: Any] {
            // Repeated as it is when only the limits changed, so the running total and time tell a new one.
            let total = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? Int ?? 0
            (usage, id) = (last, "\(line["timestamp"] ?? "") \(total)")
        } else { return }
        func count(_ name: String) -> Int { max(usage[name] as? Int ?? 0, 0) }
        let read = count("cached_input_tokens"), written = count("cache_write_input_tokens")
        let tokens = Tokens(input: max(count("input_tokens") - read - written, 0), output: count("output_tokens"), cacheRead: read, cacheWrite: written)
        guard tokens.total > 0, isNew(id, on: day) else { return }
        days[day, default: Day()].tokens[Rate(model: model, prompt: count("input_tokens")).key, default: Tokens()] += tokens
    }

    // MARK: Git

    /// Takes in ``GitLog/format`` output from every repository. A day never goes down: a deleted branch takes its commits along.
    public mutating func addCommits(_ commits: [GitLog.Commit]) {
        for (day, commits) in Dictionary(grouping: Dictionary(commits.map { ($0.hash, $0) }) { a, _ in a }.values, by: \.day) {
            let withAI = commits.count(where: \.withAI)
            guard withAI > 0 || days[day] != nil else { continue }
            days[day, default: Day()].commits = max(days[day]?.commits ?? 0, commits.count)
            days[day, default: Day()].commitsWithAI = max(days[day]?.commitsWithAI ?? 0, withAI)
        }
    }

    // MARK: Files

    private static let newline = Data([0x0A])
    /// Only these lines are worth parsing; the rest, over half, are skipped unread.
    private static let claudeMarks = [Data(#""type":"assistant""#.utf8), Data(#""type":"user""#.utf8)]

    /// Reads what was added to each session file since the last time. `claude` and `codex` are the folders the two
    /// keep sessions in; one that isn't there is one that isn't used.
    public mutating func read(claude: [URL], codex: [URL], now: Date = Date()) {
        var found = Set<String>()
        for (folders, isClaude) in [(claude, true), (codex, false)] {
            for file in folders.flatMap(Self.sessions) {
                found.insert(file.path)
                read(file, isClaude: isClaude)
            }
        }
        places = places.filter { found.contains($0.key) }
        // shortcut: ids are kept 90 days, so an older session resumed later could be counted again; keep more if it happens.
        let oldest = Self.key(now.addingTimeInterval(-90 * 86_400))
        seen = seen.filter { $0.key >= oldest }
        days = days.filter { !$0.value.isEmpty }
    }

    private static func sessions(in folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        return files?.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }.sorted { $0.path < $1.path } ?? []
    }

    private mutating func read(_ file: URL, isClaude: Bool) {
        var place = places[file.path] ?? Place()
        guard let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size != place.offset else { return }
        // Shorter than before is rewritten, so read it again; what was counted won't be twice.
        if size < place.offset { place = Place() }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        do { try handle.seek(toOffset: UInt64(place.offset)) } catch { return }
        var rest = Data()
        while let chunk = autoreleasepool(invoking: { try? handle.read(upToCount: 4 << 20) }), !chunk.isEmpty {
            // Only the new part can hold the end of a line, so a line of many megabytes isn't searched over and over.
            guard let last = chunk.lastIndex(of: 0x0A) else { rest.append(chunk); continue }
            rest.append(chunk[...last])
            for line in rest.split(separator: 0x0A) {
                autoreleasepool {
                    if isClaude, !Self.claudeMarks.contains(where: { line.range(of: $0) != nil }) { return }
                    guard let line = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
                    if isClaude { addClaude(line) } else { addCodex(line, at: &place) }
                }
            }
            // A last line still being written waits for next time.
            place.offset += rest.count
            rest = Data(chunk[(last + 1)...])
        }
        places[file.path] = place
    }
}
