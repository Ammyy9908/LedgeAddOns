import Foundation

/// Runs a program by its full path with an argument list, never through a shell.
public struct Command: Sendable {
    /// -1 when it was stopped.
    public var status: Int32
    public var output: Data
    public var errors: String

    /// `line` gets each line of output as it comes. Cancelling the task stops the program and whatever it started, such
    /// as ffmpeg, which outlives yt-dlp when only yt-dlp is told to stop.
    public static func run(_ path: String, _ arguments: [String], line: (@Sendable (String) -> Void)? = nil) async throws -> Command {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8"]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let (ended, end) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in end.finish() }
        try Task.checkCancellation()
        try process.run()
        let group = process.processIdentifier

        let read = Task { await Self.read(output.fileHandleForReading, line: line) }
        let readErrors = Task { await Self.read(errors.fileHandleForReading, line: nil) }
        await withTaskCancellationHandler {
            // Unstructured, so cancelling still waits for the program to go.
            await Task { for await _ in ended {} }.value
        } onCancel: {
            // Foundation gives each program a process group of its own, which its children share.
            killpg(group, SIGTERM)
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                if process.isRunning { killpg(group, SIGKILL) }
            }
        }
        // Nothing it started may outlive it, or hold the pipes open and keep this waiting.
        killpg(group, SIGKILL)
        return Command(status: process.terminationReason == .exit ? process.terminationStatus : -1,
                       output: await read.value, errors: String(decoding: await readErrors.value, as: UTF8.self))
    }

    private static func read(_ handle: FileHandle, line: (@Sendable (String) -> Void)?) async -> Data {
        let (chunks, chunk) = AsyncStream<Data>.makeStream()
        handle.readabilityHandler = {
            let data = $0.availableData
            if data.isEmpty {
                $0.readabilityHandler = nil
                chunk.finish()
            } else { chunk.yield(data) }
        }
        var all = Data(), rest = Data()
        for await data in chunks {
            all.append(data)
            guard let line else { continue }
            rest.append(data)
            while let end = rest.firstIndex(of: 10) {
                line(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
                rest = Data(rest[rest.index(after: end)...])
            }
        }
        return all
    }
}
