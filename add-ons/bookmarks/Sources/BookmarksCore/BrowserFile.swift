import Foundation

/// The bookmarks file every browser reads and writes: nested lists in old HTML.
public enum BrowserFile {
    /// The browsers' own top folders, which only say where a bookmark was shown.
    private static let roots: Set<String> = [
        "bookmarks", "bookmarks bar", "bookmarks toolbar", "bookmarks menu", "other bookmarks", "mobile bookmarks", "favorites", "favourites",
        "favorites bar", "favourites bar", "other favorites", "other favourites", "reading list", "unsorted bookmarks",
    ]

    /// The web links in the file with their names, and the innermost folder each was in.
    public static func read(_ html: String) -> [Bookmark] {
        var found: [Bookmark] = []
        var folders: [String?] = []
        var next: String?
        let tag = /<(\/?)(DL|H3|A)\b((?:"[^"]*"|'[^']*'|[^>"'])*)>([^<]*)/.ignoresCase()
        for match in html.matches(of: tag) {
            let isEnd = !match.1.isEmpty
            let text = unescape(String(match.4)).trimmingCharacters(in: .whitespacesAndNewlines)
            switch (match.2.uppercased(), isEnd) {
            case ("H3", false): next = text
            case ("DL", false):
                folders.append(next)
                next = nil
            case ("DL", true): _ = folders.popLast()
            case ("A", false):
                guard let link = attribute("HREF", in: String(match.3)), let url = URL(string: link), Links.isWeb(url), link.count <= 4096 else { continue }
                let folder = folders.last { $0?.isEmpty == false } ?? nil
                let added = attribute("ADD_DATE", in: String(match.3)).flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
                found.append(Bookmark(url: Links.clean(url), name: text.isEmpty ? Links.name(for: url) : Links.trimmed(text),
                                      folder: folder.flatMap { roots.contains($0.lowercased()) ? nil : $0 }, added: added ?? Date()))
            default: break
            }
        }
        return found
    }

    public static func write(_ library: Library) -> String {
        func lines(_ marks: [Bookmark], _ indent: String) -> String {
            marks.map { "\(indent)<DT><A HREF=\"\(escape($0.url.absoluteString))\" ADD_DATE=\"\(Int($0.added.timeIntervalSince1970))\">\(escape($0.name))</A>\n" }.joined()
        }
        var html = """
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
            <TITLE>Bookmarks</TITLE>
            <H1>Bookmarks</H1>
            <DL><p>

            """
        for folder in library.folders {
            html += "    <DT><H3>\(escape(folder))</H3>\n    <DL><p>\n"
            html += lines(library.bookmarks.filter { $0.folder == folder }, "        ") + "    </DL><p>\n"
        }
        return html + lines(library.bookmarks.filter { $0.folder == nil }, "    ") + "</DL><p>\n"
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let regex = try? Regex("(?i)(?:^|\\s)\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"), let match = try? regex.firstMatch(in: tag) else { return nil }
        return (match.output[1].substring ?? match.output[2].substring).map { unescape(String($0)) }
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—", "middot": "·",
                     "hellip": "…", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”", "copy": "©", "reg": "®", "trade": "™"]
        return text.replacing(/&(#[xX]?[0-9a-fA-F]+|[A-Za-z]+);/) { match in
            let code = match.1
            guard code.hasPrefix("#") else { return named[code.lowercased()] ?? String(match.0) }
            let number = code.dropFirst()
            let value = number.first?.lowercased() == "x" ? UInt32(number.dropFirst(), radix: 16) : UInt32(number)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.0)
        }
    }
}
