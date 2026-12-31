import Foundation

/// Runs `brew` by its full path with an argument list, never through a shell.
public struct Command: Sendable {
    public var status: Int32
    public var output: Data
    public var errors: String

    /// The last few lines worth reading: from the last error on, without colours.
    var lastLines: [String] {
        let text = errors.contains(where: { !$0.isWhitespace }) ? errors : String(decoding: output, as: UTF8.self)
        let lines = text.replacing(/\u{1B}\[[0-9;]*[A-Za-z]/, with: "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let start = lines.lastIndex { $0.hasPrefix("Error:") } ?? max(0, lines.count - 5)
        return lines[start...].prefix(5).map { String($0.prefix(180)) }
    }

    /// Asks it to stop after `deadline` seconds, or when the task is cancelled.
    public static func run(_ path: String, _ arguments: [String], deadline: TimeInterval) async throws -> Command {
        // Files, not pipes: something brew leaves running can't hold them open and keep this waiting.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ledge-homebrew-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("output"), errors = folder.appendingPathComponent("errors")
        try Data().write(to: output)
        try Data().write(to: errors)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging([
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOMEBREW_NO_AUTO_UPDATE": "1",
            "HOMEBREW_NO_ENV_HINTS": "1",
            // The person was asked on the page, and nobody can answer here.
            "HOMEBREW_NO_ASK": "1",
            // A choice made in the person's shell can't be seen from here, so never send any.
            "HOMEBREW_NO_ANALYTICS": "1",
        ]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = try FileHandle(forWritingTo: errors)
        let (ended, end) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in end.finish() }
        try Task.checkCancellation()
        try process.run()
        let timer = Task {
            try await Task.sleep(for: .seconds(deadline))
            process.terminate()
        }
        await withTaskCancellationHandler {
            // Unstructured, so cancelling asks brew to stop and still waits for it to.
            await Task { for await _ in ended {} }.value
        } onCancel: { process.terminate() }
        timer.cancel()
        return Command(status: process.terminationReason == .exit ? process.terminationStatus : -1,
                       output: try Data(contentsOf: output), errors: String(decoding: try Data(contentsOf: errors), as: UTF8.self))
    }
}
