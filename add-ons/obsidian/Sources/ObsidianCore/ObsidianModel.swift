import Foundation
import LedgeKit

/// What the person chose, kept by Ledge.
public struct Saved: Codable, Sendable, Equatable {
    public var vault: String?
    /// Off: only the Ledge folder in the vault.
    public var wholeVault = false
    public init() {}
}

/// Something only the running add-on can do.
public enum Effect: Sendable, Equatable {
    case open(URL)
    case openSettings
}

/// A note in the editor. Each opening is a new one with its own number, so text that arrives late from an editor
/// already replaced still goes to the note, and the version of it, that it was typed over.
struct Sheet: Equatable {
    let number: Int
    let vault: Vault
    var path: String
    /// Kept as they are: the editor shows only what's under them.
    var properties = ""
    var text: String
    /// The file as last read or written; nil until there is one.
    var seen: String?
    /// The text a new note started with, not worth a file on its own.
    var start = ""
    /// Named after its first line when the writing stops.
    var needsName = false
    /// Why it can't be edited here.
    var closed: String?

    var isSaved: Bool { seen.map { $0 == properties + text } ?? (text == start || text.allSatisfy(\.isWhitespace)) }
}

public struct ObsidianModel: Sendable {
    /// Where new notes go, and all that's shown until the person asks for the whole vault.
    static let folder = "Ledge"

    public var saved = Saved()
    var vaults: [Vault] = []
    var notes: [NoteFile] = []
    var previews: [String: String] = [:]
    var sheet: Sheet?
    /// The sheet before this one, whose editor may still have a last word.
    var left: Sheet?
    var count = 0
    var problem: String?
    /// A moment's word in a header, gone at the next press.
    var notice: String?
    let list: URL

    public init(list: URL = Vault.list) { self.list = list }

    var vault: Vault? { vaults.first { $0.id == saved.vault } }

    // MARK: Reading

    /// Obsidian's list of vaults, which needs no permission. The first time, the one last opened there is chosen.
    public mutating func findVaults() {
        vaults = Vault.known(in: list)
        if saved.vault == nil { saved.vault = vaults.first?.id }
    }

    /// Reads what's on screen again, so a change made in Obsidian shows up.
    public mutating func refresh() {
        findVaults()
        if let sheet {
            guard sheet.isSaved, let seen = sheet.seen, sheet.closed == nil, let now = try? sheet.vault.read(sheet.path), now != seen else {
                // Moved or deleted in Obsidian.
                if sheet.isSaved, sheet.seen != nil, (try? sheet.vault.read(sheet.path)) == .some(nil) { close() }
                return
            }
            open(sheet.path, in: sheet.vault)
            return
        }
        readList()
    }

    private mutating func readList() {
        guard let vault else { return notes = [] }
        do {
            notes = try vault.notes(in: saved.wholeVault ? "" : Self.folder)
            problem = nil
        } catch {
            notes = []
            let there = FileManager.default.fileExists(atPath: vault.root.path)
            problem = there ? "Ledge can't read “\(vault.name)”. Allow it in System Settings › Privacy & Security › Files & Folders."
                : "“\(vault.name)” has moved. Open it in Obsidian again."
        }
        previews = [:]
        for note in notes.prefix(Surface.maximumListRows) { previews[note.path] = vault.preview(of: note) }
    }

    private mutating func open(_ path: String, in vault: Vault) {
        do {
            guard let text = try vault.read(path) else { return refreshList() }
            let parts = Markdown.split(text)
            // Typing is limited by UTF-16 length, so opening is too.
            let isLong = parts.body.utf16.count > Surface.maximumEditorText
            present(Sheet(number: count + 1, vault: vault, path: path, properties: parts.properties, text: isLong ? "" : parts.body, seen: text,
                          closed: isLong ? "This note is too long to edit here" : nil))
        } catch {
            present(Sheet(number: count + 1, vault: vault, path: path, text: "", closed: "This note can't be read here"))
        }
    }

    private mutating func present(_ new: Sheet) {
        left = sheet
        sheet = new
        count = new.number
    }

    private mutating func close() {
        left = sheet
        sheet = nil
        readList()
    }

    private mutating func refreshList() {
        sheet = nil
        readList()
    }

    // MARK: Writing

    private mutating func write(_ text: String, screen: String?, isDone: Bool) {
        if var note = sheet, screen == Self.screen(note) {
            save(text, to: &note, isDone: isDone)
            sheet = note
        } else if var note = left, screen == Self.screen(note) {
            save(text, to: &note, isDone: isDone)
            left = note
            if sheet == nil { readList() }
        }
    }

    private mutating func save(_ text: String, to note: inout Sheet, isDone: Bool) {
        guard note.closed == nil else { return }
        note.text = text
        if note.needsName, note.seen == nil { note.path = note.vault.free(Markdown.fileName(text), in: Self.folder) }
        if !note.isSaved {
            let whole = note.properties + text
            do {
                do {
                    if let seen = note.seen { try note.vault.save(whole, at: note.path, over: seen) } else { try note.vault.create(whole, at: note.path) }
                } catch let error where error as? VaultError == .changed || (error as? CocoaError)?.code == .fileWriteFileExists {
                    // Changed in Obsidian since it was opened here: that version stays, and this one goes on as a copy.
                    let copy = note.vault.free(NoteFile.title(of: note.path) + " (Ledge copy)", in: NoteFile.folder(of: note.path))
                    try note.vault.create(whole, at: copy)
                    note.path = copy
                    note.needsName = false
                    notice = "Changed in Obsidian. This is a copy"
                }
                note.seen = whole
                problem = nil
            } catch { problem = "Couldn't save this note" }
        }
        guard isDone, note.needsName, note.seen != nil else { return }
        note.needsName = false
        let name = Markdown.fileName(text)
        guard name != NoteFile.title(of: note.path) else { return }
        let path = note.vault.free(name, in: Self.folder)
        // Keeping its first name is no loss.
        if (try? note.vault.rename(note.path, to: path)) != nil { note.path = path }
    }

    // MARK: Events

    public mutating func handle(_ event: SurfaceEvent, now: Date = Date()) -> Effect? {
        if event.surface == Surface.settingsPage {
            switch (event.control, event.action) {
            case ("vault", .picked(let id)): saved.vault = id
            case ("whole", .toggled(let isOn)): saved.wholeVault = isOn
            default: return nil
            }
            // Unsaved words stay on screen rather than go with the old vault.
            if sheet?.isSaved ?? true { left = sheet; sheet = nil }
            notes = []
            return nil
        }
        guard event.surface == Surface.notchPage else { return nil }
        switch event.action {
        case .edited(let text): write(text, screen: event.screen, isDone: false); return nil
        case .ended(let text): write(text, screen: event.screen, isDone: true); return nil
        case .pressed: break
        default: return nil
        }
        notice = nil
        switch event.control {
        case "notes":
            if let vault, let path = event.item, notes.contains(where: { $0.path == path }) { open(path, in: vault) }
        case "new":
            if let vault { present(Sheet(number: count + 1, vault: vault, path: Self.folder + "/Untitled.md", text: "", needsName: true)) }
        case "today":
            if let vault { openToday(in: vault, now: now) }
        case PageScreen.backControl:
            // Nothing written is dropped: it stays until it's saved or deleted.
            if sheet?.isSaved ?? true { close() }
        case "delete":
            guard let note = sheet else { return nil }
            if note.seen != nil || note.closed != nil {
                do { try note.vault.trash(note.path) } catch {
                    problem = "Couldn't move it to the Trash"
                    return nil
                }
            }
            sheet = nil
            left = nil
            readList()
        case "obsidian":
            guard let note = sheet else { return nil }
            return note.vault.link(to: note.seen == nil && note.closed == nil ? nil : note.path).map(Effect.open)
        case "get": return .open(URL(string: "https://obsidian.md/download")!)
        case "settings": return .openSettings
        default: break
        }
        return nil
    }

    private mutating func openToday(in vault: Vault, now: Date) {
        let daily = Daily(in: vault)
        guard let path = daily.path(on: now), (try? vault.file(path)) != nil else {
            notice = "Can't use this vault's daily note format"
            return
        }
        if FileManager.default.fileExists(atPath: vault.root.appendingPathComponent(path).path) { return open(path, in: vault) }
        let parts = Markdown.split(daily.start(in: vault, title: NoteFile.title(of: path), on: now))
        present(Sheet(number: count + 1, vault: vault, path: path, properties: parts.properties, text: parts.body, start: parts.body))
    }

    public mutating func couldNotOpen() { notice = "Couldn't open Obsidian" }

    // MARK: What Ledge draws

    static func screen(_ sheet: Sheet) -> String { "note-\(sheet.number)" }

    public func page(now: Date = Date()) -> NotchPage {
        NotchPage(title: "Obsidian", symbol: "diamond", size: .large, screen: screen(now: now))
    }

    private func screen(now: Date) -> PageScreen {
        if let sheet {
            let title = sheet.needsName ? "New note" : NoteFile.title(of: sheet.path)
            let content: PageNode = sheet.closed.map { .empty(symbol: "doc.text", title: $0, detail: "Open it in Obsidian instead") }
                ?? .editor(id: "body", text: sheet.text, placeholder: "Start writing", autofocus: sheet.seen == nil)
            return PageScreen(Self.screen(sheet), depth: 1, caption: String((problem ?? notice ?? title).prefix(60)), back: true,
                              actions: [PageAction("obsidian", symbol: "arrow.up.forward.app", label: "Open in Obsidian"),
                                        PageAction("delete", symbol: "trash", label: "Move to Trash", destructive: true)], content: content)
        }
        guard vault != nil else {
            return PageScreen("setup", title: "Obsidian", content: vaults.isEmpty
                ? .vstack(spacing: 10, children: [.empty(symbol: "diamond", title: "No vault yet", detail: "Create one in Obsidian and it shows up here"),
                                        .button(id: "get", title: "Get Obsidian", symbol: nil)])
                : .vstack(spacing: 10, children: [.empty(symbol: "diamond", title: "Your vault isn't in Obsidian any more", detail: "Choose another in settings"),
                                        .button(id: "settings", title: "Choose a vault", symbol: nil)]))
        }
        let content: PageNode
        if let problem {
            content = .empty(symbol: "exclamationmark.triangle", title: "Can't show your notes", detail: problem)
        } else if notes.isEmpty {
            content = .empty(symbol: "diamond", title: "No notes yet",
                             detail: saved.wholeVault ? "Press the pencil to write one" : "Press the pencil to write one, or show your whole vault in settings")
        } else {
            content = .list(id: "notes", rows: notes.prefix(Surface.maximumListRows).map { note in
                ListRow(note.path, title: note.title, subtitle: previews[note.path] ?? (note.folder.isEmpty ? nil : note.folder), detail: Self.when(note.modified, now: now))
            })
        }
        return PageScreen("list", title: "Obsidian", caption: notice, actions: [
            // Two at most, here and on a note: a third is cut off beside a camera notch.
            PageAction("today", symbol: "calendar", label: "Today's daily note"),
            PageAction("new", symbol: "square.and.pencil", label: "New note"),
        ], content: content)
    }

    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday" }
        return calendar.isDate(date, equalTo: now, toGranularity: .year) ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    public func settingsPage() -> SettingsPage {
        var rows: [SettingsRow] = []
        if vaults.isEmpty {
            rows.append(.note("none", "Obsidian has no vaults on this Mac yet. Create one in Obsidian, then open this add-on in the notch."))
        } else {
            var options = vaults.prefix(49).map { SettingsRow.Option($0.id, $0.name) }
            if !options.contains(where: { $0.id == saved.vault }) { options.insert(.init(saved.vault ?? "", vault?.name ?? "Choose a vault"), at: 0) }
            rows.append(.picker("vault", "Vault", options: options, selected: saved.vault ?? ""))
            rows.append(.toggle("whole", "Show the whole vault", detail: "Off, only the \(Self.folder) folder in it", isOn: saved.wholeVault))
        }
        return SettingsPage([SettingsSection("vault", title: "Your notes", footer: "New notes go in a folder named \(Self.folder) in your vault. Hidden folders, such as Obsidian's own settings, are never shown. AI apps you allow can use the notes shown here, and Ledge asks you before each edit.", rows: rows)],
                            keywords: ["obsidian", "vault", "markdown", "notes", "daily note"])
    }
}
