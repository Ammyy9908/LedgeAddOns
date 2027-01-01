import Foundation

/// What to save from a link.
public enum Kind: String, Codable, Sendable, CaseIterable {
    case video, best, audio

    /// yt-dlp lists some sites' playlist files as if they were videos.
    private static let real = "[ext!=mpd][ext!=m3u8]"

    /// How yt-dlp picks. Its own `mp4` preset can pick a file that isn't a video, or one macOS can't play.
    var arguments: [String] {
        switch self {
        case .video:
            let small = "[height<=?1080]\(Self.real)"
            return ["-f", "bv*[ext=mp4]\(small)+ba[ext=m4a]/b[ext=mp4]\(small)/bv*\(small)+ba\(Self.real)/b\(small)/b\(Self.real)",
                    "-S", "vcodec:h264,lang,quality,res,fps,hdr:12,acodec:aac", "--merge-output-format", "mp4/mkv"]
        case .best:
            return ["-f", "bv*\(Self.real)+ba\(Self.real)/b\(Self.real)", "--merge-output-format", "mp4/mkv"]
        case .audio:
            // Out of a whole video when there's no sound alone; a small one will do.
            let small = "[height<=?720]\(Self.real)"
            return ["-f", "ba[ext=m4a]/ba\(Self.real)/b[ext=mp4]\(small)/b\(small)/b\(Self.real)", "-x", "--audio-format", "m4a"]
        }
    }
}

/// One way to save a video, as the site has it.
public struct Choice: Codable, Equatable, Sendable {
    public var kind: Kind
    /// yt-dlp's names for what it downloads, in order: the picture then the sound, or both in one.
    var formats: [String]
    /// Each one's size, or nil when the site didn't say.
    var sizes: [Int64?]
    var height: Int?
    var ext: String
    /// Audio that comes out of a whole video, because the site has no sound of its own.
    var isFromVideo = false

    /// The download's size, when all of it is known.
    var size: Int64? {
        let known = sizes.compactMap { $0 }
        return known.count == sizes.count && !known.isEmpty ? known.reduce(0, +) : nil
    }
}

public struct Video: Codable, Equatable, Sendable {
    public var url: URL
    public var title: String
    var seconds: Double?
    public var choices: [Choice]
}

/// yt-dlp's `-J`, as much of it as is used here.
struct Info: Decodable {
    struct Format: Decodable {
        var format_id: String
        var ext: String?
        var height: Int?
        var vcodec: String?
        var filesize: Double?
        var filesize_approx: Double?

        /// yt-dlp guesses some sizes, a few of them negative.
        var size: Int64? { [filesize, filesize_approx].compactMap { $0 }.first { $0 > 0 && $0 < 1e15 }.map { Int64($0) } }
    }
    var _type: String?
    var title: String?
    var duration: Double?
    var is_live: Bool?
    var live_status: String?
    var webpage_url: String?
    var entries: [Info?]?
    var format_id: String?
    var ext: String?
    var height: Int?
    var vcodec: String?
    var filesize: Double?
    var filesize_approx: Double?
    var requested_formats: [Format]?
    var formats: [Format]?

    /// The one video the link is about.
    static func read(_ data: Data) throws -> Info {
        guard let info = try? JSONDecoder().decode(Info.self, from: data) else { throw Problem.unreadable([]) }
        guard info._type == "playlist" else { return try info.checked() }
        let entries = (info.entries ?? []).compactMap { $0 }
        guard let first = entries.first else { throw Problem.noVideo }
        guard entries.count == 1 else { throw Problem.several }
        return try first.checked()
    }

    private func checked() throws -> Info {
        // A short link can lead to YouTube.
        if let page = webpage_url.flatMap({ URL(string: $0) }), Link.isYouTube(page) { throw Problem.youTube }
        if is_live == true || live_status == "is_upcoming" { throw Problem.live }
        return self
    }

    func choice(_ kind: Kind) -> Choice? {
        // The format's own entry first: read back from a file, the answer keeps the size and height of the first pick.
        let formats = requested_formats ?? format_id.map { id in
            [self.formats?.last { $0.format_id == id }
                ?? Format(format_id: id, ext: ext, height: height, vcodec: vcodec, filesize: filesize, filesize_approx: filesize_approx)]
        } ?? []
        // A site with only sound has no video to offer.
        guard kind == .audio || !formats.allSatisfy({ $0.vcodec == "none" }) else { return nil }
        guard !formats.isEmpty else { return nil }
        return Choice(kind: kind, formats: formats.map(\.format_id), sizes: formats.map(\.size), height: kind == .audio ? nil : formats.compactMap(\.height).max(),
                      ext: kind == .audio ? "m4a" : (formats.count == 1 ? formats[0].ext : ext) ?? "", isFromVideo: kind == .audio && formats[0].vcodec != "none")
    }
}

/// Why there's no file.
public enum Problem: Error, Codable, Equatable, Sendable {
    case notALink, youTube, noVideo, silent, several, live, signIn, protected, refused, gone, offline, full, cannotSave
    /// Ledge quit before it was done, this many percent in when that's known.
    case stopped(Int?)
    /// What yt-dlp printed.
    case unreadable([String])

    /// Reads yt-dlp's errors. It has no codes for them, only words.
    init(_ errors: String) {
        // Some start "ERROR: " and then a carriage return, which would end the line.
        let lines = errors.replacingOccurrences(of: "\r", with: "").split(whereSeparator: \.isNewline).map(String.init).filter { $0.hasPrefix("ERROR:") }
        let text = lines.joined(separator: "\n").lowercased()
        func says(_ words: String...) -> Bool { words.contains(where: text.contains) }
        self = if says("no space left on device") { .full }
            else if says("drm protected") { .protected }
            else if says("logged-in", "log in", "login required", "sign in", "--cookies", "private video", "members-only", "registered users", "age-restricted", "confirm your age") { .signIn }
            else if lines.contains(where: { line in
                line.contains("Unsupported URL: ") && (line.components(separatedBy: "Unsupported URL: ").last.flatMap { URL(string: $0) }).map(Link.isYouTube) == true
            }) { .youTube }
            else if says("unsupported url", "no video formats found", "no video could be found", "there's no video") { .noVideo }
            else if says("unable to obtain file audio codec") { .silent }
            else if says("http error 404", "http error 410") { .gone }
            else if says("http error 403", "http error 429") { .refused }
            else if says("failed to resolve", "timed out", "connection refused", "network is unreachable", "failed to establish", "connection reset", "not connected", "more expected") { .offline }
            else { .unreadable(lines.suffix(3).map { String($0.dropFirst(7).prefix(300)) }) }
    }
}
