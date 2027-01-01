import Foundation
import LedgeKit

/// What the program does for the model: the things only a program can.
public enum Effect: Equatable, Sendable {
    case paste, chooseFolder, copy(String)
    case lookUp(URL), stopLooking
    /// Stops the download that's running.
    case cancel(Download)
    /// Removes what a download left behind.
    case discard(Download)
    case open(URL), show(URL)
}

/// A video someone chose to save, from waiting to finished.
public struct Download: Codable, Equatable, Sendable {
    /// Also the name of its folder while it's unfinished, so trying again carries on from there.
    public let id: String
    public var video: Video
    public var choice: Choice
}

/// A download that ended without a file.
public struct Failure: Codable, Equatable, Sendable {
    var download: Download
    var problem: Problem
}

/// What's kept between runs.
public struct Saved: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var kind: Kind
        public var path: String
        var plays: Bool
        var date: Date
    }
    /// Nil is Downloads.
    public var folder: String?
    public var usesShelf = true
    public var recent: [File] = []
    /// Everything that isn't saved yet, for after Ledge quits. Nil from before this was kept.
    public internal(set) var unfinished: [Failure]?

    public init() {}
}

/// Everything the surfaces show.
public struct HaulModel: Sendable {
    static let limit = 20
    static let kept = 10

    /// What the page is on.
    enum Front: Equatable, Sendable {
        case home
        case looking(URL)
        case choosing(Video)
        /// A link that didn't lead to a video.
        case refused(Problem, URL)
        case item(String)
    }
    enum Ending: Sendable { case saved, failed }

    public var saved: Saved
    /// The yt-dlp and ffmpeg in use, or what Homebrew hasn't installed yet.
    public var tools: Result<Tools, Tools.Missing>
    /// The answer to the last click, until the next one.
    public var notice: String?
    private(set) var front = Front.home
    private(set) var current: Download?
    private(set) var headway = Headway()
    /// How far the current one is, in steps of 5%, so it isn't kept anew twice a second.
    private var reached: Int?
    private(set) var waiting: [Download] = []
    private(set) var failed: [Failure] = []
    /// How the last download ended, for the row beside the notch.
    private(set) var ending: Ending?

    public init(saved: Saved = Saved(), tools: Result<Tools, Tools.Missing>) {
        self.saved = saved
        self.tools = tools
        failed = saved.unfinished ?? []
    }

    /// What to keep now. A download that's running or waiting is kept as stopped: after a crash there's no later chance.
    public var toKeep: Saved {
        var all = saved
        all.unfinished = (current.map { [Failure(download: $0, problem: .stopped(reached))] } ?? [])
            + waiting.map { Failure(download: $0, problem: .stopped(0)) } + failed
        return all
    }

    /// The names of the unfinished downloads' folders.
    public var unfinished: Set<String> { Set((toKeep.unfinished ?? []).map(\.download.id)) }

    public var missing: Tools.Missing? { if case .failure(let missing) = tools { missing } else { nil } }

    public var folder: URL {
        saved.folder.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    // MARK: What the person did

    public mutating func handle(_ event: SurfaceEvent) -> Effect? {
        notice = nil
        switch (event.control, event.action) {
        case ("shelf", .toggled(let isOn)): saved.usesShelf = isOn
        case (_, .pressed): return pressed(event.control, item: event.item)
        default: break
        }
        return nil
    }

    private mutating func pressed(_ control: String, item: String?) -> Effect? {
        switch (control, front) {
        case ("paste", _): return .paste
        case ("install", _): return missing.map { .copy($0.command) }
        case ("folder", _): return .chooseFolder
        case ("downloads", _): saved.folder = nil
        case ("clear", _): saved.recent = []
        case ("update", _): return .copy("brew upgrade yt-dlp")
        case ("all", _):
            waiting = failed.filter(\.problem.canRetry).map(\.download) + waiting
            failed.removeAll(where: \.problem.canRetry)
        case ("last", _): return saved.recent.first.map { .open(URL(fileURLWithPath: $0.path)) }
        // Named after its download, so a late click can't stop the next one.
        case (_, _) where current.map({ control == "cancel-" + $0.id }) == true:
            defer { current = nil }
            return current.map { .cancel($0) }
        case ("items", .home): if let item { front = .item(item) }
        case ("stop", .looking):
            front = .home
            return .stopLooking
        case (PageScreen.backControl, .looking): break
        case (PageScreen.backControl, _): front = .home
        case ("again", .refused(_, let url)):
            front = .looking(url)
            return .lookUp(url)
        case ("choices", .choosing(let video)):
            guard let choice = video.choices.first(where: { $0.kind.rawValue == item }) else { return nil }
            guard waiting.count + failed.count < Self.limit else {
                notice = "The list is full"
                return nil
            }
            waiting.append(Download(id: UUID().uuidString, video: video, choice: choice))
            front = .home
        case (_, .item(let id)): return pressed(control, on: id)
        default: break
        }
        return nil
    }

    private mutating func pressed(_ control: String, on id: String) -> Effect? {
        if let file = saved.recent.first(where: { $0.id == id }) {
            let url = URL(fileURLWithPath: file.path)
            return control == "open" ? .open(url) : control == "finder" ? .show(url) : nil
        }
        let failure = failed.first { $0.download.id == id }?.download
        guard let download = failure ?? waiting.first(where: { $0.id == id }) else { return nil }
        switch control {
        case "again" where failure != nil:
            failed.removeAll { $0.download.id == id }
            waiting.insert(download, at: 0)
            front = .home
        case "remove":
            failed.removeAll { $0.download.id == id }
            waiting.removeAll { $0.id == id }
            front = .home
            return .discard(download)
        default: break
        }
        return nil
    }

    /// A link dropped on the notch, or pasted. Nil is a clipboard without one.
    public mutating func take(_ url: URL?) -> Effect? {
        guard missing == nil else { return nil }
        guard let url, Link.isWeb(url) else {
            notice = "No link on the clipboard"
            return nil
        }
        guard !Link.isYouTube(url) else {
            front = .refused(.youTube, url)
            return .stopLooking
        }
        front = .looking(url)
        return .lookUp(url)
    }

    // MARK: What came of it

    /// Ignored when the person has moved on.
    public mutating func found(_ result: Result<Video, Problem>, for url: URL) {
        guard front == .looking(url) else { return }
        switch result {
        case .success(let video): front = .choosing(video)
        case .failure(let problem): front = .refused(problem, url)
        }
    }

    /// The next download to start, when none is running.
    public mutating func next() -> Download? {
        guard current == nil, missing == nil, !waiting.isEmpty else { return nil }
        current = waiting.removeFirst()
        headway = Headway()
        reached = nil
        ending = nil
        return current
    }

    public mutating func got(_ now: Headway, for id: String) {
        guard current?.id == id else { return }
        headway = now
        if let fraction = now.fraction { reached = min(95, Int(fraction * 20) * 5) }
    }

    public mutating func finished(_ id: String, _ result: Result<(file: URL, plays: Bool), Problem>, now: Date) {
        guard let download = current, download.id == id else { return }
        current = nil
        switch result {
        case .success(let done):
            ending = .saved
            saved.recent.insert(.init(id: id, title: String(download.video.title.prefix(200)), kind: download.choice.kind, path: done.file.path,
                                      plays: done.plays, date: now), at: 0)
            saved.recent = Array(saved.recent.prefix(Self.kept))
        case .failure(let problem):
            ending = .failed
            failed.append(Failure(download: download, problem: problem))
        }
    }
}
