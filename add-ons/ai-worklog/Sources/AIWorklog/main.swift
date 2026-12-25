import Foundation
import LedgeKit
import AIWorklogCore

// AI Worklog: hours, cost and work done with Claude Code and Codex, added up by day from the sessions they keep on this
// Mac. Core reads and draws; this program holds the files, git and the clock. It never uses the network.

actor WorklogAddOn {
    private var model = WorklogModel()
    private var file: URL?
    private var isSeen = false
    /// Git is asked once an hour at most, or by hand: it starts a process or more for every folder.
    private var commitsAt: Date?
    /// Asked to read while already reading, so once more after.
    private var readsAgain = false
    private var clock: Task<Void, Never>?
    private var reading: Task<Void, Never>?

    func start() async {
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "worklog") { model.saved = saved }
            let file = try await LedgeHost.dataFolder().appendingPathComponent("ledger.json")
            if FileManager.default.fileExists(atPath: file.path) {
                do { model.ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: file)) } catch {
                    // Days Claude Code has since deleted are only in here, so put it aside rather than write over it.
                    AddOnSession.log("Couldn't read the saved counts", level: .error)
                    let aside = file.deletingLastPathComponent().appendingPathComponent("ledger-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                    try FileManager.default.moveItem(at: file, to: aside)
                }
            }
            self.file = file
        } catch { model.problem = "Couldn't open the saved counts. They won't be saved this time." }
        read()
        show()
    }

    func stop() {
        clock?.cancel()
        reading?.cancel()
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        model.problem = nil
        if model.handle(event) {
            commitsAt = nil
            read()
        }
        await save(since: before)
        show()
    }

    func visibility(_ visible: SurfaceVisibility) {
        isSeen = visible.isVisible(Surface.widget) || visible.isVisible(Surface.notchPage)
        schedule()
    }

    /// Counts what's new, away from the actor so the page stays quick through a long first read.
    private func read() {
        guard !model.isReading else { return readsAgain = true }
        readsAgain = false
        model.isReading = true
        let ledger = model.ledger, countsCommits = model.saved.countsCommits && (commitsAt ?? .distantPast).timeIntervalSinceNow < -3600
        if countsCommits { commitsAt = Date() }
        reading = Task {
            let new = await Task.detached(priority: .utility) {
                var ledger = ledger
                let home = FileManager.default.homeDirectoryForCurrentUser
                ledger.read(claude: [home.appendingPathComponent(".claude/projects")],
                            codex: [home.appendingPathComponent(".codex/sessions"), home.appendingPathComponent(".codex/archived_sessions")])
                if countsCommits { ledger.addCommits(Git.commits(in: ledger.knownFolders)) }
                return ledger
            }.value
            guard !Task.isCancelled else { return }
            model.isReading = false
            model.readAt = Date()
            if new != model.ledger {
                model.ledger = new
                if let file {
                    do { try JSONEncoder().encode(new).write(to: file, options: .atomic) } catch { model.problem = "Couldn't save the counts." }
                }
            }
            await tell()
            if readsAgain { read() }
            show()
        }
    }

    private func tell() async {
        let before = model.saved
        // One at a time: a new badge waits for the next read when the day's summary is due.
        if let line = model.tell(now: Date()) {
            await save(since: before)
            do { try await LedgeHost.notify(title: line.title, message: line.message, symbol: "list.bullet.clipboard") }
            catch { AddOnSession.log("Couldn't show a message in the notch", level: .error) }
            return
        }
        if let news = model.newBadges(now: Date()) {
            do {
                // Not shown, such as under a full-screen app: it comes again at the next read.
                if try await LedgeHost.celebrate(title: news.title, message: news.message, picture: news.picture, tint: news.tint,
                                                 button: (control: "badges", title: "See badges")) { model.shown(news) }
            } catch {
                AddOnSession.log("Couldn't show a badge in the notch", level: .error)
                model.shown(news)
            }
        }
        await save(since: before)
    }

    private func save(since before: Saved) async {
        guard model.saved != before else { return }
        do { try await LedgeHost.set(model.saved, forKey: "worklog") } catch { model.problem = "Couldn't save your settings." }
    }

    private func show() {
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(notchPage: model.page())
        schedule()
    }

    /// One wake-up at the next read: every 5 minutes while someone looks, else every 15, so a new badge isn't old news.
    /// Only what's new in the sessions is read. Sooner for the day's summary.
    private func schedule() {
        clock?.cancel()
        clock = nil
        guard !model.isReading else { return }
        let now = Date()
        let due = (model.readAt ?? now).addingTimeInterval(isSeen ? 300 : 900)
        let next = min(due, model.nextTell(now: now) ?? due)
        clock = Task {
            // Wall time, so a Mac waking from sleep catches up.
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)), clock: .continuous)
            guard !Task.isCancelled else { return }
            read()
            show()
        }
    }
}

let worklog = WorklogAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await worklog.start() }
handlers.deactivate = { await worklog.stop() }
handlers.onEvent = { await worklog.handle($0) }
handlers.onVisibilityChange = { await worklog.visibility($0) }
exit(await AddOnSession.run(id: "ai-worklog", handlers: handlers))
