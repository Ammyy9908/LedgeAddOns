import Foundation
import LedgeKit

public struct WindowSnapModel: Sendable {
    /// What the person chose, saved as Ledge's options are, since the two are the same choices.
    public var preferences: WindowSnap
    /// Shortcuts another shortcut already uses, from Ledge's answer.
    public var taken: [String] = []
    public var problem: String?

    public init(preferences: WindowSnap = .init()) { self.preferences = preferences }

    /// Applies a settings change, returning whether the options changed and should go to Ledge.
    public mutating func handle(_ event: SurfaceEvent) -> Bool {
        guard event.surface == Surface.settingsPage else { return false }
        var next = preferences
        switch (event.control, event.action) {
        case ("shortcuts", .toggled(let on)): next.shortcuts = on
        case ("dragAnywhere", .toggled(let on)): next.dragAnywhere = on
        case ("titleBarSnap", .toggled(let on)): next.titleBarSnap = on
        case ("shortcutKeys", .picked(let raw)):
            guard let keys = WindowSnap.Keys(rawValue: raw) else { return false }
            next.shortcutKeys = keys
        case ("dragKeys", .picked(let raw)):
            guard let keys = WindowSnap.Keys(rawValue: raw) else { return false }
            next.dragKeys = keys
        case ("gap", .changed(let value)): next.gap = value.rounded()
        case ("roomTop", .changed(let value)): next.reserved.top = value.rounded()
        case ("roomLeft", .changed(let value)): next.reserved.left = value.rounded()
        case ("roomBottom", .changed(let value)): next.reserved.bottom = value.rounded()
        case ("roomRight", .changed(let value)): next.reserved.right = value.rounded()
        default: return false
        }
        // Ledge refuses out-of-range options, so they never leave here.
        guard (try? next.validate()) != nil, next != preferences else { return false }
        preferences = next
        problem = nil
        return true
    }

    public func settingsPage() -> SettingsPage {
        let keys = [SettingsRow.Option("controlOption", "⌃⌥"), .init("controlOptionCommand", "⌃⌥⌘")]
        let held = preferences.shortcutKeys == .controlOption ? "⌃⌥" : "⌃⌥⌘"
        var shortcutRows: [SettingsRow] = [
            .toggle("shortcuts", "Keyboard shortcuts", isOn: preferences.shortcuts),
            .picker("shortcutKeys", "Keys", detail: "⌃⌥⌘ is there for when ⌃⌥ shortcuts are taken", options: keys,
                    selected: preferences.shortcutKeys.rawValue),
        ]
        if preferences.shortcuts, !taken.isEmpty {
            shortcutRows.append(.note("taken", "\(Self.list(taken)) \(taken.count == 1 ? "is" : "are") already used by another shortcut, so \(taken.count == 1 ? "it does" : "they do") nothing here. Pick the other keys, or change \(taken.count == 1 ? "that shortcut" : "those shortcuts")."))
        }
        var sections = [
            SettingsSection("shortcuts", title: "Shortcuts", footer: "Hold \(held) and press an arrow for a half, U I J K for quarters, D F G for thirds, E T for two-thirds, Return to maximize, C to centre or Delete to put the window back. Press a half again to move it to the next display.", rows: shortcutRows),
            SettingsSection("dragging", title: "Dragging", footer: "Let go at a screen's left or right edge for a half, in a corner for a quarter, or at the top to maximize. An outline shows where the window will go.", rows: [
                .toggle("dragAnywhere", "Drag from anywhere", detail: "Hold the drag keys and drag anywhere in a window", isOn: preferences.dragAnywhere),
                .picker("dragKeys", "Drag keys", options: keys, selected: preferences.dragKeys.rawValue),
                .toggle("titleBarSnap", "Snap from the title bar", detail: "Drag a window by its title bar, with no keys held", isOn: preferences.titleBarSnap),
            ]),
            SettingsSection("spacing", title: "Spacing", footer: "Room kept at an edge is for a custom dock or bar macOS doesn't know about. Ledge moves your windows with Accessibility, so allow Ledge there. The add-on never sees a window or its title.", rows: [
                .slider("gap", "Gap between windows", range: 0...40, step: 2, value: preferences.gap, unit: "pt"),
                .slider("roomTop", "Room at the top", range: 0...400, step: 4, value: preferences.reserved.top, unit: "pt"),
                .slider("roomLeft", "Room on the left", range: 0...400, step: 4, value: preferences.reserved.left, unit: "pt"),
                .slider("roomBottom", "Room at the bottom", range: 0...400, step: 4, value: preferences.reserved.bottom, unit: "pt"),
                .slider("roomRight", "Room on the right", range: 0...400, step: 4, value: preferences.reserved.right, unit: "pt"),
            ]),
        ]
        if let problem { sections.insert(SettingsSection("problem", title: "Window Snap isn't on", rows: [.note("notice", problem)]), at: 0) }
        return SettingsPage(sections, keywords: ["window", "snap", "tile", "halves", "thirds", "shortcut", "drag", "gap"])
    }

    /// "⌃⌥C", "⌃⌥C and ⌃⌥D", "⌃⌥C, ⌃⌥D and ⌃⌥E".
    static func list(_ items: [String]) -> String {
        items.count <= 1 ? items.joined() : items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}
