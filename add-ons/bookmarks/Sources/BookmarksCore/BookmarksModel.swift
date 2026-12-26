import Foundation
import LedgeKit

/// Something only the running add-on can do.
public enum Effect: Sendable, Equatable {
    case open(URL)
    case copy(String)
    case paste
    case importFile
    case exportFile
}

/// The choice kept with Ledge's settings, apart from the library.
public struct Choices: Codable, Sendable, Equatable {
    public var fetchesIcons = true
    public init() {}
}

public struct BookmarksModel: Sendable {
    enum Shelf: Equatable, Sendable { case pinned, all, folder(String) }
    enum Screen: Equatable, Sendable {
        case library, folders, add
        /// What was just saved, to put in a folder or undo.
        case saved([String], repeats: Int)
        /// The link just dropped or typed, which was already here.
        case here(String)
        case move(String)
        case rename(String)
        /// Then these go in it.
        case newFolder([String])
    }

    public var library = Library()
    public var choices = Choices()
    /// Each site's icon; empty data when it has none.
    public var icons: [String: Data] = [:]
    var screen = Screen.library
    var shelf = Shelf.all
    /// Nil while search is closed.
    var query: String?
    /// What's in the add, rename or new folder field.
    var draft = ""
    /// Why the field's text can't be used, or a moment's word, gone at the next press.
    var notice: String?
    /// The bookmark just deleted, and where it was.
    var deleted: (mark: Bookmark, index: Int)?
    /// The saved library couldn't be read, so nothing is changed or saved over it.
    public var isLocked = false

    public init() {}

    /// The sites with no icon known yet.
    public var hostsWithoutIcons: [String] {
        guard choices.fetchesIcons else { return [] }
        var seen = Set(icons.keys)
        return library.bookmarks.map { Links.host($0.url) }.filter { seen.insert($0).inserted }
    }

    public func link(on host: String) -> URL? { library.bookmarks.first { Links.host($0.url) == host }?.url }

    // MARK: Saving

    /// Saves links and shows them. Returns the ones still named after their site, whose page knows better.
    public mutating func save(_ links: [(url: URL, title: String?)]) -> [String] {
        guard !isLocked else { return [] }
        var added: [String] = [], unnamed: [String] = []
        for link in links.reversed() {
            let url = Links.clean(link.url)
            let name = link.title.flatMap { Links.read($0) == nil ? Links.name(from: $0, for: url) : nil }
            let mark = Bookmark(url: url, name: name ?? Links.name(for: url))
            guard library.add(mark) else { continue }
            added.insert(mark.id, at: 0)
            if name == nil { unnamed.append(mark.id) }
        }
        let repeats = links.compactMap { library.holding(Links.clean($0.url)) }.filter { !added.contains($0.id) }
        close()
        // One that's already here is shown the same way, so it can be moved.
        screen = links.count == 1 && repeats.count == 1 ? .here(repeats[0].id) : .saved(added, repeats: links.count - added.count)
        return unnamed
    }

    /// The page's own name for a bookmark, unless the person has named it meanwhile.
    public mutating func name(_ id: String, _ name: String) {
        guard let mark = library[id], mark.name == Links.name(for: mark.url) else { return }
        library.change(id) { $0.name = name }
    }

    public mutating func add(_ marks: [Bookmark]) {
        guard !isLocked else { return }
        let added = library.add(marks)
        close()
        screen = .saved(added, repeats: marks.count - added.count)
        if marks.isEmpty { screen = .add; notice = "No bookmarks in that file" }
    }

    /// What the clipboard held when Paste was pressed.
    public mutating func paste(_ text: String?) -> [String] {
        guard let url = text.flatMap(Links.read) else {
            notice = "No link on the clipboard"
            return []
        }
        return save([(url, nil)])
    }

    public mutating func say(_ text: String) { notice = text }

    private mutating func close() {
        screen = .library
        query = nil
        draft = ""
        notice = nil
        deleted = nil
    }

    // MARK: Events

    /// What the press asks of the program, and the bookmarks it added that need a name.
    public mutating func handle(_ event: SurfaceEvent) -> (effect: Effect?, unnamed: [String]) {
        if event.surface == Surface.settingsPage { return (settings(event), []) }
        // Opening from the widget leaves the page as it was.
        if event.surface == Surface.widget {
            guard event.action == .pressed, event.control.hasPrefix(Self.opening) else { return (nil, []) }
            return (library[String(event.control.dropFirst(Self.opening.count))].map { .open($0.url) }, [])
        }
        switch event.action {
        case .edited(let text):
            if event.control == "find" { if query != nil { query = text } } else if event.control == "field" { draft = text; notice = nil }
            return (nil, [])
        case .pressed: break
        default: return (nil, [])
        }
        notice = nil
        if event.control != "undo-delete" { deleted = nil }
        switch event.control {
        case PageScreen.backControl:
            switch screen {
            case .newFolder(let ids) where ids.count == 1: screen = .move(ids[0])
            default: close()
            }
        case "search": query = query == nil ? "" : nil
        case "add": close(); screen = .add
        case "pinned": shelf = .pinned
        case "all": shelf = .all
        case "folders": screen = .folders
        case "into":
            if let name = event.item, library.folders.contains(name) { move(chosen, to: name) }
        case "folder-list":
            if let name = event.item, library.folders.contains(name) { shelf = .folder(name); close() }
        case "field": return (nil, submit())
        case "save": return (nil, submit())
        case "paste": return (.paste, [])
        case "import": return (isLocked ? nil : .importFile, [])
        case "open": return (event.item.flatMap { library[$0] }.map { .open($0.url) }, [])
        case "copy":
            guard let mark = event.item.flatMap({ library[$0] }) else { break }
            notice = "Copied"
            return (.copy(mark.url.absoluteString), [])
        case "undo":
            if case .saved(let ids, repeats: _) = screen { library.bookmarks.removeAll { ids.contains($0.id) }; close() }
        case "undo-delete":
            if let deleted { library.bookmarks.insert(deleted.mark, at: min(deleted.index, library.bookmarks.count)) }
            deleted = nil
        case "new-folder": draft = ""; screen = .newFolder(chosen)
        case "no-folder": move(chosen, to: nil)
        case "done": close()
        default:
            if event.control.hasPrefix("shelf:") { shelf = .folder(String(event.control.dropFirst(6))) } else if event.control.hasPrefix("into:") {
                let name = String(event.control.dropFirst(5))
                if library.folders.contains(name) { move(chosen, to: name) }
            } else if let id = event.item, let index = library.bookmarks.firstIndex(where: { $0.id == id }) { menu(event.control, index) }
        }
        return (nil, [])
    }

    private mutating func menu(_ action: String, _ index: Int) {
        let mark = library.bookmarks[index]
        switch action {
        case "pin": library.bookmarks[index].isPinned.toggle()
        case "move": screen = .move(mark.id)
        case "rename": draft = mark.name; screen = .rename(mark.id)
        case "delete":
            library.bookmarks.remove(at: index)
            deleted = (mark, index)
        default: break
        }
    }

    /// The bookmarks the folder buttons are about.
    private var chosen: [String] {
        switch screen {
        case .saved(let ids, repeats: _), .newFolder(let ids): ids
        case .move(let id), .here(let id): [id]
        default: []
        }
    }

    private mutating func move(_ ids: [String], to folder: String?) {
        for id in ids { library.change(id) { $0.folder = folder } }
        close()
        notice = folder.map { "In \($0)" }
    }

    private mutating func submit() -> [String] {
        switch screen {
        case .add:
            guard let url = Links.read(draft) else { notice = draft.isEmpty ? nil : "That isn't a link"; return [] }
            return save([(url, nil)])
        case .rename(let id):
            let name = Links.trimmed(draft)
            if !name.isEmpty { library.change(id) { $0.name = name } }
            close()
        case .newFolder(let ids):
            guard let folder = library.folder(named: draft) else {
                notice = draft.isEmpty ? nil : "That's enough folders"
                return []
            }
            if ids.isEmpty { shelf = .folder(folder); close() } else { move(ids, to: folder) }
        default: break
        }
        return []
    }

    // MARK: Page

    private var shown: [Bookmark] {
        if let query, !query.trimmingCharacters(in: .whitespaces).isEmpty { return library.search(query) }
        switch shelf {
        case .pinned: return library.bookmarks.filter(\.isPinned)
        case .folder(let name): return library.bookmarks.filter { $0.folder == name }
        case .all: return library.bookmarks
        }
    }

    public func page() -> NotchPage {
        NotchPage(title: "Bookmarks", symbol: "bookmark.fill", size: library.bookmarks.count > 8 ? .large : .medium, preferredWidth: 440, screen: isLocked ? locked : current)
    }

    private var locked: PageScreen {
        PageScreen("locked", title: "Bookmarks", content: .empty(symbol: "exclamationmark.triangle", title: "Can't read your bookmarks",
                                                                  detail: "The file is still there and nothing is being saved over it. Turn the add-on off and on to try again."))
    }

    private var current: PageScreen {
        switch screen {
        case .library: return libraryScreen
        case .folders:
            let rows = library.folders.map { name in
                ListRow(name, title: name, subtitle: count(library.bookmarks.filter { $0.folder == name }.count), symbol: "folder")
            }
            return PageScreen("folders", depth: 1, title: "Folders", back: true, actions: [PageAction("new-folder", symbol: "folder.badge.plus", label: "New folder")],
                              content: rows.isEmpty ? .empty(symbol: "folder", title: "No folders yet", detail: nil) : .list(id: "folder-list", rows: rows))
        case .add:
            return PageScreen("add", depth: 1, title: "Add", caption: notice, back: true, content: .vstack(spacing: 10, children: [
                .search(PageSearch("field", text: draft, placeholder: "Paste or type a link", autofocus: true, symbol: "link")),
                .hstack(spacing: 6, children: [
                    .control(PageButton("paste", title: "Paste")), .control(PageButton("import", title: "Import…")), .spacer,
                    .control(PageButton("save", title: "Save", role: .accent)),
                ]),
                .text("Or drag a link from your browser onto the notch.", style: .secondary),
            ]))
        case .rename:
            return field("rename", title: "Rename", placeholder: "Name", symbol: "pencil")
        case .newFolder:
            return field("new-folder-name", title: "New Folder", placeholder: "Folder name", symbol: "folder")
        case .move(let id):
            return PageScreen("move", depth: 1, title: "Move", back: true, content: .vstack(spacing: 10, children: [
                .text(library[id]?.name ?? "", style: .title), folderButtons([id]),
            ]))
        case let .saved(ids, repeats): return savedScreen(ids, repeats, wasHere: false)
        case .here(let id): return savedScreen([id], 0, wasHere: true)
        }
    }

    private func field(_ id: String, title: String, placeholder: String, symbol: String) -> PageScreen {
        PageScreen(id, depth: 2, title: title, caption: notice, back: true, content: .vstack(spacing: 10, children: [
            .search(PageSearch("field", text: draft, placeholder: placeholder, autofocus: true, symbol: symbol)),
            .hstack(spacing: 6, children: [.spacer, .control(PageButton("save", title: "Save", role: .accent))]),
        ]))
    }

    private var libraryScreen: PageScreen {
        let shown = shown
        let actions = [PageAction("search", symbol: "magnifyingglass", label: query == nil ? "Search" : "Close search", selected: query != nil),
                       PageAction("add", symbol: "plus", label: "Add a bookmark")]
        if library.bookmarks.isEmpty, deleted == nil {
            return PageScreen("library", title: "Bookmarks", actions: [actions[1]], content: .empty(
                symbol: "bookmark", title: "No bookmarks yet", detail: "Drag a link onto the notch, or press + to paste one or import your browser's."))
        }
        var children: [PageNode] = [query.map { .search(PageSearch("find", text: $0, placeholder: "Search bookmarks", autofocus: true)) } ?? chips]
        children.append(.tiles(id: "open", columns: 4, tiles: shown.prefix(Surface.maximumTiles).map(tile), emptyNote: emptyNote))
        if let deleted {
            children.append(.hstack(spacing: 6, children: [.text("Deleted \(deleted.mark.name)", style: .secondary), .spacer,
                                                           .control(PageButton("undo-delete", title: "Undo"))]))
        } else if shown.count > Surface.maximumTiles {
            children.append(.text("The first \(Surface.maximumTiles) of \(shown.count). Search finds the rest.", style: .caption))
        }
        return PageScreen("library", title: "Bookmarks", caption: notice, actions: actions, content: .vstack(spacing: 8, children: children))
    }

    private var emptyNote: String {
        if query?.isEmpty == false { return "Nothing matches" }
        return switch shelf {
        case .pinned: "Right-click a bookmark to pin it"
        case .folder: "Nothing in here yet"
        case .all: "No bookmarks"
        }
    }

    /// How many letters of button fit on a line, counting four for each button's ends.
    private static let lineRoom = 46

    /// Pinned, All and as many folders as fit on the line; the rest are behind the folder button.
    private var chips: PageNode {
        func chip(_ id: String, _ title: String, _ value: Shelf) -> PageNode {
            .control(PageButton(id, title: title, role: shelf == value ? .selected : .normal))
        }
        // Less the room of Pinned, All and the folder button.
        var room = Self.lineRoom - 20
        var names: [String] = []
        if case .folder(let name) = shelf { names = [name]; room -= name.count + 4 }
        for name in library.folders where !names.contains(name) {
            room -= name.count + 4
            if room < 0 { break }
            names.append(name)
        }
        names.sort { library.folders.firstIndex(of: $0) ?? 0 < library.folders.firstIndex(of: $1) ?? 0 }
        return .hstack(spacing: 6, children: [chip("pinned", "Pinned", .pinned), chip("all", "All", .all)] + names.map { chip("shelf:" + $0, $0, .folder($0)) }
            + [.spacer, .control(PageButton("folders", title: "", symbol: "folder", accessibilityLabel: "Folders"))])
    }

    private func tile(_ mark: Bookmark) -> PageTile {
        let icon = icons[Links.host(mark.url)].flatMap { $0.isEmpty ? nil : $0 }
        return PageTile(mark.id, title: mark.name, image: icon, detail: String(([Links.host(mark.url)] + (mark.folder.map { ["in \($0)"] } ?? [])).joined(separator: ", ").prefix(200)), menu: [
            PageAction("copy", symbol: "doc.on.doc", label: "Copy Link"),
            PageAction("pin", symbol: mark.isPinned ? "pin.slash" : "pin", label: mark.isPinned ? "Unpin" : "Pin"),
            PageAction("move", symbol: "folder", label: "Move to Folder…"),
            PageAction("rename", symbol: "pencil", label: "Rename…"),
            PageAction("delete", symbol: "trash", label: "Delete", destructive: true),
        ])
    }

    private func folderButtons(_ ids: [String]) -> PageNode {
        let folders = Set(ids.map { library[$0]?.folder })
        func role(_ folder: String?) -> PageButton.Role { folders == [folder] ? .selected : .normal }
        let none = PageButton("no-folder", title: "No Folder", role: role(nil)), new = PageButton("new-folder", title: "New Folder…", role: .secondary)
        var lines: [[PageButton]] = [[]], room = Self.lineRoom
        for button in [none] + library.folders.map({ PageButton("into:" + $0, title: $0, role: role($0)) }) + [new] {
            room -= button.title.count + 4
            if room < 0 { lines.append([]); room = Self.lineRoom - button.title.count - 4 }
            lines[lines.count - 1].append(button)
        }
        // More lines of buttons would run off the page; a list scrolls.
        guard lines.count <= 3 else {
            return .vstack(spacing: 8, children: [.hstack(spacing: 6, children: [.control(none), .control(new), .spacer]), .list(id: "into", rows: library.folders.map {
                ListRow($0, title: $0, symbol: folders == [$0] ? "folder.fill" : "folder")
            })])
        }
        return .vstack(spacing: 6, children: lines.map { .hstack(spacing: 6, children: $0.map { .control($0) } + [.spacer]) })
    }

    private func savedScreen(_ ids: [String], _ repeats: Int, wasHere: Bool) -> PageScreen {
        let marks = ids.compactMap { library[$0] }
        let title: String, detail: String
        if marks.count == 1 {
            title = marks[0].name
            detail = (wasHere ? "Already saved · " : "Saved · ") + Links.host(marks[0].url)
        } else {
            title = marks.isEmpty ? "Nothing new" : "Saved \(count(marks.count))"
            detail = repeats == 0 ? "Pick a folder for them, or leave them here." : "\(repeats) \(repeats == 1 ? "was" : "were") already here or can't be saved."
        }
        var line: [PageNode] = []
        if marks.count == 1, let icon = icons[Links.host(marks[0].url)], !icon.isEmpty { line.append(.image(icon, size: 28, motion: nil)) }
        line.append(.vstack(spacing: 1, children: [.text(title, style: .title), .text(detail, style: .caption)]))
        line.append(.spacer)
        if !wasHere, !marks.isEmpty { line.append(.control(PageButton("undo", title: "Undo"))) }
        line.append(.control(PageButton("done", title: "Done", role: .accent)))
        // Imported ones have the folders they came with.
        let hasFolders = marks.contains { $0.folder != nil }
        return PageScreen("saved", depth: 1, title: "Bookmarks", back: true, content: .vstack(spacing: 12, children: [.hstack(spacing: 8, children: line)]
            + (marks.isEmpty || (marks.count > 1 && hasFolders) ? [] : [folderButtons(ids)])))
    }

    private func count(_ number: Int) -> String { "\(number) bookmark\(number == 1 ? "" : "s")" }

    // MARK: Widget

    /// A widget button's id is this, then the bookmark's id.
    private static let opening = "open:"

    /// The pinned bookmarks, or the latest ones until there are some. Each opens with a press.
    public func widget() -> Widget {
        let pinned = library.bookmarks.filter(\.isPinned)
        func lines(_ length: Int, sites: Bool) -> [WidgetNode] {
            if isLocked { return [.text("Can't read your bookmarks", style: .secondary)] }
            if library.bookmarks.isEmpty { return [.text("No bookmarks yet", style: .secondary)] }
            return [.text(pinned.isEmpty ? count(library.bookmarks.count) : "\(pinned.count) pinned", style: .secondary)]
                + (pinned.isEmpty ? library.bookmarks : pinned).prefix(3).map { mark in
                    let host = Links.host(mark.url)
                    let name = mark.name.count > length ? mark.name.prefix(length - 1) + "…" : mark.name[...]
                    let icon = icons[host].flatMap { $0.isEmpty ? nil : $0 }.map { WidgetNode.image($0, size: 18) } ?? .symbol("bookmark", size: 13)
                    return .hstack(spacing: 8, children: [icon, .button(id: Self.opening + mark.id, title: String(name), symbol: nil), .spacer]
                        + (sites ? [.text(String(host.prefix(24)), style: .caption)] : []))
                }
        }
        return Widget("bookmarks", title: "Bookmarks", symbol: "bookmark", size: .medium, content: .vstack(spacing: 8, children: lines(28, sites: true)),
                      compactContent: .vstack(spacing: 8, children: lines(16, sites: false)))
    }

    // MARK: Settings

    private mutating func settings(_ event: SurfaceEvent) -> Effect? {
        switch (event.control, event.action) {
        case ("icons", .toggled(let on)): choices.fetchesIcons = on
        case ("import", .pressed): return isLocked ? nil : .importFile
        case ("export", .pressed): return .exportFile
        case (let control, .pressed) where control.hasPrefix("remove:"):
            let name = String(control.dropFirst(7))
            library.removeFolder(name)
            if shelf == .folder(name) { shelf = .all }
        default: break
        }
        return nil
    }

    public func settingsPage() -> SettingsPage {
        var sections = [
            SettingsSection("library", title: "Library", footer: "Import reads the bookmarks file every browser can export. Links already here are skipped.", rows: [
                .value("count", "Saved", count(library.bookmarks.count)),
                .button("import", "Import…", detail: "Add your browser's bookmarks"),
            ] + (library.bookmarks.isEmpty || isLocked ? [] : [.button("export", "Export…", detail: "Save a file any browser can import")])),
            SettingsSection("privacy", title: "Site icons", footer: "Off, bookmarks show their first letter, and a pasted link is named after its site.", rows: [
                .toggle("icons", "Get names and icons", detail: "Asks each site you save directly. No other service sees your bookmarks.", isOn: choices.fetchesIcons),
            ]),
        ]
        if !library.folders.isEmpty, !isLocked {
            sections.append(SettingsSection("folders", title: "Folders", rows: library.folders.map { name in
                .button("remove:" + name, "Delete", detail: name, destructive: true,
                        confirm: .init("Delete the folder “\(name)”?", message: "Its bookmarks stay in All.", confirmTitle: "Delete"))
            }))
        }
        return SettingsPage(sections, keywords: ["links", "favorites", "favourites", "websites", "import"])
    }
}
