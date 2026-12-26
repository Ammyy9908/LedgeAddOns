import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What a site's own page says about it: its name, and where its icons are.
public struct SitePage: Sendable, Equatable {
    public var name: String?
    /// Best first, ending with where sites keep one without saying so.
    public var icons: [URL]

    public init(html: String, at page: URL) {
        var titles: [String: String] = [:]
        var icons: [(url: URL, score: Int)] = []
        for match in html.matches(of: /<(meta|link)\b((?:"[^"]*"|'[^']*'|[^>"'])*)>/.ignoresCase()) {
            let attributes = Self.attributes(String(match.2))
            if match.1.lowercased() == "meta" {
                if let key = attributes["property"] ?? attributes["name"], let content = attributes["content"], !content.isEmpty {
                    titles[key.lowercased()] = titles[key.lowercased()] ?? content
                }
                continue
            }
            let kinds = Set((attributes["rel"] ?? "").lowercased().split(separator: " "))
            guard let link = attributes["href"], let url = URL(string: link, relativeTo: page)?.absoluteURL, Links.isWeb(url),
                  // Drawings aren't read, only pictures.
                  attributes["type"]?.contains("svg") != true, url.pathExtension.lowercased() != "svg" else { continue }
            let size = attributes["sizes"].flatMap { Int($0.prefix { $0.isNumber }) } ?? 0
            if !kinds.isDisjoint(with: ["apple-touch-icon", "apple-touch-icon-precomposed"]) {
                icons.append((url, 1000))
            } else if kinds.contains("icon") {
                icons.append((url, min(size, 512)))
            }
        }
        let title = html.firstMatch(of: /<title\b[^>]*>([^<]*)<\/title>/.ignoresCase()).map { BrowserFile.unescape(String($0.1)) }
        let isFront = page.path.isEmpty || page.path == "/"
        let said = isFront ? [titles["og:site_name"], titles["application-name"], title, titles["og:title"]] : [titles["og:title"], title]
        name = said.lazy.compactMap { $0.flatMap { Links.name(from: $0, for: page) } }.first
        let usual = ["/apple-touch-icon.png", "/favicon.ico"].compactMap { URL(string: $0, relativeTo: page)?.absoluteURL }
        var seen = Set<URL>()
        self.icons = (icons.sorted { $0.score > $1.score }.prefix(4).map(\.url) + usual).filter { seen.insert($0).inserted }
    }

    private static func attributes(_ tag: String) -> [String: String] {
        var all: [String: String] = [:]
        for match in tag.matches(of: /([A-Za-z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/) {
            let value = match.2 ?? match.3 ?? match.4 ?? ""
            all[match.1.lowercased()] = BrowserFile.unescape(String(value))
        }
        return all
    }

    /// The notch is black, so a dark logo with nothing behind it would vanish: it gets a white plate.
    private static func onPlateIfDark(_ image: CGImage) -> CGImage {
        let side = max(image.width, image.height)
        guard let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        let whole = CGRect(x: (side - image.width) / 2, y: (side - image.height) / 2, width: image.width, height: image.height)
        canvas.draw(image, in: whole)
        guard let pixels = canvas.data?.bindMemory(to: UInt8.self, capacity: side * side * 4) else { return image }
        var light = 0.0, solid = 0.0
        for index in 0..<side * side {
            let pixel = pixels + index * 4
            // Premultiplied, so a clear pixel adds nothing to either.
            light += Double(max(pixel[0], pixel[1], pixel[2])) / 255
            solid += Double(pixel[3]) / 255
        }
        guard solid > 0, solid < Double(side * side) * 0.9, light / solid < 0.4 else { return image }
        canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: side, height: side))
        canvas.draw(image, in: whole.insetBy(dx: CGFloat(side) * 0.1, dy: CGFloat(side) * 0.1))
        return canvas.makeImage() ?? image
    }

    /// The picture as a small PNG that fits on a tile, or nil when it isn't a picture.
    public static func tileIcon(_ data: Data, limit: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        // An .ico holds the same picture in several sizes.
        let widths = (0..<min(CGImageSourceGetCount(source), 20)).map { index -> Int in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        }
        guard let widest = widths.max(), (8...4096).contains(widest), let index = widths.firstIndex(of: widest) else { return nil }
        for side in [44, 32, 22] {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
            let png = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(out, onPlateIfDark(image), nil)
            if CGImageDestinationFinalize(out), png.length <= limit { return png as Data }
        }
        return nil
    }
}
