import Foundation

/// What `git log` is asked, and what it answers.
public enum GitLog {
    public struct Commit: Sendable, Equatable {
        var hash: String
        var day: String
        var withAI: Bool
    }

    /// The person's own commits on any branch. Email is matched as it is, not as a pattern.
    public static func arguments(email: String, days: Int = 45) -> [String] {
        ["log", "--all", "--no-merges", "--fixed-strings", "--author=<\(email)>", "--since=\(days).days",
         "--format=%H%x1f%at%x1f%ce%x1f%(trailers:key=Co-authored-by,valueonly,separator=%x2C)"]
    }

    public static func commits(_ output: String) -> [Commit] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\u{1f}", omittingEmptySubsequences: false)
            // GitHub commits a squashed pull request again; its own commits were counted already.
            guard parts.count == 4, let seconds = TimeInterval(parts[1]), parts[2] != "noreply@github.com" else { return nil }
            let authors = parts[3].lowercased()
            return Commit(hash: String(parts[0]), day: Ledger.key(Date(timeIntervalSince1970: seconds)),
                          withAI: ["claude", "anthropic.com", "codex", "openai.com"].contains { authors.contains($0) })
        }
    }
}
