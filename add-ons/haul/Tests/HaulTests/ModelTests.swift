import Foundation
import LedgeKit
import Testing
@testable import HaulCore

private let link = URL(string: "https://video.example.org/w/1")!
private let film = Choice(kind: .video, formats: ["v"], sizes: [44_000_000], height: 1080, ext: "mp4")
private let video = Video(url: link, title: String(repeating: "A long title ", count: 20), seconds: 231, choices: [film])
private let file = URL(fileURLWithPath: "/tmp/A.mp4")
private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func press(_ control: String, _ item: String? = nil, on surface: String = Surface.notchPage) -> SurfaceEvent {
    SurfaceEvent(surface: surface, control: control, action: .pressed, item: item)
}

private func model(_ missing: [String] = []) -> HaulModel {
    HaulModel(tools: missing.isEmpty ? .success(Tools(ytdlp: "/opt/homebrew/bin/yt-dlp", ffmpeg: "/opt/homebrew/bin/ffmpeg")) : .failure(.init(names: missing)))
}

private extension HaulModel {
    /// Chooses Video for the link, as a person would, and gives what starts downloading.
    @discardableResult mutating func add() -> Download? {
        _ = take(link)
        found(.success(video), for: link)
        _ = handle(press("choices", "video"))
        return next()
    }
}

@Test func aLinkBecomesAFile() throws {
    var model = model()
    #expect(model.handle(press("paste")) == .paste)
    #expect(model.take(link) == .lookUp(link))
    model.found(.success(video), for: link)
    _ = model.handle(press("choices", "video"))
    let started = model.next(), download = try #require(started)
    #expect(model.front == .home && model.next() == nil)
    model.got(Headway(fraction: 0.42, speed: 3_100_000, left: 8), for: download.id)
    #expect(model.activities().first?.text == "42%")
    model.finished(download.id, .success((file, true)), now: now)
    #expect(model.activities().first?.progress == .done)
    _ = model.handle(press("items", download.id))
    #expect(model.handle(press("open")) == .open(file) && model.handle(press("finder")) == .show(file))
    #expect(model.handle(press("last", on: Surface.widget)) == .open(file))
}

@Test func theRestWaitTheirTurn() throws {
    var model = model()
    let started = model.add(), first = try #require(started)
    #expect(model.add() == nil && model.add() == nil)
    #expect(model.waiting.count == 2)
    let second = model.waiting[0]
    model.finished(first.id, .failure(.offline), now: now)
    #expect(model.next() == second && model.failed.map(\.download) == [first])
    // A click meant for the one that just ended doesn't stop the next.
    #expect(model.handle(press("cancel-" + first.id)) == nil && model.current == second)
    #expect(model.handle(press("cancel-" + second.id)) == .cancel(second))
    #expect(model.next()?.id != nil && model.waiting.isEmpty)
}

@Test func theListHasALimit() {
    var model = model()
    for _ in 0..<30 { model.add() }
    #expect(model.waiting.count == HaulModel.limit && model.notice == "The list is full")
}

@Test func tryingAgainKeepsTheSameFolderAndGoesFirst() throws {
    var model = model()
    let started = model.add(), first = try #require(started)
    model.add()
    model.finished(first.id, .failure(.offline), now: now)
    _ = model.handle(press("items", first.id))
    _ = model.handle(press("again"))
    #expect(model.failed.isEmpty && model.next() == first)
}

@Test func removingClearsWhatWasDownloaded() throws {
    var model = model()
    let started = model.add(), first = try #require(started)
    model.add()
    let second = model.waiting[0]
    model.finished(first.id, .failure(.protected), now: now)
    for download in [first, second] {
        _ = model.handle(press("items", download.id))
        #expect(model.handle(press("remove")) == .discard(download))
    }
    #expect(model.isHomeEmpty)
}

@Test func onlyTheLastTenAreKept() throws {
    var model = model()
    for number in 0..<12 {
        let started = model.add(), download = try #require(started)
        model.finished(download.id, .success((URL(fileURLWithPath: "/tmp/\(number).mp4"), true)), now: now)
    }
    #expect(model.saved.recent.map(\.path) == (2..<12).reversed().map { "/tmp/\($0).mp4" })
    let copy = try JSONDecoder().decode(Saved.self, from: JSONEncoder().encode(model.saved))
    #expect(copy == model.saved)
    _ = model.handle(press("clear"))
    #expect(model.saved.recent.isEmpty)
}

@Test func settingsChangeWhereFilesGo() {
    var model = model()
    #expect(model.folder.lastPathComponent == "Downloads")
    #expect(model.handle(press("folder", on: Surface.settingsPage)) == .chooseFolder)
    model.saved.folder = "/Volumes/Films"
    #expect(model.folder.path == "/Volumes/Films")
    _ = model.handle(press("downloads", on: Surface.settingsPage))
    _ = model.handle(SurfaceEvent(surface: Surface.settingsPage, control: "shelf", action: .toggled(false)))
    #expect(model.saved.folder == nil && !model.saved.usesShelf)
}

@Test func youTubeIsRefusedWithoutLookingItUp() {
    var model = model()
    let url = URL(string: "https://youtu.be/a")!
    #expect(model.take(url) == .stopLooking)
    #expect(model.front == .refused(.youTube, url))
}

@Test func whatArrivesAfterCancellingIsIgnored() throws {
    var model = model()
    _ = model.take(link)
    #expect(model.handle(press("stop")) == .stopLooking)
    model.found(.success(video), for: link)
    #expect(model.front == .home)
    let started = model.add(), download = try #require(started)
    _ = model.handle(press("cancel-" + download.id))
    model.got(Headway(fraction: 0.5), for: download.id)
    model.finished(download.id, .success((file, true)), now: now)
    #expect(model.isHomeEmpty && model.activities().isEmpty)
}

@Test func nothingStartsWithoutTheTools() {
    var model = model(["yt-dlp"])
    #expect(model.take(link) == nil && model.next() == nil)
    #expect(model.handle(press("install")) == .copy("brew install yt-dlp"))
}

@Test func quittingKeepsWhatWasNotDone() throws {
    var before = model()
    let first = try #require({ before.add() }()), third = try #require({ before.add(); before.add(); return before.waiting.last }())
    before.finished(first.id, .failure(.signIn), now: now)
    let running = try #require({ before.next() }())
    before.got(Headway(fraction: 0.638), for: running.id)
    before.got(Headway(isFinishing: true), for: running.id)

    var after = HaulModel(saved: try JSONDecoder().decode(Saved.self, from: JSONEncoder().encode(before.toKeep)), tools: before.tools)
    #expect(after.failed.map(\.problem) == [.stopped(60), .stopped(0), .signIn])
    #expect(after.unfinished == [first.id, running.id, third.id])
    // Nothing starts by itself.
    #expect(after.next() == nil && after.activities().isEmpty)
    _ = after.handle(press("all"))
    #expect(after.next() == running && after.waiting == [third] && after.failed.map(\.problem) == [.signIn])
}

@Test func settingsFromBeforeTheListWasKeptStillRead() throws {
    let old = try JSONDecoder().decode(Saved.self, from: Data(#"{"usesShelf":false,"recent":[]}"#.utf8))
    #expect(!old.usesShelf && HaulModel(saved: old, tools: model().tools).isHomeEmpty)
}

@Test func anOldYtdlpOffersItsUpdate() throws {
    var tools = Tools(ytdlp: "/a", ffmpeg: "/b")
    tools.released = Tools.released("/opt/homebrew/Cellar/yt-dlp/2026.1.2_1/bin/yt-dlp")
    #expect(tools.isOld(Date(timeIntervalSince1970: 1_798_000_000)) && !tools.isOld(Date(timeIntervalSince1970: 1_767_500_000)))
    #expect(Tools.released("/usr/local/bin/yt-dlp") == nil)
    var model = HaulModel(tools: .success(tools))
    _ = model.take(link)
    model.found(.failure(.unreadable(["x"])), for: link)
    #expect(String(describing: model.page()).contains("Copy update command"))
    #expect(model.handle(press("update")) == .copy("brew upgrade yt-dlp"))
}

/// Ledge refuses a surface over its limits, and then shows nothing.
@Test func ledgeTakesEverySurface() throws {
    let problems: [Problem] = [.youTube, .noVideo, .silent, .several, .live, .signIn, .protected, .refused, .gone, .offline, .full, .cannotSave, .notALink, .stopped(nil), .stopped(0), .stopped(60),
                               .unreadable([String(repeating: "x", count: 300), "b", "c"])]
    var models = [model(), model(["yt-dlp", "ffmpeg"])]
    func at(_ steps: (inout HaulModel) -> Void) { var new = model(); steps(&new); models.append(new) }
    at { _ = $0.take(link) }
    at { _ = $0.take(link); $0.found(.success(video), for: link) }
    for problem in problems { at { _ = $0.take(link); $0.found(.failure(problem), for: link) } }
    for now in [Headway(), Headway(fraction: 0), Headway(fraction: 1, speed: .infinity, left: .nan), Headway(isFinishing: true)] {
        at { let download = $0.add(); $0.got(now, for: download!.id) }
    }
    // Everything at once: one running, a full list, failures and ten saved.
    at { model in
        for number in 0..<10 { model.finished(model.add()!.id, .success((URL(fileURLWithPath: "/tmp/\(number).webm"), false)), now: now) }
        for problem in problems.prefix(5) { model.finished(model.add()!.id, .failure(problem), now: now) }
        for _ in 0..<20 { model.add() }
        let ids = model.waiting.prefix(1).map(\.id) + model.failed.map(\.download.id) + model.saved.recent.prefix(1).map(\.id)
        for id in ids { var open = model; _ = open.handle(press("items", id)); #expect(open.page().screen.id != "home"); models.append(open) }
    }
    for model in models {
        try model.page().validate()
        try model.widget().validate()
        try model.settingsPage().validate()
        try LiveActivity.validate(model.activities())
    }
    try AddOnShortcut.validate([HaulModel.shortcut])
}
