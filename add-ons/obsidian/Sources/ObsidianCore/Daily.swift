import Foundation

/// Where Obsidian keeps today's daily note, from the vault's own settings for it.
public struct Daily: Sendable, Equatable {
    public var folder = "", format = "YYYY-MM-DD", template = ""

    public init(in vault: Vault) {
        struct Saved: Decodable { let folder: String?; let format: String?; let template: String? }
        let file = vault.root.appendingPathComponent(".obsidian/daily-notes.json")
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        folder = (saved.folder ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if let format = saved.format, !format.isEmpty { self.format = format }
        template = saved.template ?? ""
    }

    /// The note's path, or nil for a date format this can't write.
    public func path(on date: Date, calendar: Calendar = .current) -> String? {
        guard let name = Self.write(date, as: format, calendar: calendar), !name.isEmpty else { return nil }
        return (folder.isEmpty ? "" : folder + "/") + name + ".md"
    }

    /// What Obsidian would start the note with: its template, with the title, date and time filled in.
    public func start(in vault: Vault, title: String, on date: Date, calendar: Calendar = .current) -> String {
        guard !template.isEmpty, let text = try? vault.read(template.lowercased().hasSuffix(".md") ? template : template + ".md") else { return "" }
        return text.replacing(/\{\{\s*(title|date|time)\s*(?::([^}]*))?\}\}/.ignoresCase()) { match in
            let kind = match.1.lowercased()
            if kind == "title" { return title }
            return Self.write(date, as: match.2.map(String.init) ?? (kind == "date" ? "YYYY-MM-DD" : "HH:mm"), calendar: calendar) ?? String(match.0)
        }
    }

    /// Obsidian writes dates with Moment's letters, which aren't macOS's. Nil for one not known here, rather than
    /// a note under the wrong name.
    static func write(_ date: Date, as format: String, calendar: Calendar) -> String? {
        let known = ["YYYY": "yyyy", "YY": "yy", "MMMM": "MMMM", "MMM": "MMM", "MM": "MM", "M": "M", "DD": "dd", "D": "d", "dddd": "EEEE",
                     "ddd": "EEE", "HH": "HH", "H": "H", "hh": "hh", "h": "h", "mm": "mm", "m": "m", "ss": "ss", "s": "s", "A": "a", "Q": "Q"]
        let writer = DateFormatter()
        writer.locale = Locale(identifier: "en_US_POSIX")
        writer.timeZone = calendar.timeZone
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        var result = ""
        for match in format.matches(of: /\[([^\]]*)\]|Do|([A-Za-z])\2*|[^A-Za-z\[]+|\[/) {
            let token = String(match.0)
            if let literal = match.1 { result += literal }
            else if let letters = known[token] {
                writer.dateFormat = letters
                result += writer.string(from: date)
            } else if token == "Do" {
                let day = calendar.component(.day, from: date)
                result += "\(day)" + ((11...13).contains(day) ? "th" : [1: "st", 2: "nd", 3: "rd"][day % 10] ?? "th")
            } else if token == "WW" || token == "W" {
                let week = iso.component(.weekOfYear, from: date)
                result += token == "WW" && week < 10 ? "0\(week)" : "\(week)"
            } else if token == "GGGG" { result += String(iso.component(.yearForWeekOfYear, from: date)) }
            else if token.contains(where: \.isLetter) { return nil }
            else { result += token }
        }
        return result
    }
}
