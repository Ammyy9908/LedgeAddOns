import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Shared by the Compress add-on and the Ledge iPhone app (iOS/Droplets/Views/Compress.swift): change both together.

public enum Compress {
    public enum Level: String, CaseIterable, Identifiable, Sendable {
        /// Still sharp on a big screen.
        case smaller
        /// For messages and email.
        case smallest

        public var id: String { rawValue }
        public var title: String { self == .smaller ? "Smaller" : "Smallest" }
        var maxPixels: Int { self == .smaller ? 2560 : 1600 }
        var quality: Double { self == .smaller ? 0.7 : 0.5 }
        var videoPreset: String { self == .smaller ? AVAssetExportPresetHEVC1920x1080 : AVAssetExportPreset1280x720 }
    }

    /// A smaller copy of the picture or video at `source` in `folder`. Nil when it isn't a picture or a video, or
    /// the copy wouldn't be smaller. The original is never changed.
    public static func file(at source: URL, level: Level, in folder: URL) async -> URL? {
        let output = isVideo(source) ? await video(source, level, in: folder) : picture(source, level, in: folder)
        guard let output else { return nil }
        if size(of: output) >= size(of: source) {
            try? FileManager.default.removeItem(at: output)
            return nil
        }
        return output
    }

    public static func isVideo(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }

    public static func size(of url: URL) -> Int64 {
        ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize).map(Int64.init) ?? 0
    }

    /// Smaller pixels and a lower quality; HEIC stays HEIC, see-through pictures stay PNG, the rest become JPEG.
    static func picture(_ source: URL, _ level: Level, in folder: URL) -> URL? {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              let type = CGImageSourceGetType(input).flatMap({ UTType($0 as String) }),
              let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), level.maxPixels)
              ] as CFDictionary) else { return nil }
        let target: UTType = type.conforms(to: .heic) ? .heic
            : (properties[kCGImagePropertyHasAlpha] as? Bool == true && !type.conforms(to: .jpeg)) ? .png : .jpeg
        let output = unique(source.deletingPathExtension().lastPathComponent + " smaller",
                            target == .jpeg ? "jpg" : target.preferredFilenameExtension ?? "jpg", in: folder)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, target.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: level.quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output : nil
    }

    static func video(_ source: URL, _ level: Level, in folder: URL) async -> URL? {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: level.videoPreset) else { return nil }
        let output = unique(source.deletingPathExtension().lastPathComponent + " smaller", "mp4", in: folder)
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { done.resume() }
        }
        return session.status == .completed ? output : nil
    }

    /// "Name.ext" in `folder`, or "Name 2.ext" and on when that's taken.
    static func unique(_ name: String, _ ext: String, in folder: URL) -> URL {
        var place = folder.appendingPathComponent(name).appendingPathExtension(ext)
        var number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            place = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(ext)
            number += 1
        }
        return place
    }
}
