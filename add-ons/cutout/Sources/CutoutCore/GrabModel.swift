import LedgeKit

public enum Folder: String, Codable, CaseIterable, Sendable {
    case desktop, downloads, pictures
    var title: String { rawValue.capitalized }
}

public struct Saved: Codable, Equatable, Sendable {
    public var copies = true, saves = false
    public var folder = Folder.desktop
    /// Backdrops kept to use again, newest last.
    public var looks: [Backdrop] = []
    public init() {}

    /// Settings from before looks have none, and a look from a newer version isn't worth losing the settings over.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        copies = try values.decode(Bool.self, forKey: .copies)
        saves = try values.decode(Bool.self, forKey: .saves)
        folder = try values.decode(Folder.self, forKey: .folder)
        looks = (try? values.decode([Backdrop].self, forKey: .looks)) ?? []
    }
}

extension Mode {
    public var title: String {
        switch self {
        case .element: "Element"
        case .area: "Area"
        case .window: "Window"
        case .screen: "Full screen"
        case .scroll: "Scrolling"
        case .text: "Read text"
        case .color: "Pick colour"
        }
    }

    public var symbol: String {
        switch self {
        case .element: "cursorarrow.rays"
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        case .scroll: "arrow.up.and.down.text.horizontal"
        case .text: "text.viewfinder"
        case .color: "eyedropper"
        }
    }

    /// Switches to it while the screen is paused.
    public var letter: String {
        switch self {
        case .element: "E"
        case .area: "A"
        case .window: "W"
        case .screen: "F"
        case .scroll: "S"
        case .text: "T"
        case .color: "C"
        }
    }

    /// Suggested for its shortcut.
    var key: String {
        switch self {
        case .element: "G"
        default: letter
        }
    }
}

/// What the add-on knows and shows.
public struct GrabModel: Sendable {
    public enum Command: Equatable, Sendable { case capture(Mode), allowScreen, allowElements }

    public static let shortcuts = Mode.captures.map { AddOnShortcut($0.rawValue, title: "Capture: \($0.title.lowercased())", key: $0.key) }

    public var saved: Saved
    /// What macOS lets Ledge, and so this add-on, do.
    public var seesScreen = true, findsElements = true

    public init(saved: Saved = Saved()) { self.saved = saved }

    public mutating func handle(_ event: SurfaceEvent) -> Command? {
        switch (event.control, event.action) {
        case ("allow-screen", .pressed): return .allowScreen
        case ("allow-elements", .pressed): return .allowElements
        case (let id, .pressed): return Mode(rawValue: id).map(Command.capture)
        case ("copies", .toggled(let on)): saved.copies = on
        case ("saves", .toggled(let on)): saved.saves = on
        case ("folder", .picked(let id)): saved.folder = Folder(rawValue: id) ?? saved.folder
        default: break
        }
        return nil
    }

    public func widget() -> Widget {
        func button(_ mode: Mode) -> WidgetNode { .button(id: mode.rawValue, title: mode.title, symbol: mode.symbol) }
        let content: WidgetNode = seesScreen
            ? .vstack(spacing: 8, children: [
                .hstack(spacing: 8, children: [button(.element), button(.area)]),
                .hstack(spacing: 8, children: [button(.window), button(.screen)]),
            ])
            : .vstack(spacing: 8, children: [
                .text("Needs Screen Recording", style: .secondary), .button(id: "allow-screen", title: "Allow…", symbol: nil),
            ])
        return Widget("grab", title: "Cutout", symbol: "camera.viewfinder", content: content)
    }

    public func settingsPage() -> SettingsPage {
        var access: [SettingsRow] = []
        if !seesScreen { access.append(.button("allow-screen", "Allow Screen Recording…", detail: "Needed to capture anything.")) }
        if !findsElements { access.append(.button("allow-elements", "Allow Accessibility…", detail: "Needed to find single elements. Without it, Element captures the window.")) }
        return SettingsPage((access.isEmpty ? [] : [
            SettingsSection("access", footer: "macOS lists it as Ledge, and may ask you to reopen Ledge.", rows: access),
        ]) + [
            SettingsSection("after", title: "After a capture", footer: "The picture also waits in the corner of the screen until you close it.", rows: [
                .toggle("copies", "Copy to the clipboard", isOn: saved.copies),
                .toggle("saves", "Save to a folder", isOn: saved.saves),
                .picker("folder", "Folder", options: Folder.allCases.map { .init($0.rawValue, $0.title) }, selected: saved.folder.rawValue),
            ]),
        ], keywords: ["screenshot", "capture", "screen", "element", "area", "window"])
    }
}
