import Foundation
import AIWorklogCore

/// Asks git, which only reads, for the commits in the folders sessions ran in.
enum Git {
    static func commits(in folders: Set<String>) -> [GitLog.Commit] {
        // Without the developer tools, /usr/bin/git opens Apple's installer instead of answering.
        guard run("/usr/bin/xcode-select", ["-p"]) != nil else { return [] }
        let repositories = Set(folders.compactMap { git($0, ["rev-parse", "--path-format=absolute", "--git-common-dir"]) }.map(trim))
        return repositories.flatMap { repository -> [GitLog.Commit] in
            guard let email = git(repository, ["config", "user.email"]).map(trim), !email.isEmpty,
                  let log = git(repository, GitLog.arguments(email: email)) else { return [] }
            return GitLog.commits(log)
        }
    }

    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func git(_ folder: String, _ arguments: [String]) -> String? {
        guard FileManager.default.fileExists(atPath: folder) else { return nil }
        return run("/usr/bin/git", ["-C", folder] + arguments)
    }

    private static func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // A folder on a drive that went away can hang git; leave that one out.
        let deadline = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: deadline)
        defer { deadline.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
