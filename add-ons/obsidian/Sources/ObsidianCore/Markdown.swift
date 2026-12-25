import Foundation

public enum Markdown {
    /// Obsidian's properties, the block between `---` lines a file can start with, apart from the note under it.
    public static func split(_ text: String) -> (properties: String, body: String) {
        guard let match = text.firstMatch(of: /\A---[ \t]*\r?\n(?:[^\n]*\n)*?---[ \t]*(?:\r?\n|\z)/.matchingSemantics(.unicodeScalar)) else { return ("", text) }
        return (String(text[match.range]), String(text[match.range.upperBound...]))
    }

    /// The first line with words in it that isn't the title again.
    public static func preview(_ text: String, title: String) -> String? {
        for line in split(text).body.split(whereSeparator: \.isNewline) {
            let words = words(line.replacing(/^\s*(?:[-*+] (?:\[.\] )?|\d+\. |> |#+ )+/, with: ""))
            if !words.isEmpty, words != title, words.contains(where: { $0.isLetter || $0.isNumber }) { return String(words.prefix(120)) }
        }
        return nil
    }

    /// A file name from a note's first line, without what Obsidian won't have in a name or a link.
    public static func fileName(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        let plain = words(line.replacing(/^\s*(?:[-*+] (?:\[.\] )?|#+ |> )+/, with: ""))
            .filter { !"*\"\\/<>:|?#^[]".contains($0) && !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        let name = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60)
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Untitled" : name
    }

    /// Markdown's marks taken off: bold, code, and links down to their words.
    static func words(_ line: some StringProtocol) -> String {
        String(line).replacing(/!?\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/) { $0.1 }
            .replacing(/!?\[([^\]]*)\]\([^)]*\)/) { $0.1 }
            .replacing(/\*\*|__|~~|==|`/, with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}
