import Foundation
import Testing
@testable import HaulCore

// MARK: Links

@Test(arguments: ["https://www.youtube.com/watch?v=a", "https://YOUTU.BE/a", "https://m.youtube.com./shorts/a", "http://www.youtube-nocookie.com/embed/a",
                  "https://rr3---sn-x.googlevideo.com/videoplayback", "https://music.youtube.com/watch?v=a"])
func youTubeIsRefused(_ link: String) { #expect(Link.isYouTube(URL(string: link)!)) }

@Test(arguments: ["https://notyoutube.com/a", "https://youtube.com.example.org/a", "https://archive.org/details/youtube.com"])
func othersAreNot(_ link: String) { #expect(!Link.isYouTube(URL(string: link)!)) }

@Test func aLinkIsFoundInWhatWasPasted() {
    #expect(Link.find(in: " Look: https://archive.org/details/x \n")?.absoluteString == "https://archive.org/details/x")
    for text in [nil, "", "hello", "file:///etc/passwd", "ftp://a.org/b", "--exec", "https://"] { #expect(Link.find(in: text) == nil) }
}

// MARK: yt-dlp's answers

private func info(_ json: String) throws -> Info { try Info.read(Data(json.utf8)) }

@Test func sizesAddUpAndNonsenseIsLeftOut() throws {
    let two = try #require(try info(#"{"title":"T","ext":"mp4","requested_formats":[{"format_id":"v","height":1080,"filesize":900,"vcodec":"avc1"},{"format_id":"a","filesize_approx":100.5,"vcodec":"none"}]}"#).choice(.video))
    #expect(two.formats == ["v", "a"] && two.size == 1000 && two.height == 1080)
    let odd = try #require(try info(#"{"format_id":"7","ext":"webm","filesize_approx":-79319}"#).choice(.best))
    #expect(odd.size == nil && odd.subtitle == "WEBM")
}

@Test func audioSaysWhenItComesFromTheVideo() throws {
    #expect(try info(#"{"format_id":"a","ext":"m4a","vcodec":"none","height":1080}"#).choice(.audio)?.subtitle == "M4A")
    #expect(try info(#"{"format_id":"v","ext":"mp4","filesize":44000000}"#).choice(.audio)?.subtitle == "M4A, taken from the video (a 44 MB download)")
}

@Test func aChoiceHasItsOwnSizeNotTheFirstPicks() throws {
    let answer = try info(#"{"format_id":"6","ext":"webm","height":2250,"filesize":2964839055,"formats":[{"format_id":"source","ext":"webm","height":2250,"filesize":2964839055},{"format_id":"6","ext":"webm","height":1080,"vcodec":"vp9"}]}"#)
    #expect(answer.choice(.video)?.subtitle == "1080p · WEBM")
}

@Test func aSiteWithOnlySoundOffersNoVideo() throws {
    let answer = try info(#"{"format_id":"a","ext":"m4a","vcodec":"none"}"#)
    #expect(answer.choice(.video) == nil && answer.choice(.best) == nil && answer.choice(.audio) != nil)
}

@Test func whatIsNotOneFinishedVideoIsRefused() throws {
    #expect(throws: Problem.several) { try info(#"{"_type":"playlist","entries":[{"title":"a"},{"title":"b"}]}"#) }
    #expect(throws: Problem.noVideo) { try info(#"{"_type":"playlist","entries":[]}"#) }
    #expect(try info(#"{"_type":"playlist","entries":[{"title":"a"}]}"#).title == "a")
    #expect(throws: Problem.live) { try info(#"{"title":"a","is_live":true}"#) }
    #expect(throws: Problem.youTube) { try info(#"{"title":"a","webpage_url":"https://www.youtube.com/watch?v=a"}"#) }
    #expect(throws: Problem.unreadable([])) { try info("null") }
}

/// Word for word what yt-dlp 2026.12.12 printed.
@Test(arguments: [
    ("ERROR: Unsupported URL: https://example.com/", Problem.noVideo),
    ("ERROR: Unsupported URL: https://www.youtube.com/embed/aqz-KE-bpKQ", .youTube),
    ("ERROR: [vimeo] 1084537: The web client only works when logged-in. Use --cookies, --cookies-from-browser", .signIn),
    ("ERROR: [generic] drm: This video is DRM protected", .protected),
    ("ERROR: Postprocessing: WARNING: unable to obtain file audio codec with ffprobe", .silent),
    ("ERROR: [generic] deny: Unable to download webpage: HTTP Error 403: Forbidden (caused by <HTTPError 403: Forbidden>)", .refused),
    ("ERROR: [generic] many: Unable to download webpage: HTTP Error 429: Too Many Requests (caused by <HTTPError 429>)", .refused),
    ("ERROR: [media.ccc.de] x: Unable to download webpage: HTTP Error 404: Not Found (caused by <HTTPError 404: Not Found>)", .gone),
    ("ERROR: [generic] v: Unable to download webpage: Failed to resolve 'x.invalid' ([Errno 8] nodename nor servname provided)", .offline),
    ("ERROR: [PeerTube] 9: Unable to download webpage: Read timed out. (read timeout=15.0)", .offline),
    ("ERROR: [download] Got error: Failed to establish a new connection: [Errno 61] Connection refused. Giving up after 10 retries", .offline),
    ("ERROR: \r[download] Got error: HTTPConnection(host='a', port=1): Failed to establish a new connection: [Errno 61] Connection refused. Giving up after 10 retries", .offline),
    ("ERROR: \r[download] Got error: 12581888 bytes read, 18572700 more expected. Giving up after 10 retries", .offline),
    ("ERROR: unable to write data: [Errno 28] No space left on device", .full),
    ("WARNING: hm\nERROR: something new", .unreadable(["something new"])),
])
func errorsAreRecognised(_ said: String, _ problem: Problem) { #expect(Problem(said) == problem) }

// MARK: Progress

private func choice(_ formats: [String], _ sizes: [Int64?]) -> Choice { Choice(kind: .video, formats: formats, sizes: sizes, ext: "mp4") }

@Test func pictureAndSoundAreOnePercentageThatOnlyGoesUp() throws {
    let meter = Meter(choice(["v", "a"], [900, 100]))
    let lines = [#"haul-get v {"downloaded_bytes": 450, "total_bytes": 900}"#, #"haul-get v {"downloaded_bytes": 900, "total_bytes": 900}"#,
                 #"haul-get a {"downloaded_bytes": 0, "total_bytes": 100}"#, #"haul-get a {"downloaded_bytes": 50, "total_bytes": 100}"#]
    #expect(lines.map { ((meter.read($0)?.fraction ?? -1) * 100).rounded() } == [45, 90, 90, 95])
    #expect(meter.read("haul-finish Merger")?.isFinishing == true)
    #expect(meter.read("haul-finish MoveFiles") == nil)
    #expect(meter.read("[debug] anything") == nil)
}

@Test func piecesCountWhenTheSizeIsUnknown() {
    let meter = Meter(choice(["v"], [nil]))
    #expect(meter.read(#"haul-get v {"downloaded_bytes": 5, "total_bytes": null, "total_bytes_estimate": 9.5, "fragment_index": 1, "fragment_count": 4}"#)?.fraction == 0.25)
    #expect(meter.read(#"haul-get v {"downloaded_bytes": 5}"#)?.fraction == nil)
}

// MARK: Running programs and files

private func temporary() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("haul-tests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Test func linesArriveAsTheyComeAndBigAnswersDoNotHang() async throws {
    let seen = Lines()
    let result = try await Command.run("/bin/sh", ["-c", "echo one; echo two; echo no >&2; head -c 3000000 /dev/zero; exit 3"]) { seen.add($0) }
    #expect(result.status == 3 && result.errors == "no\n" && result.output.count == 3_000_008)
    #expect(seen.all == ["one", "two"])
}

@Test func cancellingStopsWhatTheProgramStarted() async throws {
    let folder = try temporary(), child = folder.appendingPathComponent("child")
    let task = Task { try await Command.run("/bin/sh", ["-c", "sleep 60 & echo $! > '\(child.path)'; wait"]) }
    var pid: pid_t = 0
    for _ in 0..<100 where pid == 0 {
        try await Task.sleep(for: .milliseconds(30))
        pid = (try? String(contentsOf: child, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }
    #expect(pid > 0)
    task.cancel()
    #expect(try await task.value.status == -1)
    for _ in 0..<50 where kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(kill(pid, 0) != 0)
}

@Test func aProgramThatIgnoresBeingAskedIsKilled() async throws {
    let started = Date()
    let task = Task { try await Command.run("/bin/sh", ["-c", "trap '' TERM; while :; do sleep 0.1; done"]) }
    try await Task.sleep(for: .milliseconds(300))
    task.cancel()
    _ = try await task.value
    #expect(Date().timeIntervalSince(started) < 5)
}

@Test func nothingInDownloadsIsReplaced() throws {
    let from = try temporary(), to = try temporary()
    for (number, name) in ["A film.mp4", "A film 2.mp4", "A film 3.mp4"].enumerated() {
        let file = from.appendingPathComponent("A film.mp4")
        try Data("\(number)".utf8).write(to: file)
        #expect(try Files.move(file, into: to).lastPathComponent == name)
    }
    #expect(try String(contentsOf: to.appendingPathComponent("A film.mp4"), encoding: .utf8) == "0")
}

@Test func missingToolsAreNamed() throws {
    let folder = try temporary(), tool = folder.appendingPathComponent("ffmpeg")
    #expect(Tools.find(in: [folder.path]) == .failure(.init(names: ["yt-dlp", "ffmpeg"])))
    try Data().write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    guard case .failure(let missing) = Tools.find(in: [folder.path]) else { Issue.record("found"); return }
    #expect(missing.command == "brew install yt-dlp")
}

@Test func aDownloadThatWillNotFitDoesNotStart() throws {
    let job = try temporary().appendingPathComponent("job"), folder = try temporary()
    #expect(Files.obstacle(to: choice(["v"], [1000]), job: job, folder: folder) == nil)
    #expect(Files.obstacle(to: choice(["v"], [Int64(1e15)]), job: job, folder: folder) == .full)
    #expect(Files.obstacle(to: choice(["v"], [nil]), job: job, folder: folder) == nil)
    #expect(Files.obstacle(to: choice(["v"], [nil]), job: job, folder: folder.appendingPathComponent("gone")) == .cannotSave)
}

/// Stands in for yt-dlp: notes that it ran.
@Test func ytdlpNeverRunsForYouTube() async throws {
    let folder = try temporary(), tool = folder.appendingPathComponent("yt-dlp"), ran = folder.appendingPathComponent("ran")
    try Data("#!/bin/sh\ntouch '\(ran.path)'\n".utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    let downloader = Downloader(tools: Tools(ytdlp: tool.path, ffmpeg: "/usr/bin/true")), url = URL(string: "https://youtu.be/a")!
    await #expect(throws: Problem.youTube) { try await downloader.lookUp(url) }
    await #expect(throws: Problem.youTube) { try await downloader.download(url, choice(["v"], [nil]), into: folder) { _ in } }
    #expect(!FileManager.default.fileExists(atPath: ran.path))
}

private let live = (ProcessInfo.processInfo.environment["HAUL_LIVE"] ?? "").split(separator: " ").compactMap { URL(string: String($0)) }

/// The real yt-dlp, only when asked: HAUL_LIVE="<links to freely licensed videos>" swift test
@Test(.enabled(if: !live.isEmpty), arguments: live)
func realDownloads(_ url: URL) async throws {
    let downloader = Downloader(tools: try Tools.find().get()), folder = try temporary()
    defer { try? FileManager.default.removeItem(at: folder) }
    let video = try await downloader.lookUp(url)
    for choice in video.choices {
        print("LIVE", video.title, choice.kind.title, "|", choice.subtitle, choice.formats)
        let seen = Lines(), job = folder.appendingPathComponent(choice.kind.rawValue)
        let file = try await downloader.download(url, choice, into: job) { seen.add($0.isFinishing ? "finishing" : "\($0.fraction ?? -1)") }
        let steps = seen.all.compactMap(Double.init)
        print("LIVE  ->", file.lastPathComponent, "plays:", await Downloader.plays(file), "steps:", steps.count, "last:", steps.last ?? -1)
        #expect(steps == steps.sorted() && !steps.isEmpty)
    }
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func add(_ line: String) { lock.withLock { lines.append(line) } }
}
