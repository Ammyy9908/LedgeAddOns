import Foundation

// A vault is a folder of Markdown files Obsidian also has open. Two rules keep it safe: nothing outside the vault or
// in a hidden folder is touched, and a file is written over only while it still holds what was last read from it.

public struct Vault: Sendable, Equatable {
    /// Obsidian's own id for it, which its links take.
    public let id: String
    public let root: URL
    public var name: String { root.lastPathComponent }

    public init(id: String, root: URL) {
        self.id = id
        self.root = root
    }

    /// Where Obsidian lists the vaults on this Mac.
    public static let list = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/obsidian/obsidian.json")

    /// The vaults in Obsidian's list, the last opened first.
    public static func known(in list: URL = Vault.list) -> [Vault] {
        struct List: Decodable {
            struct Entry: Decodable { let path: String; let ts: Double? }
            let vaults: [String: Entry]?
        }
        guard let data = try? Data(contentsOf: list), let vaults = try? JSONDecoder().decode(List.self, from: data).vaults else { return [] }
        return vaults.sorted { ($0.value.ts ?? 0, $0.key) > ($1.value.ts ?? 0, $1.key) }
            .map { Vault(id: $0.key, root: URL(fileURLWithPath: $0.value.path, isDirectory: true)) }
    }

    /// Opens the vault, or a note in it, in Obsidian.
    public func link(to path: String? = nil) -> URL? {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        return URL(string: "obsidian://open?vault=" + encoded(id) + (path.map { "&file=" + encoded($0) } ?? ""))
    }
}

public enum VaultError: Error, Equatable {
    /// Not a Markdown file inside the vault.
    case outside
    /// The file no longer holds what was read from it, or is gone.
    case changed
    case notText
}

extension Vault {
    /// The file at a path from the vault's root, such as `Ledge/Idea.md`. Paths can come from an AI app, so only a
    /// Markdown file really inside the vault and in no hidden folder will do.
    public func file(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }), path.lowercased().hasSuffix(".md") else { throw VaultError.outside }
        let file = root.appendingPathComponent(path)
        // A link in the vault can lead out of it.
        let home = root.resolvingSymlinksInPath().path + "/"
        var folder = file.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: folder.path), folder.path.count > root.path.count { folder.deleteLastPathComponent() }
        guard (folder.resolvingSymlinksInPath().path + "/").hasPrefix(home),
              (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { throw VaultError.outside }
        return file
    }

    public func modified(_ path: String) -> Date? {
        (try? file(path).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// The whole file, or nil if there's none.
    public func read(_ path: String) throws -> String? {
        let file = try file(path)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let text = String(data: try Data(contentsOf: file), encoding: .utf8) else { throw VaultError.notText }
        return text
    }

    /// Writes a new file, never over one that's there.
    public func create(_ text: String, at path: String) throws {
        let file = try file(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .withoutOverwriting)
    }

    /// Writes over a file that still holds `seen`; throws `changed` and leaves it alone otherwise.
    public func save(_ text: String, at path: String, over seen: String) throws {
        let file = try file(path)
        guard let now = try read(path) else { throw VaultError.changed }
        if now == text { return }
        guard now == seen else { throw VaultError.changed }
        // Swapped in whole from outside the vault, so Obsidian never sees half a note and it keeps its created date.
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let new = folder.appendingPathComponent(file.lastPathComponent)
        try Data(text.utf8).write(to: new)
        _ = try FileManager.default.replaceItemAt(file, withItemAt: new)
    }

    public func rename(_ path: String, to new: String) throws {
        try FileManager.default.moveItem(at: try file(path), to: try file(new))
    }

    /// Into the Mac's Trash, so it can be put back.
    public func trash(_ path: String) throws {
        try FileManager.default.trashItem(at: try file(path), resultingItemURL: nil)
    }

    /// `folder/name.md`, or `folder/name 2.md` and so on while that's taken.
    public func free(_ name: String, in folder: String) -> String {
        let start = folder.isEmpty ? "" : folder + "/"
        func taken(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) }
        var path = start + name + ".md", number = 2
        while taken(path) {
            path = start + name + " \(number).md"
            number += 1
        }
        return path
    }

    /// Every note under a folder of the vault ("" for all of it), the last edited first. Hidden folders, `.obsidian`
    /// among them, and links are left out.
    public func notes(in folder: String = "") throws -> [NoteFile] {
        // Listing the root says why when macOS won't allow it.
        _ = try FileManager.default.contentsOfDirectory(atPath: root.path)
        let base = root.resolvingSymlinksInPath(), start = folder.isEmpty ? base : base.appendingPathComponent(folder)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        guard let files = FileManager.default.enumerator(at: start, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var notes: [NoteFile] = []
        for case let file as URL in files where file.pathExtension.lowercased() == "md" {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            let path = file.resolvingSymlinksInPath().path
            guard path.hasPrefix(base.path + "/") else { continue }
            notes.append(NoteFile(path: String(path.dropFirst(base.path.count + 1)), modified: values.contentModificationDate ?? .distantPast))
        }
        return notes.sorted { ($0.modified, $1.path) > ($1.modified, $0.path) }
    }

    /// The first words of a note, read from its first few kilobytes. Nil for one iCloud hasn't downloaded, so that
    /// opening the list doesn't fetch them all.
    public func preview(of note: NoteFile) -> String? {
        guard let file = try? file(note.path) else { return nil }
        let cloud = try? file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        guard cloud != .notDownloaded, let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096) else { return nil }
        return Markdown.preview(String(decoding: data, as: UTF8.self), title: note.title)
    }
}

/// A note in the vault. Obsidian names a note by its file, so that's its title.
public struct NoteFile: Sendable, Equatable {
    public let path: String
    public let modified: Date

    public init(path: String, modified: Date) {
        self.path = path
        self.modified = modified
    }

    public var title: String { Self.title(of: path) }
    public var folder: String { Self.folder(of: path) }

    public static func title(of path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    public static func folder(of path: String) -> String { (path as NSString).deletingLastPathComponent }
}
