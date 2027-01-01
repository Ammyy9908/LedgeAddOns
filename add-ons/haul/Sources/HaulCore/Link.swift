import Foundation

public enum Link {
    /// YouTube isn't supported. yt-dlp's own switch isn't enough: it still contacts YouTube before giving up, so these
    /// are refused before it runs.
    static let refused = ["youtube.com", "youtu.be", "youtube-nocookie.com", "youtubekids.com", "googlevideo.com"]

    public static func isYouTube(_ url: URL) -> Bool {
        var host = url.host()?.lowercased() ?? ""
        while host.hasSuffix(".") { host.removeLast() }
        return refused.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The web address in what someone pasted, on its own or as the first word that is one.
    public static func find(in text: String?) -> URL? {
        (text ?? "").prefix(10_000).split(whereSeparator: \.isWhitespace).lazy.compactMap { word in
            guard let url = URL(string: String(word)), isWeb(url) else { return nil }
            return url
        }.first
    }

    public static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && url.host()?.isEmpty == false && url.absoluteString.count <= 4096
    }

    /// "vimeo.com", for the page.
    static func site(_ url: URL) -> String {
        let host = url.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
