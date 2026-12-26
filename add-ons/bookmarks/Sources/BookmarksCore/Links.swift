import Foundation

/// Turning what people paste and drop into a link worth keeping, and a short name for it.
public enum Links {
    /// Added to links by ads, newsletters and share buttons. `ref` is left alone: GitHub, for one, uses it to say what to show.
    static let tracking: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid", "li_fat_id", "igshid", "igsh",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "mkt_tok", "vero_id", "vero_conv", "oly_enc_id", "oly_anon_id",
        "ref_src", "ref_url", "s_cid", "_openstat", "srsltid",
    ]

    /// The link without tracking parameters. The rest of the address is kept exactly as it was.
    public static func clean(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let items = parts.percentEncodedQueryItems else { return url }
        let kept = items.filter { item in
            let name = item.name.lowercased()
            return !name.hasPrefix("utm_") && !tracking.contains(name)
        }
        guard kept.count < items.count else { return url }
        parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    /// A web address from typed or pasted text. "figma.com" counts; a sentence or a file doesn't.
    public static func read(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 4096, !text.contains(where: \.isWhitespace) else { return nil }
        let hasScheme = text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil
        guard let url = URL(string: hasScheme ? text : "https://" + text), isWeb(url), let host = url.host else { return nil }
        // Without a scheme it has to look like a site, not a word or an address to mail.
        guard hasScheme || (host.contains(".") && !host.hasPrefix(".") && !host.hasSuffix(".") && url.user == nil) else { return nil }
        return url
    }

    public static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && url.host?.isEmpty == false
    }

    /// The site, without "www.".
    public static func host(_ url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "Figma" for figma.com, until the page says what it's called.
    public static func name(for url: URL) -> String {
        let parts = host(url).split(separator: ".")
        // An address in numbers has no name in it.
        guard parts.count > 1, parts.contains(where: { $0.contains(where: \.isLetter) }) else { return trimmed(host(url)) }
        let isCountryCode = parts.count > 2 && (parts.last?.count == 2) && ["co", "com", "org", "ac", "gov", "net"].contains(String(parts[parts.count - 2]))
        let word = parts[parts.count - (isCountryCode ? 3 : 2)]
        return trimmed(word.prefix(1).uppercased() + word.dropFirst())
    }

    /// A page's title cut to a name. A front page's "Figma: the collaborative design tool" is just "Figma".
    public static func name(from title: String, for url: URL) -> String? {
        var title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if url.path.isEmpty || url.path == "/", let end = title.range(of: #"\s+[|–—·•-]\s+|:\s+"#, options: .regularExpression)?.lowerBound {
            title = String(title[..<end])
        }
        title = trimmed(title)
        return title.isEmpty ? nil : title
    }

    static func trimmed(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }
}
