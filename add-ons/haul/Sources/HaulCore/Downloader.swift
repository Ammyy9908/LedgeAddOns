import AVFoundation
import Foundation

/// The yt-dlp and ffmpeg that Homebrew installed.
public struct Tools: Equatable, Sendable {
    public var ytdlp: String
    public var ffmpeg: String
    /// When this yt-dlp came out. Its version is a date, and Homebrew keeps it in a folder named after that.
    var released: Date?

    public init(ytdlp: String, ffmpeg: String) {
        self.ytdlp = ytdlp
        self.ffmpeg = ffmpeg
    }

    /// Looks in Apple silicon's place, then Intel's. Gives the names of what's missing when something is.
    public static func find(in folders: [String] = ["/opt/homebrew/bin", "/usr/local/bin"]) -> Result<Tools, Missing> {
        func path(_ name: String) -> String? { folders.map { $0 + "/" + name }.first(where: FileManager.default.isExecutableFile(atPath:)) }
        let ytdlp = path("yt-dlp"), ffmpeg = path("ffmpeg")
        if let ytdlp, let ffmpeg {
            var tools = Tools(ytdlp: ytdlp, ffmpeg: ffmpeg)
            tools.released = released(URL(fileURLWithPath: ytdlp).resolvingSymlinksInPath().path)
            return .success(tools)
        }
        return .failure(Missing(names: [ytdlp == nil ? "yt-dlp" : nil, ffmpeg == nil ? "ffmpeg" : nil].compactMap { $0 }))
    }

    static func released(_ path: String) -> Date? {
        guard let match = path.firstMatch(of: /\/yt-dlp\/(\d{4})\.(\d{1,2})\.(\d{1,2})/) else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3)))
    }

    /// Sites change, and a yt-dlp over a month old may not have caught up.
    func isOld(_ now: Date = Date()) -> Bool { released.map { now.timeIntervalSince($0) > 30 * 86_400 } ?? false }

    public struct Missing: Error, Equatable, Sendable {
        public var names: [String]
        public var command: String { "brew install " + names.joined(separator: " ") }
    }
}

/// How far a download is.
public struct Headway: Equatable, Sendable {
    /// 0 to 1, over picture and sound together; nil when the site doesn't say how much there is.
    public var fraction: Double?
    var speed: Double?
    /// Seconds left, as yt-dlp sees it.
    var left: Double?
    /// It's all here, and ffmpeg is joining it or taking the sound out.
    var isFinishing = false
}

public struct Downloader: Sendable {
    public var tools: Tools

    public init(tools: Tools) { self.tools = tools }

    /// On every run: nothing from the person's own yt-dlp settings or plug-ins, one video, and no YouTube.
    private var base: [String] {
        ["--ignore-config", "--no-plugin-dirs", "--no-playlist", "--no-warnings", "--color", "never", "--socket-timeout", "20",
         "--playlist-items", "1:2", "--use-extractors", "default,-youtube.*", "--ffmpeg-location", tools.ffmpeg]
    }

    /// Asks the site what's at the link, then which file each choice would be.
    public func lookUp(_ url: URL) async throws -> Video {
        guard Link.isWeb(url) else { throw Problem.notALink }
        guard !Link.isYouTube(url) else { throw Problem.youTube }
        let answer = try await Command.run(tools.ytdlp, base + ["-J", "--", url.absoluteString])
        try Task.checkCancellation()
        guard answer.status == 0 else { throw Problem(answer.errors) }
        let info = try Info.read(answer.output)

        // Read back from a file, so the site isn't asked again.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("haul-\(UUID().uuidString).json")
        try answer.output.write(to: file, options: .atomic)
        defer { try? FileManager.default.removeItem(at: file) }
        let found = await withTaskGroup(of: Choice?.self) { group in
            for kind in Kind.allCases {
                group.addTask {
                    guard let answer = try? await Command.run(tools.ytdlp, base + kind.arguments + ["-J", "--load-info-json", file.path]),
                          answer.status == 0 else { return nil }
                    return try? Info.read(answer.output).choice(kind)
                }
            }
            return await group.reduce(into: [Kind: Choice]()) { if let choice = $1 { $0[choice.kind] = choice } }
        }
        try Task.checkCancellation()
        // Best only when it's something else.
        let choices = Kind.allCases.compactMap { found[$0] }.filter { $0.kind != .best || $0.formats != found[.video]?.formats }
        guard !choices.isEmpty else { throw Problem.noVideo }
        let title = String((info.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").prefix(300))
        return Video(url: url, title: title.isEmpty ? Link.site(url) : title, seconds: info.duration, choices: choices)
    }

    /// Downloads into `folder`, which is this download's own, and gives the finished file in it. Run again with the same
    /// folder, it carries on from what's there.
    public func download(_ url: URL, _ choice: Choice, into folder: URL, progress: @escaping @Sendable (Headway) -> Void) async throws -> URL {
        guard !Link.isYouTube(url) else { throw Problem.youTube }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let meter = Meter(choice)
        let answer = try await Command.run(tools.ytdlp, base + choice.kind.arguments + [
            "--newline", "--progress", "--progress-delta", "0.5", "--no-simulate",
            // Its ten tries otherwise take no time at all, and a short break in the Wi-Fi ends the download.
            "--retry-sleep", "2", "--retry-sleep", "fragment:2",
            "--progress-template", "download:haul-get %(info.format_id)s %(progress.{downloaded_bytes,total_bytes,total_bytes_estimate,speed,eta,fragment_index,fragment_count})j",
            "--progress-template", "postprocess:haul-finish %(progress.postprocessor)s",
            "--print", "after_move:haul-done %(filepath)s",
            "-P", folder.path, "-o", "%(title).150B.%(ext)s", "--", url.absoluteString,
        ]) { line in if let now = meter.read(line) { progress(now) } }
        try Task.checkCancellation()
        guard answer.status == 0 else {
            let problem = Problem(answer.errors)
            // ffmpeg only says that it failed.
            if case .unreadable = problem, Files.isFull(folder) { throw Problem.full }
            throw problem
        }
        let path = String(decoding: answer.output, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix("haul-done ") }?.dropFirst(10)
        guard let path, FileManager.default.fileExists(atPath: String(path)) else { throw Problem.unreadable([]) }
        return URL(fileURLWithPath: String(path))
    }

    /// Whether macOS can play it, so QuickTime and Quick Look can.
    public static func plays(_ file: URL) async -> Bool {
        (try? await AVURLAsset(url: file).load(.isPlayable)) ?? false
    }
}

/// Turns yt-dlp's progress, which starts again at 0 for the sound, into one that only goes up.
final class Meter: @unchecked Sendable {
    private struct Line: Decodable {
        var downloaded_bytes: Double?
        var total_bytes: Double?
        var total_bytes_estimate: Double?
        var speed: Double?
        var eta: Double?
        var fragment_index: Double?
        var fragment_count: Double?
    }
    private let formats: [String]
    private let shares: [Double]
    private let lock = NSLock()
    private var highest = 0.0

    init(_ choice: Choice) {
        let count = choice.formats.count, sizes = choice.sizes.compactMap { $0 }.map(Double.init), total = sizes.reduce(0, +)
        formats = choice.formats
        // Sound is small beside the picture, when the sizes aren't known.
        shares = if sizes.count == count, total > 0 { sizes.map { $0 / total } }
            else if count == 2 { [0.9, 0.1] }
            else { Array(repeating: 1 / Double(max(count, 1)), count: count) }
    }

    func read(_ line: String) -> Headway? {
        if line.hasPrefix("haul-finish ") {
            // Every download ends by moving its file, which is no work here.
            return line.hasSuffix(" MoveFiles") ? nil : Headway(fraction: nil, speed: nil, isFinishing: true)
        }
        let parts = line.split(separator: " ", maxSplits: 2)
        guard parts.count == 3, parts[0] == "haul-get", let now = try? JSONDecoder().decode(Line.self, from: Data(parts[2].utf8)) else { return nil }
        let part: Double? = if let total = now.total_bytes, total > 0 { (now.downloaded_bytes ?? 0) / total }
            else if let count = now.fragment_count, count > 0 { (now.fragment_index ?? 0) / count }
            else if let total = now.total_bytes_estimate, total > 0 { (now.downloaded_bytes ?? 0) / total }
            else { nil }
        guard let part else { return Headway(fraction: nil, speed: now.speed, left: now.eta) }
        let index = formats.firstIndex(of: String(parts[1])) ?? 0
        return lock.withLock {
            highest = max(highest, min(1, shares[..<index].reduce(0, +) + (shares.isEmpty ? 1 : shares[index]) * min(1, max(0, part))))
            return Headway(fraction: highest, speed: now.speed, left: now.eta)
        }
    }
}

/// Where files go, and whether they fit.
public enum Files {
    static let reserve: Int64 = 1_000_000_000

    /// Why a download shouldn't start: its folder is gone, or there's no room. `job` is where it's put together. When the
    /// site didn't say how big it is, yt-dlp finds out.
    public static func obstacle(to choice: Choice, job: URL, folder: URL) -> Problem? {
        guard let there = volume(folder) else { return .cannotSave }
        guard let size = choice.size, let here = volume(job.deletingLastPathComponent()) else { return nil }
        let files = (try? FileManager.default.contentsOfDirectory(at: job, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let have = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        // Joining picture and sound writes the whole file again beside them.
        let work = choice.sizes.count > 1 ? size * 2 : size
        if here.free < max(0, work - have) + reserve { return .full }
        return here.id != there.id && there.free < size ? .full : nil
    }

    static func isFull(_ folder: URL) -> Bool { volume(folder).map { $0.free < 100_000_000 } ?? false }

    private static func volume(_ folder: URL) -> (id: String, free: Int64)? {
        guard let values = try? folder.resourceValues(forKeys: [.volumeURLKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let id = values.volume?.path else { return nil }
        // The second counts what macOS would clear to make room, and is 0 on some disks.
        return (id, max(Int64(values.volumeAvailableCapacity ?? 0), values.volumeAvailableCapacityForImportantUsage ?? 0))
    }

    /// Moves a file into a folder, as "name 2" when the name is taken. Never replaces anything. It goes under a hidden
    /// name first: on another disk a move is a copy, and half a video shouldn't show up there.
    public static func move(_ file: URL, into folder: URL) throws -> URL {
        let name = file.deletingPathExtension().lastPathComponent, ext = file.pathExtension
        let hidden = folder.appendingPathComponent(".haul-" + UUID().uuidString)
        do { try FileManager.default.moveItem(at: file, to: hidden) } catch {
            // The original is still there when the copy is what failed.
            if FileManager.default.fileExists(atPath: file.path) { try? FileManager.default.removeItem(at: hidden) }
            throw error
        }
        do {
            for number in 1...1000 {
                let place = folder.appendingPathComponent(name + (number == 1 ? "" : " \(number)")).appendingPathExtension(ext)
                do {
                    try FileManager.default.moveItem(at: hidden, to: place)
                    return place
                } catch CocoaError.fileWriteFileExists { continue }
            }
            throw CocoaError(.fileWriteFileExists)
        } catch {
            try? FileManager.default.moveItem(at: hidden, to: file)
            throw error
        }
    }
}
