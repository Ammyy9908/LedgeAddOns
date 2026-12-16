import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CompressCore

func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A JPEG of random coloured noise, which compresses badly, like a detailed photo.
func photo(width: Int, height: Int, quality: Double = 0.95, in folder: URL) -> URL {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<(width * height * 4) { pixels[i] = UInt8.random(in: 0...255) }
    let url = folder.appendingPathComponent("Photo.jpg")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    CGImageDestinationFinalize(destination)
    return url
}

func pixelWidth(_ url: URL) -> Int? {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)
    return (source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any])?[kCGImagePropertyPixelWidth] as? Int
}

@Test func makesABigPhotoSmallerAndNarrower() async throws {
    let here = try folder()
    let source = photo(width: 4000, height: 3000, in: here)
    let smaller = try #require(await Compress.file(at: source, level: .smaller, in: here))
    #expect(smaller.lastPathComponent == "Photo smaller.jpg")
    #expect(pixelWidth(smaller) == 2560)
    let smallest = try #require(await Compress.file(at: source, level: .smallest, in: here))
    #expect(smallest.lastPathComponent == "Photo smaller 2.jpg")
    #expect(pixelWidth(smallest) == 1600)
    #expect(Compress.size(of: smallest) < Compress.size(of: smaller) && Compress.size(of: smaller) < Compress.size(of: source))
}

@Test func leavesNothingWhenTheCopyWouldntBeSmaller() async throws {
    let here = try folder()
    // Small and already low quality: a copy at Smaller's quality only grows.
    let tiny = photo(width: 64, height: 64, quality: 0.2, in: here)
    #expect(await Compress.file(at: tiny, level: .smaller, in: here) == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: here.path) == ["Photo.jpg"])
}

@Test func skipsFilesThatArentPicturesOrVideos() async throws {
    let here = try folder()
    let text = here.appendingPathComponent("notes.txt")
    try "hello".write(to: text, atomically: true, encoding: .utf8)
    #expect(await Compress.file(at: text, level: .smaller, in: here) == nil)
}

@Test func makesAVideoSmaller() async throws {
    let here = try folder()
    let source = here.appendingPathComponent("Clip.mov")
    try await writeNoiseVideo(to: source, width: 1920, height: 1080, frames: 30)
    let made = try #require(await Compress.file(at: source, level: .smallest, in: here))
    #expect(made.lastPathComponent == "Clip smaller.mp4")
    let track = try #require(try await AVURLAsset(url: made).loadTracks(withMediaType: .video).first)
    #expect(try await track.load(.naturalSize).width == 1280)
}

/// A second of random noise at 30 fps, in ProRes so it starts out big.
func writeNoiseVideo(to url: URL, width: Int, height: Int, frames: Int) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.proRes422, AVVideoWidthKey: width, AVVideoHeightKey: height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<frames {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let bytes = CVPixelBufferGetBaseAddress(buffer!)!.assumingMemoryBound(to: UInt8.self)
        for i in 0..<(CVPixelBufferGetBytesPerRow(buffer!) * height) { bytes[i] = UInt8.random(in: 0...255) }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
    }
    input.markAsFinished()
    await writer.finishWriting()
}
