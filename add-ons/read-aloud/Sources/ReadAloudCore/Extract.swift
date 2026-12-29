import AppKit
import LedgeKit
import NaturalLanguage
import PDFKit

/// A title and the sentences under it, ready to read.
public struct Reading: Sendable, Equatable {
    public var title: String
    public var sentences: [String]
}

public struct ReadingProblem: LocalizedError, Equatable {
    public let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

public enum Extract {
    static let richTypes: [String: NSAttributedString.DocumentType] = [
        "rtf": .rtf, "rtfd": .rtfd, "docx": .officeOpenXML, "doc": .docFormat, "odt": .openDocument,
    ]
    static let plainTypes: Set<String> = ["txt", "text", "md", "markdown"]
    /// Far more than anyone listens to, and what keeps a huge file from filling memory.
    static let maximumFileBytes = 100_000_000

    // MARK: Files

    public static func file(_ url: URL) throws -> Reading {
        let name = url.lastPathComponent, type = url.pathExtension.lowercased()
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumFileBytes {
            throw ReadingProblem("\(name) is over 100 MB")
        }
        let text: String
        if type == "pdf" {
            guard let pdf = PDFDocument(url: url) else { throw ReadingProblem("Couldn't open \(name)") }
            text = try self.pdf(pdf, name: name)
        } else if let kind = richTypes[type] {
            guard let rich = try? NSAttributedString(url: url, options: [.documentType: kind], documentAttributes: nil) else {
                throw ReadingProblem("Couldn't open \(name)")
            }
            text = rich.string
        } else if plainTypes.contains(type) {
            var used = String.Encoding.utf8
            guard let plain = (try? String(contentsOf: url, usedEncoding: &used)) ?? (try? String(contentsOf: url, encoding: .utf8))
                    ?? (try? String(contentsOf: url, encoding: .windowsCP1252)) else {
                throw ReadingProblem("Couldn't open \(name)")
            }
            text = type.hasPrefix("m") ? markdown(plain) : plain
        } else {
            throw ReadingProblem("\(name) isn't a PDF, Word, RTF, text or Markdown file")
        }
        return try reading(url.deletingPathExtension().lastPathComponent, text, from: name)
    }

    static func pdf(_ pdf: PDFDocument, name: String) throws -> String {
        guard !pdf.isLocked else { throw ReadingProblem("\(name) needs a password") }
        // The last word of a page runs on into the next, unless the sentence ended.
        let text = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        guard text.contains(where: \.isLetter) else { throw ReadingProblem("\(name) has no text, only pictures of it") }
        return text
    }

    public static func pasted(_ text: String) throws -> Reading {
        let first = sentences(text).first ?? ""
        return try reading(first.count > 60 ? first.prefix(59) + "…" : first, text, from: "That")
    }

    static func reading(_ title: String, _ text: String, from name: String) throws -> Reading {
        let sentences = sentences(text)
        guard !sentences.isEmpty else { throw ReadingProblem("\(name) has nothing to read") }
        guard sentences.count <= Speech.maximumSentences, sentences.reduce(0, { $0 + $1.utf8.count }) <= Speech.maximumBytes else {
            throw ReadingProblem("\(name) is too long: about 12 hours is the most")
        }
        return Reading(title: title.isEmpty ? "Text" : String(title.prefix(200)), sentences: sentences)
    }

    // MARK: Links

    /// What came back from a link: a web page, or a file.
    public static func page(_ data: Data, type: String?, encoding: String?, url: URL) throws -> Reading {
        let site = url.host() ?? "The page"
        if type == "application/pdf" {
            guard let pdf = PDFDocument(data: data) else { throw ReadingProblem("Couldn't open the PDF from \(site)") }
            return try reading(url.deletingPathExtension().lastPathComponent, self.pdf(pdf, name: "The PDF"), from: "The PDF")
        }
        guard type == nil || type!.hasPrefix("text/") || type == "application/xhtml+xml" else {
            throw ReadingProblem("That link isn't a page with text")
        }
        let named = encoding.map { CFStringConvertEncodingToNSStringEncoding(CFStringConvertIANACharSetNameToEncoding($0 as CFString)) }
        let text = named.flatMap { String(data: data, encoding: .init(rawValue: $0)) } ?? String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252) ?? ""
        if type == "text/plain" || type == "text/markdown" { return try reading(url.lastPathComponent, markdown(text), from: site) }
        let body = article(text)
        // Under a paragraph or so, it's a sign-in wall or a page that a script fills in.
        guard body.count >= 200 else { throw ReadingProblem("Couldn't find the article on \(site)") }
        return try reading(title(text) ?? site, body, from: site)
    }

    static func title(_ html: String) -> String? {
        let found = first(#"<meta[^>]*property=["']og:title["'][^>]*content="([^"]*)""#, in: html)
            ?? first(#"<title[^>]*>(.*?)</title>"#, in: html)
        return found.map(plain).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The paragraphs, headings and list items of the page's main part, without its menus and footers.
    /// shortcut: patterns, not a browser, so a page with no paragraph tags or one built by scripts isn't read. Show it in
    /// a WKWebView and read that if those pages turn out to matter.
    static func article(_ html: String) -> String {
        var page = replace(#"<!--.*?-->"#, in: html, with: "")
        for tag in ["script", "style", "noscript", "svg", "nav", "footer", "aside", "form", "button", "figure", "template"] {
            page = replace("<\(tag)\\b[^>]*>.*?</\(tag)>", in: page, with: " ")
        }
        let parts = all(#"<article\b[^>]*>(.*?)</article>"#, in: page)
        let main = first(#"<main\b[^>]*>(.*)</main>"#, in: page)
        // The longest article, unless it's a small card beside the real text.
        let whole = main ?? page
        let part = parts.max { $0.count < $1.count }.flatMap { $0.count * 3 > whole.count ? $0 : nil } ?? whole
        let text = blocks(part).filter { !isMenu($0) }.map(plain).filter { !$0.isEmpty }.joined(separator: "\n\n")
        if text.count >= 200 { return text }
        // An older page, with line breaks for paragraphs: its longer runs of text.
        return replace(#"(?:<br\b[^>]*>\s*){2,}|</?(?:div|td|tr|table|section|body)\b[^>]*>"#, in: part, with: "\u{1}")
            .split(separator: "\u{1}").map(String.init).filter { !isMenu($0) }.map(plain).filter { $0.count >= 80 }.joined(separator: "\n\n")
    }

    private static func blocks(_ html: String) -> [String] {
        all(#"<(?:p|h[1-6]|li|blockquote|dd)\b[^>]*>(.*?)(?=</(?:p|h[1-6]|li|blockquote|dd|ul|ol)>|<(?:p|h[1-6]|li|ul|ol|blockquote|dd)\b)"#, in: html)
    }

    /// Mostly links, such as a row of tags or "Related".
    private static func isMenu(_ block: String) -> Bool {
        let links = all(#"<a\b[^>]*>(.*?)</a>"#, in: block).map { plain($0).count }.reduce(0, +)
        return Double(links) > 0.7 * Double(plain(block).count)
    }

    /// Without tags, with characters like &amp; and &#8217; turned back into themselves.
    static func plain(_ html: String) -> String {
        // A footnote's number would be read out in the middle of a sentence.
        var text = replace(#"<sup\b[^>]*>.*?</sup>"#, in: html, with: "")
        text = replace(#"</?(?:a|b|i|em|strong|span|code|u|s|small|mark|abbr|q|cite|sub|time|wbr|font|kbd|bdi)\b[^>]*>"#, in: text, with: "")
        text = replace(#"<[^>]*>"#, in: text, with: " ")
        let names = ["nbsp": " ", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”",
                     "mdash": "—", "ndash": "–", "hellip": "…", "eacute": "é", "pound": "£", "euro": "€", "deg": "°", "copy": "©", "shy": "", "amp": "&"]
        text = text.replacing(/&(#?)([xX]?)([0-9A-Za-z]+);/) { match in
            guard match.1 == "#" else { return names[String(match.2 + match.3)] ?? String(match.0) }
            return UInt32(match.3, radix: match.2.isEmpty ? 10 : 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Text

    static func markdown(_ text: String) -> String {
        var text = replace(#"\A---\n.*?\n---\n"#, in: text, with: "")
        text = replace(#"```.*?```"#, in: text, with: "")
        text = replace(#"!\[[^\]]*\]\([^)]*\)"#, in: text, with: "")
        text = replace(#"\[([^\]]*)\]\([^)]*\)"#, in: text, with: "$1")
        text = replace(#"(?m)^[ \t]*(?:#{1,6}|>|[-*+]|\d+\.)[ \t]+([^\n]*)$"#, in: text, with: "\n$1\n")
        text = replace(#"(?m)^[ \t]*(?:[-*_][ \t]*){3,}$"#, in: text, with: "")
        return replace(#"(\*\*|__|\*|`|~~)(?=\S)(.+?)(?<=\S)\1"#, in: text, with: "$2")
    }

    /// Sentences, with lines a page's width broke joined back together, and long ones split where a reader would breathe.
    public static func sentences(_ text: String) -> [String] {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00AD}", with: "")
        // "infor-\nmation"
        text = replace(#"(?<=\p{Ll})-\n(?=\p{Ll})"#, in: text, with: "")
        return replace(#"\n[ \t]*(?:\n[ \t]*)+|\x{2029}|\x{0C}"#, in: text, with: "\u{1}").split(separator: "\u{1}").flatMap { block in
            paragraphs(String(block)).flatMap { paragraph in
                let tokenizer = NLTokenizer(unit: .sentence)
                tokenizer.string = paragraph
                return tokenizer.tokens(for: paragraph.startIndex..<paragraph.endIndex).map { String(paragraph[$0]) }
            }
        }.flatMap(split).filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    /// Lines at least half as long as the rest were broken by the page; after a short line a new thing starts, as in a list
    /// or under a heading. A file with a line to each paragraph has long lines, each of them whole.
    private static func paragraphs(_ block: String) -> [String] {
        let lines = block.split(separator: "\n").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }
        // Nearly the longest: a PDF is one block, and may hold a table row wider than the page's text.
        let widths = lines.map(\.count).sorted(), width = widths.isEmpty ? 0 : widths[(widths.count - 1) * 9 / 10]
        guard (30...160).contains(width) else { return lines }
        var joined: [String] = [], previous = width
        for line in lines {
            if let last = joined.last, line.firstMatch(of: bullet) == nil, previous * 2 >= width || line.first?.isLowercase == true {
                joined[joined.count - 1] = last + " " + line
            } else { joined.append(line) }
            previous = line.count
        }
        return joined
    }

    private static var bullet: Regex<Substring> { /^[-–•▪◦*·][ \t]+/ }

    static let longest = 300

    private static func split(_ sentence: String) -> [String] {
        var rest = Substring(sentence.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacing(bullet, with: "")), parts: [String] = []
        while rest.count > longest {
            let head = rest.prefix(longest)
            let end = head.lastIndex { ";:—".contains($0) }.flatMap { head.distance(from: head.startIndex, to: $0) > 80 ? $0 : nil }
                ?? head.lastIndex { ",،、，".contains($0) }.flatMap { head.distance(from: head.startIndex, to: $0) > 80 ? $0 : nil }
                ?? head.lastIndex(of: " ") ?? head.index(before: head.endIndex)
            parts.append(rest[...end].trimmingCharacters(in: .whitespaces))
            rest = rest[rest.index(after: end)...].drop { $0 == " " }
        }
        return rest.isEmpty ? parts : parts + [String(rest)]
    }

    // MARK: Patterns

    private static func pattern(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }
    private static func replace(_ find: String, in text: String, with new: String) -> String {
        pattern(find)?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: new) ?? text
    }
    private static func all(_ find: String, in text: String) -> [String] {
        (pattern(find)?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
    private static func first(_ find: String, in text: String) -> String? { all(find, in: text).first }
}
