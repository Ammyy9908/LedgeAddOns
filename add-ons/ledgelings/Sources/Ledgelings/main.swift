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
            inSession {
                AddOnSession.show(page)
                do { try await LedgeHost.set(saved, forKey: "pets") } catch { AddOnSession.log("Not saved: \(error)", level: .error) }
            }
        }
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

    private static func setConnected(_ on: Bool) {
        let url = claudeSettings
        do {
            let old = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
            let new: Data
            if on {
                guard let socketPath else { return }
                new = try ClaudeHooks.connect(old, command: ClaudeHooks.command(socket: socketPath))
            } else {
                new = try ClaudeHooks.disconnect(old)
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Its own backup: the Agents add-on keeps one too.
            if let old { try old.write(to: url.appendingPathExtension("ledgelings-backup"), options: .atomic) }
            try new.write(to: url, options: .atomic)
            problem = nil
        } catch {
            problem = error is ClaudeHooks.Unreadable ? "Ledge can't read ~/.claude/settings.json" : "Ledge couldn't change ~/.claude/settings.json"
            AddOnSession.log("Couldn't \(on ? "connect" : "disconnect"): \(error)", level: .error)
        }
        Pet.shared.setConnected(ClaudeHooks.isConnected(try? Data(contentsOf: url)))
    }

    static func handle(_ event: SurfaceEvent) {
        guard event.surface == Surface.settingsPage else { return }
        let pet = Pet.shared
        switch (event.control, event.action) {
        case ("visible", .toggled(let on)): pet.setVisible(on)
        case ("roams", .toggled(let on)): pet.setRoams(on)
        case ("sounds", .toggled(let on)): pet.setSounds(on)
        case ("companion", .picked(let id)): if let companion = Companion(rawValue: id) { pet.choose(companion) }
        case ("scale", .picked(let size)): if let size = Int(size) { pet.setScale(size) }
        case ("name", .edited(let name)): pet.rename(name)
        case ("connect", .pressed): setConnected(true)
        case ("disconnect", .pressed): setConnected(false)
        default: break
        }
    }

    private static func settingsPage() -> SettingsPage {
        let pet = Pet.shared
        var claude: [SettingsRow] = [
            pet.connected ? .button("disconnect", "Disconnect", detail: "Claude Code · Connected", destructive: true)
                : .button("connect", "Connect", detail: "Claude Code · Not connected"),
        ]
        if let problem { claude.append(.note("problem", problem)) }
        return SettingsPage([
            SettingsSection("pet", title: "Your Ledgeling",
                            footer: "Click it for its card, drag it anywhere, or stroke it with the pointer. It stays out of full-screen apps.", rows: [
                .toggle("visible", "On the desktop", isOn: pet.saved.visible),
                .picker("companion", "Companion", options: Companion.allCases.map { .init($0.rawValue, $0.kind) }, selected: pet.companion.rawValue),
                .textField("name", "Name", text: pet.care.name, placeholder: pet.companion.defaultName),
                .picker("scale", "Size", options: [.init("2", "Small"), .init("3", "Medium"), .init("4", "Large"), .init("5", "Extra large")],
                        selected: String(pet.saved.scale)),
                .toggle("roams", "Walks around", detail: "Off, it stays where you put it. It also stays put with Reduce Motion on.", isOn: pet.saved.roams),
                .toggle("sounds", "Sounds", detail: "When Claude needs you, when Claude is done, and when you stroke it.", isOn: pet.hasSounds),
            ]),
            SettingsSection("claude", title: "Claude Code",
                            footer: "Connected, it gets its laptop out while Claude works, tells you when Claude needs you, and earns a star each time Claude finishes. Connecting adds hooks to ~/.claude/settings.json and keeps the rest of it. The file as it was is saved beside it as settings.json.ledgelings-backup. Nothing leaves this Mac.",
                            rows: claude),
        ], keywords: ["pet", "cat", "dog", "parrot", "desktop", "companion", "claude", "claude code"])
    }
}

var handlers = AddOnHandlers()
handlers.activate = { await Ledgelings.start() }
handlers.deactivate = { await Ledgelings.stop() }
handlers.prepareForRemoval = { await Ledgelings.remove() }
handlers.onEvent = { event in await Ledgelings.handle(event) }
Task.detached { [handlers] in exit(await AddOnSession.run(id: "ledgelings", handlers: handlers)) }
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
