import AppKit
import LedgeKit
import LedgelingsCore

// Ledgelings: a small pet that lives on the desktop and works along with Claude Code.
//
// Ledge has no surface for the desktop, so the add-on opens its own windows (Pet, Speech, Card). That needs AppKit on
// the main thread; the session with Ledge runs beside it. Connecting adds hooks to ~/.claude/settings.json
// (ClaudeHooks), which hand each event to this add-on's socket (HookServer). Nothing leaves the Mac.

/// Runs work that starts outside the session, on the main thread or a socket's, inside it: LedgeKit finds its session
/// through a task-local value, which only tasks started from the session's own tasks inherit.
private let (sessionJobs, sessionQueue) = AsyncStream<@Sendable () async -> Void>.makeStream()
func inSession(_ work: @escaping @Sendable () async -> Void) { sessionQueue.yield(work) }

@MainActor
enum Ledgelings {
    private static var server: HookServer?
    private static var socketPath: String?
    private static var problem: String?

    /// Claude Code's user settings, through a symlink if it's one, so a dotfiles link stays a link.
    private static var claudeSettings: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()
    }

    static func start() async {
        // One at a time, so an older save never lands after a newer one.
        Task { for await job in sessionJobs { await job() } }
        let saved = (try? await LedgeHost.value(Saved.self, forKey: "pets")) ?? Saved()
        do {
            let path = try await LedgeHost.dataFolder().appendingPathComponent("hooks.sock").path
            server = try HookServer(path: path) { data in
                await MainActor.run { if let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { Pet.shared.hear(event) } }
                return Data()
            }
            socketPath = path
        } catch {
            problem = "Ledge couldn't open its socket for Claude Code"
            AddOnSession.log("No socket: \(error)", level: .error)
        }
        Pet.shared.onChange = {
            let saved = Pet.shared.saved, page = settingsPage()
            NotchCard.show()
            inSession {
                AddOnSession.show(page)
                do { try await LedgeHost.set(saved, forKey: "pets") } catch { AddOnSession.log("Not saved: \(error)", level: .error) }
            }
        }
        refreshHooks()
        Pet.shared.start(saved, connected: ClaudeHooks.isConnected(try? Data(contentsOf: claudeSettings)))
    }

    static func stop() {
        server?.stop()
        server = nil
    }

    /// Taking the add-on away takes its hooks out of Claude Code's settings too.
    static func remove() -> Bool {
        if Pet.shared.connected { setConnected(false) }
        return !Pet.shared.connected
    }

    /// Someone who connected an earlier version gets the hooks this one listens to.
    private static func refreshHooks() {
        guard let old = try? Data(contentsOf: claudeSettings) else { return }
        do {
            if let new = try ClaudeHooks.refreshed(old, interrupt: claudeKnowsInterrupt) { try write(new, over: old) }
        } catch { AddOnSession.log("Hooks not refreshed: \(error)", level: .error) }
    }

    private static func write(_ new: Data, over old: Data?) throws {
        // Its own backup: the Agents add-on keeps one too.
        if let old { try old.write(to: claudeSettings.appendingPathExtension("ledgelings-backup"), options: .atomic) }
        try new.write(to: claudeSettings, options: .atomic)
    }

    private static var claudeKnowsInterrupt: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent(".local/bin/claude"), URL(fileURLWithPath: "/opt/homebrew/bin/claude"), URL(fileURLWithPath: "/usr/local/bin/claude")]
            .contains { ClaudeHooks.knowsInterrupt($0.resolvingSymlinksInPath().path) }
    }

    private static func setConnected(_ on: Bool) {
        let url = claudeSettings
        do {
            let old = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
            let new: Data
            if on {
                guard let socketPath else { return }
                new = try ClaudeHooks.connect(old, command: ClaudeHooks.command(socket: socketPath), interrupt: claudeKnowsInterrupt)
            } else {
                new = try ClaudeHooks.disconnect(old)
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(new, over: old)
            problem = nil
        } catch {
            problem = error is ClaudeHooks.Unreadable ? "Ledge can't read ~/.claude/settings.json" : "Ledge couldn't change ~/.claude/settings.json"
            AddOnSession.log("Couldn't \(on ? "connect" : "disconnect"): \(error)", level: .error)
        }
        Pet.shared.setConnected(ClaudeHooks.isConnected(try? Data(contentsOf: url)))
    }

    static func handle(_ event: SurfaceEvent) {
        if event.surface == Surface.notchPage { return NotchCard.handle(event) }
        guard event.surface == Surface.settingsPage else { return }
        let pet = Pet.shared
        switch (event.control, event.action) {
        case ("visible", .toggled(let on)): pet.setVisible(on)
        case ("sounds", .toggled(let on)): pet.setSounds(on)
        case ("quiet", .toggled(let on)): pet.setQuietInCalls(on)
        case ("reminder", .edited(let text)): pet.setReminder(text)
        case ("roaming", .picked(let id)): if let how = Roaming(rawValue: id) { pet.setRoaming(how) }
        case ("coat", .picked(let id)): if let coat = Int(id) { pet.setCoat(coat) }
        case ("scale", .picked(let size)): if let size = Int(size) { pet.setScale(size) }
        case ("name", .edited(let name)): pet.rename(name)
        case ("surprise", .pressed): pet.surprise()
        case ("undress", .pressed): pet.undress()
        case ("connect", .pressed): setConnected(true)
        case ("disconnect", .pressed): setConnected(false)
        case (let id, .toggled(let on)):
            if id.hasPrefix("says-"), let remark = Remark(rawValue: String(id.dropFirst(5))) { pet.setSays(remark, on) }
        case (let id, .pressed):
            if id.hasPrefix("pet-"), let other = Companion(rawValue: String(id.dropFirst(4))) { pet.choose(other) }
            if id.hasPrefix("wear-"), let one = Wearable(rawValue: String(id.dropFirst(5))) { pet.wear(one) }
        case (let id, .picked(let minutes)):
            if id.hasPrefix("nudge-"), let nudge = Nudge(rawValue: String(id.dropFirst(6))) { pet.setNudge(nudge, every: Int(minutes)) }
        default: break
        }
    }

    // MARK: Settings

    private static func settingsPage() -> SettingsPage {
        let pet = Pet.shared, wearing = pet.care.wearing.map(\.name)
        let breaks = Nudge.allCases.filter { pet.every($0) != nil }.map(\.title)
        let said = Remark.allCases.filter(pet.says).count
        var claude: [SettingsRow] = [
            pet.connected ? .button("disconnect", "Disconnect", detail: "Claude Code · Connected", destructive: true)
                : .button("connect", "Connect", detail: "Claude Code · Not connected"),
        ]
        if let problem { claude.append(.note("problem", problem)) }
        return SettingsPage([
            SettingsSection("pet", title: "Your Ledgeling",
                            footer: "Click it for its card, stroke it with the pointer, or pick it up and throw it. Drop files on it and they go on Ledge's shelf. It stays out of full-screen apps.", rows: [
                .toggle("visible", "On the desktop", isOn: pet.saved.visible),
                .page("pets", "Pet", detail: "\(pet.name) the \(pet.companion.kind.lowercased())", image: picture(pet.portrait(.sit)), sections: pets()),
                .textField("name", "Name", text: pet.care.name, placeholder: pet.companion.defaultName),
                .picker("coat", "Coat", options: pet.companion.coats.enumerated().map { .init(String($0.offset), $0.element.name) },
                        selected: String(pet.care.coat ?? 0)),
                .picker("scale", "Size", options: [.init("2", "Small"), .init("3", "Medium"), .init("4", "Large"), .init("5", "Extra large")],
                        selected: String(pet.saved.scale)),
                .page("wardrobe", "Wardrobe", detail: "\(pet.stars) stars · " + (wearing.isEmpty ? "wearing nothing" : wearing.joined(separator: " and ").lowercased()),
                      image: picture(pet.portrait(of: pet.companion, wearing: [Wearable.allCases.last { $0.stars <= pet.stars } ?? .bandana])), sections: wardrobe()),
            ]),
            SettingsSection("life", title: "With you", rows: [
                .picker("roaming", "Moving about", detail: "With Reduce Motion on it stays put.", options: Roaming.allCases.map { .init($0.rawValue, $0.title) },
                        selected: pet.roaming.rawValue),
                .page("breaks", "Breaks", detail: breaks.isEmpty ? "Off" : breaks.joined(separator: ", "), image: png(Companion.glass), sections: [
                    SettingsSection("breaks-list", footer: "It asks when it's time, and you click it to start. Leave it and it lets go. Five minutes away from the Mac counts as a break, and it waits while Claude needs you.",
                                    rows: Nudge.allCases.filter { $0 != .own }.map(nudgeRow)),
                    SettingsSection("breaks-own", title: "Your own", footer: "It says this as often as you choose, and stops once you click it.", rows: [
                        .textField("reminder", "Reminder", text: pet.reminder, placeholder: "Water the plants"), nudgeRow(.own),
                    ]),
                ]),
                .page("says", "What it tells you", detail: "\(said) of \(Remark.allCases.count) on" + (pet.quietInCalls ? " · quiet in calls" : ""), image: png(Companion.heart), sections: [
                    SettingsSection("says-list", footer: "In a bubble over its head, without a sound.", rows: Remark.allCases.map {
                        .toggle("says-\($0.rawValue)", $0.title, detail: $0.detail, isOn: pet.says($0))
                    }),
                    SettingsSection("says-quiet", rows: [
                        .toggle("quiet", "Quiet during calls", detail: "While the microphone is on it keeps its bubbles, sounds and Claude's steps to itself.", isOn: pet.quietInCalls),
                    ]),
                ]),
                .toggle("sounds", "Sounds", detail: "When Claude needs you, when Claude is done, and when you stroke it.", isOn: pet.hasSounds),
            ]),
            SettingsSection("claude", title: "Claude Code",
                            footer: "Connected, it gets its laptop out while Claude works, tells you when Claude needs you, and earns a star each time Claude finishes. Connecting adds hooks to ~/.claude/settings.json and keeps the rest of it. The file as it was is saved beside it as settings.json.ledgelings-backup. Nothing leaves this Mac.",
                            rows: claude),
        ], keywords: ["pet", "cat", "dog", "parrot", "fox", "panda", "desktop", "companion", "break", "stretch", "claude", "claude code"])
    }

    private static func pets() -> [SettingsSection] {
        let pet = Pet.shared
        return [SettingsSection("pets-list", footer: "One is out at a time. They share their stars.", rows: Companion.allCases.map { other in
            let out = other == pet.companion
            return .item("pet-\(other.rawValue)", pet.name(of: other), detail: out ? "\(other.kind) · out now" : other.kind, image: picture(pet.portrait(of: other)),
                         buttons: out ? [] : [.init("choose", "Let out")])
        })]
    }

    private static func wardrobe() -> [SettingsSection] {
        let pet = Pet.shared, open = Wearable.allCases.filter { $0.stars <= pet.stars }.count
        func section(_ id: String, _ title: String, _ place: Wearable.Place) -> SettingsSection {
            SettingsSection("wardrobe-\(id)", title: title, rows: Wearable.allCases.filter { $0.place == place }.map { one in
                let left = one.stars - pet.stars, on = pet.care.wearing.contains(one)
                return .item("wear-\(one.rawValue)", one.name, detail: left > 0 ? "\(left) stars to go" : on ? "Wearing" : "Yours",
                             image: picture(pet.portrait(of: pet.companion, wearing: [one]), toNeck: place != .head), buttons: left > 0 ? [] : [.init("wear", on ? "Take off" : "Wear")])
            })
        }
        return [
            SettingsSection("wardrobe-stars", footer: "Three stars for a meal or a game it wants, two for a stretch, and one for a stroke, another break, files carried and each turn Claude finishes. Up to \(StarDay.most) a day, and a few extra for days in a row. Wearing something doesn't spend them.", rows: [
                .figures("wardrobe-figures", [
                    .init("Stars", "\(pet.stars)"), .init("Today", "\(pet.earnedToday) of \(StarDay.most)"),
                    .init("Days in a row", "\(pet.daysInARow)"), .init("Open", "\(open) of \(Wearable.allCases.count)"),
                ]),
                .button("surprise", "Surprise me", detail: "Pick an outfit from what's open"),
                .button("undress", "Take it all off", detail: "Wear nothing"),
            ]),
            section("head", "Head", .head), section("face", "Face", .face), section("neck", "Neck", .neck),
        ]
    }

    static func detail(of nudge: Nudge) -> String {
        switch nudge {
        case .stretch: "Half a minute, together."
        case .eyes: "Twenty seconds looking far away."
        case .water: "A sip."
        case .own: "Off until you write one."
        }
    }

    private static func nudgeRow(_ nudge: Nudge) -> SettingsRow {
        let options = [SettingsRow.Option("off", "Off")] + [20, 30, 45, 60, 90, 120].map { SettingsRow.Option(String($0), often($0)) }
        return .picker("nudge-\(nudge.rawValue)", nudge == .own ? "How often" : nudge.title, detail: detail(of: nudge), options: options, selected: pet(nudge))
    }

    private static func often(_ minutes: Int) -> String {
        switch minutes { case 60: "Every hour"; case 120: "Every 2 hours"; default: "Every \(minutes) minutes" }
    }

    private static func pet(_ nudge: Nudge) -> String { Pet.shared.every(nudge).map(String.init) ?? "off" }

    static func png(_ sprite: Sprite) -> Data? {
        sprite.image(scale: 6).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    /// For a settings row. Kept, since the page is sent whole each time anything on it changes.
    private static var pictures: [Sprite: Data] = [:]
    static func picture(_ sprite: Sprite, toNeck: Bool = false) -> Data? {
        let head = sprite.head(toNeck: toNeck)
        if let made = pictures[head] { return made }
        if pictures.count > 200 { pictures = [:] }
        pictures[head] = head.image(scale: 2).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
        return pictures[head]
    }
}

var handlers = AddOnHandlers()
handlers.activate = { await Ledgelings.start() }
handlers.deactivate = { await Ledgelings.stop() }
handlers.prepareForRemoval = { await Ledgelings.remove() }
handlers.onVisibilityChange = { seen in await NotchCard.seen(seen.isVisible(Surface.notchPage)) }
handlers.onEvent = { event in await Ledgelings.handle(event) }
Task.detached { [handlers] in exit(await AddOnSession.run(id: "ledgelings", handlers: handlers)) }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
