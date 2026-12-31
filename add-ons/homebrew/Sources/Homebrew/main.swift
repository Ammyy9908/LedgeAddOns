import Foundation
import HomebrewCore
import LedgeKit

// Homebrew: which of the person's tools have updates. Core reads brew's answers and draws; this program runs brew and
// keeps the clock. It upgrades formulae only when someone presses Update, and never installs or removes a package.

actor HomebrewAddOn {
    private var model = HomebrewModel()
    private var isSeen = false
    private var clock: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var upgrade: Task<Void, Never>?
    private var triedRepair = false
    private var isRefreshing = false
    /// A full check was asked for while the list was only being read again, or during an update.
    private var refreshNext = false

    func start() async {
        do {
            if let saved = try await LedgeHost.value(Saved.self, forKey: "homebrew") { model = HomebrewModel(saved: saved) }
        } catch { AddOnSession.log("Couldn't read the settings: \(error)", level: .error) }
        // Something may have been updated in a terminal since; the clock below decides about refreshing the list.
        check(refresh: false)
        show()
    }

    func stop() async {
        clock?.cancel()
        work?.cancel()
        upgrade?.cancel()
        await work?.value
        await upgrade?.value
    }

    func handle(_ event: SurfaceEvent) async {
        let before = model.saved
        switch model.handle(event) {
        case .check: check(refresh: true)
        case .copy(let command):
            do {
                try await LedgeHost.copy(command)
                model.notice = "Copied " + command
            } catch { model.notice = "Ledge didn't allow copying" }
        case .open(let url):
            do { try await LedgeHost.open(url) } catch { AddOnSession.log("Couldn't open brew.sh: \(error)", level: .error) }
        case .showPage:
            do { try await LedgeHost.showPage() } catch { AddOnSession.log("Couldn't open the page: \(error)", level: .error) }
        case .update(let target): update(target)
        case nil: break
        }
        await save(since: before)
        show()
    }

    func placed(_ change: ActivityPlacementChange) async {
        let before = model.saved
        model.placed(change)
        await save(since: before)
    }

    func visibility(_ visible: SurfaceVisibility) {
        let seen = visible.isVisible(Surface.widget) || visible.isVisible(Surface.notchPage)
        defer { isSeen = seen }
        // Someone who just updated in a terminal sees it on opening the notch.
        guard seen, !isSeen else { return }
        check(refresh: false)
        show()
    }

    /// Reads what's outdated, after `brew update` when `refresh` is set. One at a time, and never during an update,
    /// which reads it again when it ends.
    private func check(refresh: Bool) {
        guard model.updating == nil, !model.isChecking else {
            if refresh, !(model.isChecking && isRefreshing) { refreshNext = true }
            return
        }
        refreshNext = false
        isRefreshing = refresh
        model.brew = Brew.find()
        guard let brew = model.brew.map(Brew.init) else { return }
        // An update cut short last time. Tried once by itself, then whenever someone asks for a check.
        let unlinked = refresh || !triedRepair ? model.saved.linked : nil
        triedRepair = true
        model.started()
        work = Task {
            var failure: Failure?, report: Report?, broken: [String] = [], verdicts: [String: Verdict]?
            do {
                if let unlinked { broken = await brew.repair(unlinked) }
                if refresh { failure = try await brew.refresh() }
                let read = try await brew.report()
                if refresh, model.saved.security != nil { verdicts = await brew.scan(read.tools) }
                report = read
            } catch { failure = .unreadable }
            // Cancelled when the add-on is stopping: a brew cut short says nothing about Homebrew.
            guard !Task.isCancelled else { return }
            let before = model.saved
            if unlinked != nil {
                model.saved.linked = broken.isEmpty ? nil : broken
                if !broken.isEmpty, model.updating == nil { model.show(Trouble(broken: broken)) }
            }
            model.finished(report, failure: failure, refreshed: refresh, verdicts: verdicts, now: Date())
            if verdicts != nil {
                let alert = model.alert()
                if !alert.isEmpty { AddOnSession.show(activities: alert) }
            }
            // The security switch was turned on too late for this check to ask.
            let missedScan = refresh && failure == nil && verdicts == nil && model.saved.security != nil
            if refreshNext || missedScan { check(refresh: true) }
            await save(since: before)
            show()
        }
    }

    /// Updates what was asked for, once any check has ended.
    private func update(_ target: Target) {
        guard model.updating == nil, let brew = model.brew.map(Brew.init) else { return }
        let running = work
        model.startedUpdate(target)
        AddOnSession.show(activities: model.activities())
        upgrade = Task {
            await running?.value
            guard !Task.isCancelled else { return }
            let before = model.saved
            // Saved first: if this is killed halfway, the next start knows which commands to put back.
            let linked = brew.linked().union(before.linked ?? []).sorted()
            model.saved.linked = linked
            var report: Report?, trouble: Trouble?
            do {
                try await LedgeHost.set(model.saved, forKey: "homebrew")
                let result = try await brew.upgrade(target)
                let broken = await brew.repair(linked)
                report = try? await brew.report()
                guard !Task.isCancelled else { return }
                model.saved.linked = broken.isEmpty ? nil : broken
                trouble = Trouble(target, result, report: report, broken: broken)
            } catch {
                guard !Task.isCancelled else { return }
                AddOnSession.log("Couldn't start an update: \(error)", level: .error)
                model.saved.linked = before.linked
                report = before.report
                trouble = Trouble(target, notStarted: "Nothing was changed. Try again, or run brew upgrade in a terminal.")
            }
            model.finishedUpdate(report, trouble: trouble)
            await save(since: before)
            AddOnSession.show(activities: model.activities())
            if refreshNext { check(refresh: true) }
            show()
        }
    }

    private func save(since before: Saved) async {
        guard model.saved != before else { return }
        do { try await LedgeHost.set(model.saved, forKey: "homebrew") } catch {
            AddOnSession.log("Couldn't save the settings: \(error)", level: .error)
        }
    }

    private func show() {
        AddOnSession.show(model.settingsPage())
        AddOnSession.show(widgets: [model.widget()])
        AddOnSession.show(notchPage: model.page())
        schedule()
    }

    /// One wake-up at the next check. It runs with nothing on screen, by design: once a day or week, as chosen.
    private func schedule() {
        clock?.cancel()
        clock = nil
        guard let next = model.nextCheck(now: Date()) else { return }
        clock = Task {
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            check(refresh: true)
            show()
        }
    }
}

let homebrew = HomebrewAddOn()
var handlers = AddOnHandlers()
handlers.activate = { await homebrew.start() }
handlers.deactivate = { await homebrew.stop() }
handlers.onEvent = { await homebrew.handle($0) }
handlers.onActivityPlacement = { await homebrew.placed($0) }
handlers.onVisibilityChange = { await homebrew.visibility($0) }
exit(await AddOnSession.run(id: "homebrew", handlers: handlers))
