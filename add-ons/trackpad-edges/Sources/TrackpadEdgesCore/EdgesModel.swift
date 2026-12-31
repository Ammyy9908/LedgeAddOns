import LedgeKit

/// What an edge changes.
public enum Action: String, Codable, CaseIterable, Sendable {
    case volume, brightness, keyboard, nothing

    var title: String {
        switch self {
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .keyboard: "Keyboard backlight"
        case .nothing: "Nothing"
        }
    }

    /// Short enough for a third of the widget.
    var name: String { self == .keyboard ? "Keyboard" : title }

    var symbol: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .keyboard: "light.max"
        case .nothing: "minus"
        }
    }
}

/// A key that has to be down while sliding.
public enum HeldKey: String, Codable, CaseIterable, Sendable {
    case none, function, control, option, command

    var title: String {
        switch self {
        case .none: "None"
        case .function: "Fn"
        case .control: "⌃ Control"
        case .option: "⌥ Option"
        case .command: "⌘ Command"
        }
    }
}

public struct Saved: Codable, Equatable, Sendable {
    public var isOn = true
    public var left = Action.volume, top = Action.keyboard, right = Action.brightness
    public var heldKey = HeldKey.none

    public init() {}

    public subscript(edge: Edge) -> Action {
        get {
            switch edge {
            case .left: left
            case .top: top
            case .right: right
            }
        }
        set {
            switch edge {
            case .left: left = newValue
            case .top: top = newValue
            case .right: right = newValue
            }
        }
    }
}

/// What the add-on knows and shows.
public struct EdgesModel: Sendable {
    public static let shortcut = AddOnShortcut("power", title: "Turn edge slides on or off", key: "E")

    public var saved: Saved
    public var hasTrackpad = true

    public init(saved: Saved = Saved()) { self.saved = saved }

    /// Returns a row to show beside the notch, when nothing else on screen would say what happened.
    public mutating func handle(_ event: SurfaceEvent) -> LiveActivity? {
        switch (event.control, event.action) {
        case ("on", .toggled(let on)): saved.isOn = on
        // The widget's button and the keyboard shortcut.
        case ("power", .pressed):
            saved.isOn.toggle()
            guard event.surface == Surface.shortcut else { return nil }
            return LiveActivity("power", symbol: symbol, text: saved.isOn ? "Edge slides on" : "Edge slides off", lasts: 2)
        case ("key", .picked(let id)): saved.heldKey = HeldKey(rawValue: id) ?? saved.heldKey
        case (let id, .picked(let action)):
            guard let edge = Edge(rawValue: id), let action = Action(rawValue: action) else { return nil }
            saved[edge] = action
        default: break
        }
        return nil
    }

    private var symbol: String { "rectangle.and.hand.point.up.left.fill" }

    private var status: String {
        guard saved.isOn else { return "Off" }
        guard hasTrackpad else { return "No trackpad" }
        return saved.heldKey == .none ? "On" : "On while you hold \(saved.heldKey.title)"
    }

    public func widget() -> Widget {
        func column(_ edge: Edge) -> WidgetNode {
            .vstack(spacing: 2, children: [
                .text(edge.title, style: .caption),
                .hstack(spacing: 4, children: [.symbol(saved[edge].symbol, size: 12), .text(saved[edge].name, style: .body)]),
            ])
        }
        let power = WidgetNode.hstack(spacing: 8, children: [
            .text(status, style: .secondary), .spacer, .button(id: "power", title: saved.isOn ? "Turn Off" : "Turn On", symbol: nil),
        ])
        return Widget("edges", title: "Trackpad Edges", symbol: symbol, content: .vstack(spacing: 10, children: [
            .hstack(spacing: 16, children: Edge.allCases.map(column)), power,
        ]), compactContent: .vstack(spacing: 8, children: [
            .text(saved.isOn && hasTrackpad && saved.heldKey != .none ? "Hold \(saved.heldKey.title)" : status, style: .secondary),
            .hstack(spacing: 14, children: Edge.allCases.map { .symbol(saved[$0].symbol, size: 16) }),
            .button(id: "power", title: saved.isOn ? "Turn Off" : "Turn On", symbol: nil),
        ]))
    }

    public func settingsPage() -> SettingsPage {
        var rows: [SettingsRow] = [.toggle("on", "Slide along the edges", isOn: saved.isOn)]
        if saved.isOn, !hasTrackpad { rows.append(.note("trackpad", "No trackpad is connected.")) }
        return SettingsPage([
            SettingsSection("slides", footer: "Slide one finger along an edge of the trackpad. The pointer moves too.", rows: rows),
            SettingsSection("edges", rows: Edge.allCases.map { edge in
                .picker(edge.rawValue, edge.title, options: Action.allCases.map { .init($0.rawValue, $0.title) }, selected: saved[edge].rawValue)
            }),
            SettingsSection("key", footer: "With a key chosen, slides only count while you hold it, so moving the pointer along an edge changes nothing.", rows: [
                .picker("key", "Key to hold", options: HeldKey.allCases.map { .init($0.rawValue, $0.title) }, selected: saved.heldKey.rawValue),
            ]),
        ], keywords: ["trackpad", "edge", "slide", "volume", "brightness", "keyboard", "backlight", "gesture"])
    }
}

extension Edge {
    var title: String {
        switch self {
        case .left: "Left edge"
        case .top: "Top edge"
        case .right: "Right edge"
        }
    }
}
