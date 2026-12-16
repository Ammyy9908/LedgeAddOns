import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum CutOut {
    /// The picture's subjects on a transparent background, cropped to them, as PNG. Nil when it isn't a picture or
    /// Vision finds no subject. Vision does the work on this Mac.
    public static func png(at url: URL) throws -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let mask = request.results?.first, !mask.allInstances.isEmpty else { return nil }
        let buffer = try mask.generateMaskedImage(ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: true)
        let picture = CIImage(cvPixelBuffer: buffer)
        guard let cut = CIContext().createCGImage(picture, from: picture.extent) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cut, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Where a cut-out of `original` goes in `folder`: "Name cut out.png", numbered when that's taken.
    public static func destination(for original: URL, in folder: URL, exists: (URL) -> Bool) -> URL {
        let name = original.deletingPathExtension().lastPathComponent
        var place = folder.appendingPathComponent("\(name) cut out.png")
        var number = 2
        while exists(place) {
            place = folder.appendingPathComponent("\(name) cut out \(number).png")
            number += 1
        }
        return place
    }
}
