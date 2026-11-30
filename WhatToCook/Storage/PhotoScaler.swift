import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum PhotoScalerError: Error, Equatable {
    /// The data is not an image ImageIO reads.
    case unreadable
    /// The JPEG could not be written.
    case notEncoded
}

/// Scales a photo for a recipe (spec 6.5): long edge 1600 px, JPEG quality 0.8. ImageIO only, so the same code runs on
/// the Mac and the iPhone. The camera's orientation is applied to the pixels; metadata (location, camera) is not copied.
nonisolated enum PhotoScaler {
    static func jpeg(from data: Data, longEdge: CGFloat = 1600, quality: CGFloat = 0.8) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw PhotoScalerError.unreadable
        }
        // A smaller photo is never made larger.
        let maxPixelSize = min(Int(longEdge.rounded()), max(width, height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PhotoScalerError.unreadable
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoScalerError.notEncoded
        }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoScalerError.notEncoded }
        return output as Data
    }
}
