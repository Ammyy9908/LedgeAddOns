import Foundation

public struct Bookmark: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var url: URL
    public var name: String
    /// Nil is no folder.
    public var folder: String?
    public var isPinned: Bool
    public var added: Date

    public init(id: String = UUID().uuidString, url: URL, name: String, folder: String? = nil, isPinned: Bool = false, added: Date = Date()) {
        self.id = id
        self.url = url
        self.name = name
        self.folder = folder
        self.isPinned = isPinned
        self.added = added
    }
}

/// Everything saved, newest first, and the folders in the order they were made.
public struct Library: Codable, Sendable, Equatable {
    public static let maximumBookmarks = 5000
    public static let maximumFolders = 40
    public static let maximumFolderName = 24

    public var bookmarks: [Bookmark] = []
    public var folders: [String] = []

    public init() {}

    subscript(id: String) -> Bookmark? { bookmarks.first { $0.id == id } }

    func holding(_ url: URL) -> Bookmark? { bookmarks.first { Self.key($0.url) == Self.key(url) } }

    /// Saves a link once. The same address again, give or take a "www." or a last slash, is the one already here.
    public mutating func add(_ bookmark: Bookmark) -> Bool {
        guard bookmarks.count < Self.maximumBookmarks, holding(bookmark.url) == nil else { return false }
        bookmarks.insert(bookmark, at: 0)
        return true
    }

    /// Saves many at once above what's here, in their order, with their folders. Returns the ids of the new ones.
    mutating func add(_ marks: [Bookmark]) -> [String] {
        var seen = Set(bookmarks.map { Self.key($0.url) })
        var new: [Bookmark] = []
        for var mark in marks where bookmarks.count + new.count < Self.maximumBookmarks && seen.insert(Self.key(mark.url)).inserted {
            mark.folder = mark.folder.flatMap { folder(named: $0) }
            new.append(mark)
        }
        bookmarks.insert(contentsOf: new, at: 0)
        return new.map(\.id)
    }

    /// The folder with this name, made if it's new. Nil when it can't be: no name, or too many folders.
    public mutating func folder(named name: String) -> String? {
        let name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.maximumFolderName))
            .trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return nil }
        if let folder = folders.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { return folder }
        guard folders.count < Self.maximumFolders else { return nil }
        folders.append(name)
        return name
    }

    /// Its bookmarks stay, in no folder.
    mutating func removeFolder(_ name: String) {
        folders.removeAll { $0 == name }
        for index in bookmarks.indices where bookmarks[index].folder == name { bookmarks[index].folder = nil }
    }

    mutating func change(_ id: String, _ edit: (inout Bookmark) -> Void) {
        if let index = bookmarks.firstIndex(where: { $0.id == id }) { edit(&bookmarks[index]) }
    }

    /// Every word typed starts a word of the name, or is somewhere in the address or folder.
    func search(_ text: String) -> [Bookmark] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return bookmarks.filter { mark in
            words.allSatisfy { word in
                mark.name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains {
                    $0.range(of: word, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
                } || mark.name.localizedCaseInsensitiveContains(word) && word.count > 2
                    || mark.url.absoluteString.localizedCaseInsensitiveContains(word) || mark.folder?.localizedCaseInsensitiveContains(word) == true
            }
        }
    }

    private static func key(_ url: URL) -> String {
        var path = url.path(percentEncoded: true)
        while path.hasSuffix("/") { path.removeLast() }
        let port = url.port.map { ":\($0)" } ?? ""
        return Links.host(url) + port + path + (url.query(percentEncoded: true).map { "?" + $0 } ?? "") + (url.fragment.map { "#" + $0 } ?? "")
    }
}

/// The library's file and the sites' icons, in the add-on's own folder.
public struct Store: Sendable {
    let folder: URL
    var file: URL { folder.appendingPathComponent("bookmarks.json") }
    var icons: URL { folder.appendingPathComponent("icons", isDirectory: true) }

    public init(folder: URL) { self.folder = folder }

    /// A file that can't be read is an error, never an empty library: saving over it would lose everything in it.
    public func load() throws -> Library {
        guard FileManager.default.fileExists(atPath: file.path) else { return Library() }
        return try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
    }

    public func save(_ library: Library) throws {
        try JSONEncoder().encode(library).write(to: file, options: .atomic)
    }

    private func icon(_ host: String) -> URL {
        // A host is letters, digits, dots and hyphens, or an address with colons; anything else can't name a file here.
        icons.appendingPathComponent(String(host.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." ? $0 : "_" }) + ".png")
    }

    /// The site's icon. Empty data means it was asked for lately and has none; nil that it's time to ask.
    public func readIcon(_ host: String, now: Date = Date()) -> Data? {
        guard let data = try? Data(contentsOf: icon(host)) else { return nil }
        let asked = try? icon(host).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return data.isEmpty && now.timeIntervalSince(asked ?? .distantPast) > 7 * 86_400 ? nil : data
    }

    public func saveIcon(_ data: Data, for host: String) throws {
        try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
        try data.write(to: icon(host), options: .atomic)
    }

    public func removeIcon(_ host: String) { try? FileManager.default.removeItem(at: icon(host)) }
}
