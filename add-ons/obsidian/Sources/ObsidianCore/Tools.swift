import Foundation
import LedgeKit

// Tools for AI apps: they reach the notes the page shows and no others, and every edit is asked about first.

extension ObsidianModel {
    public static let tools = [
        AddOnTool("search_notes", title: "Search notes",
                  summary: "Finds notes in the person's Obsidian vault whose name or text has every word of the query, last edited first, and returns each one's path, preview and when it was edited. An empty query lists the latest notes.",
                  arguments: [.init("query", summary: "Words to look for.", kind: .text(maximumLength: 200), required: false)]),
        AddOnTool("read_note", title: "Read a note", summary: "Returns a note's Markdown text, by the path search_notes gave.",
                  arguments: [.init("path", summary: "The note's path, from search_notes.", kind: .text(maximumLength: 1000))]),
        AddOnTool("add_note", title: "Add a note", summary: "Adds a new note to the Ledge folder in the person's Obsidian vault and returns its path.",
                  arguments: [.init("title", summary: "The note's name, without .md.", kind: .text(maximumLength: 100)),
                              .init("text", summary: "The note, in Markdown.", kind: .text(maximumLength: 20_000))]),
        AddOnTool("edit_note", title: "Edit a note",
                  summary: "Replaces one passage of a note with another. The passage must appear in the note exactly once. Ledge asks the person to approve every edit.",
                  arguments: [.init("path", summary: "The note's path, from search_notes.", kind: .text(maximumLength: 1000)),
                              .init("find", summary: "The passage to replace, exactly as read_note gave it.", kind: .text(maximumLength: 10_000)),
                              .init("replacement", summary: "What goes in its place.", kind: .text(maximumLength: 20_000))],
                  destructive: true),
    ]

    public mutating func run(_ call: ToolCall) throws -> ToolResult {
        findVaults()
        guard let vault else { throw AddOnError("No Obsidian vault is chosen. The person can choose one in Ledge's settings for Obsidian.") }
        switch call.tool {
        case "search_notes":
            let words = (call.text("query") ?? "").split(whereSeparator: \.isWhitespace)
            guard let all = try? vault.notes(in: saved.wholeVault ? "" : Self.folder) else { throw AddOnError("Ledge can't read the vault.") }
            let iso = ISO8601DateFormatter(), start = Date()
            var found: [JSONValue] = []
            for note in all {
                // Stops well inside the time Ledge gives a tool.
                guard found.count < 50, Date().timeIntervalSince(start) < 15 else { break }
                let preview = vault.preview(of: note)
                if !words.isEmpty {
                    // No preview: iCloud hasn't downloaded it, or it's empty, so go by its name.
                    let text = note.path + "\n" + (preview == nil ? "" : (try? vault.read(note.path)) ?? "")
                    guard words.allSatisfy({ text.localizedStandardContains($0) }) else { continue }
                }
                found.append(.object(["path": .string(note.path), "preview": preview.map(JSONValue.string) ?? .null, "edited": .string(iso.string(from: note.modified))]))
            }
            return .json(.array(found))
        case "read_note":
            let text = try note(call, in: vault).text
            return .text(text.utf8.count > 60_000 ? String(decoding: text.utf8.prefix(60_000), as: UTF8.self) + "\n\n(The rest is too long to read here.)" : text)
        case "add_note":
            guard let text = call.text("text"), !text.allSatisfy(\.isWhitespace) else { throw AddOnError("Give the note some text.") }
            let path = vault.free(Markdown.fileName(call.text("title") ?? text), in: Self.folder)
            do { try vault.create(text, at: path) } catch { throw AddOnError("Ledge couldn't save the note.") }
            refresh()
            return .json(.object(["path": .string(path)]))
        case "edit_note":
            let (path, text) = try note(call, in: vault)
            guard let find = call.text("find"), let replacement = call.text("replacement"), !find.isEmpty,
                  let range = text.range(of: find, options: .literal), text.range(of: find, options: .literal, range: text.index(after: range.lowerBound)..<text.endIndex) == nil
            else { throw AddOnError("The passage must appear in the note exactly once. Read the note again and use a longer passage.") }
            do { try vault.save(text.replacingCharacters(in: range, with: replacement), at: path, over: text) } catch { throw AddOnError("Ledge couldn't save the edit.") }
            refresh()
            return .text("Edited \(path).")
        default: throw AddOnError("Obsidian has no tool named \(call.tool).")
        }
    }

    private func note(_ call: ToolCall, in vault: Vault) throws -> (path: String, text: String) {
        guard let path = call.text("path"), saved.wholeVault || path.hasPrefix(Self.folder + "/"), let text = try? vault.read(path) else {
            throw AddOnError("There's no note at that path that Ledge may read. Use search_notes to find one.")
        }
        return (path, text)
    }
}
