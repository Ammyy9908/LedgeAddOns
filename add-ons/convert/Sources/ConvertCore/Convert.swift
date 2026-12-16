import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Shared by the Convert add-on and the Ledge iPhone app (iOS/Droplets/Views/Convert.swift): change both together.

public enum Convert {
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        case jpeg, png, heic, pdf

        public var id: String { rawValue }
        public var title: String { rawValue.uppercased() }
        public var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
        var type: UTType { switch self { case .jpeg: .jpeg; case .png: .png; case .heic: .heic; case .pdf: .pdf } }
    }

    /// Writes the pictures at `sources` as `format` into `folder`: one file each, or one PDF with a page each.
    /// Files that aren't pictures are skipped. Originals are never changed.
    public static func pictures(_ sources: [URL], to format: Format, in folder: URL) -> [URL] {
        if format == .pdf {
            let name = sources.count == 1 ? base(of: sources[0]) : "Pictures"
            return pdf(from: sources, at: unique(name, format.fileExtension, in: folder)).map { [$0] } ?? []
        }
        return sources.compactMap { source in
            guard let image = upright(source) else { return nil }
            // JPEG has no transparency: put see-through pictures on white rather than black.
            let picture = format == .jpeg ? onWhite(image) ?? image : image
            let output = unique(base(of: source), format.fileExtension, in: folder)
            guard let destination = CGImageDestinationCreateWithURL(output as CFURL, format.type.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, picture, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            return CGImageDestinationFinalize(destination) ? output : nil
        }
    }

    /// One page per picture, each fitted to the size of an A4 page's long side. Pictures go in as JPEG, which a PDF
    /// keeps as it is, at up to A4 at 300 dpi: drawn as raw pixels, two photos made a PDF of 26 MB.
    static func pdf(from sources: [URL], at output: URL) -> URL? {
        let images = sources.compactMap { upright($0, maxPixels: 3508) }.compactMap(asJPEG)
        guard !images.isEmpty, let context = CGContext(output as CFURL, mediaBox: nil, nil) else { return nil }
        for image in images {
            let scale = 842 / CGFloat(max(image.width, image.height))
            var page = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.beginPage(mediaBox: &page)
            context.interpolationQuality = .high
            context.draw(image, in: page)
            context.endPage()
        }
        context.closePDF()
        return output
    }

    /// The same picture, backed by JPEG data, so a PDF stores it compressed.
    static func asJPEG(_ image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, onWhite(image) ?? image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let source = CGImageSourceCreateWithData(data, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// The picture turned the way it's meant to be seen, at most `maxPixels` on its long side (full size by default);
    /// nil when the file isn't a picture.
    static func upright(_ url: URL, maxPixels: Int = .max) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), maxPixels)
        ] as CFDictionary)
    }

    static func onWhite(_ image: CGImage) -> CGImage? {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipLast, image.alphaInfo != .noneSkipFirst,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(frame)
        context.draw(image, in: frame)
        return context.makeImage()
    }

    static func base(of url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    /// "Name.ext" in `folder`, or "Name 2.ext" and on when that's taken.
    public static func unique(_ name: String, _ ext: String, in folder: URL) -> URL {
        var place = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            place = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(ext)
            number += 1
        }
        return place
    }
}
