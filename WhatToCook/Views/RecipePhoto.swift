import SwiftUI
import ImageIO

/// A recipe photo, or the placeholder symbol (the recipe type's) when there is none or the file is missing or unreadable.
struct RecipePhoto: View {
    let url: URL?
    /// Shown while there is no picture.
    var placeholder = "fork.knife"
    /// Longest edge in pixels the picture is decoded at.
    let maxPixels: Int
    /// `AppModel.imageVersion`: the picture is loaded again when it changes (the file name stays the same).
    var version = 0
    @State private var picture: Image?

    var body: some View {
        // A cache hit is read here, so a recycled row never flashes the placeholder.
        let shown = picture ?? ThumbnailCache.get(cacheName)
        ZStack {
            Rectangle().fill(.quaternary)
            if let shown {
                shown.resizable().scaledToFill()
            } else {
                Image(systemName: placeholder).foregroundStyle(.secondary)
            }
        }
        .task(id: Key(url: url, version: version)) {
            let name = cacheName
            if let cached = ThumbnailCache.get(name) {
                picture = cached
                return
            }
            picture = nil
            if let cg = await Self.load(url, maxPixels: maxPixels), !Task.isCancelled {
                ThumbnailCache.set(cg, for: name)
                picture = Image(decorative: cg, scale: 1)
            }
        }
    }

    private var cacheName: NSString { "\(url?.path ?? "")|\(version)|\(maxPixels)" as NSString }

    private struct Key: Hashable { let url: URL?; let version: Int }

    private nonisolated static func load(_ url: URL?, maxPixels: Int) async -> CGImage? {
        guard let url else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
    }
}

/// Decoded thumbnails by file path, image version and pixel size, so a row that scrolls back in does not decode again.
private enum ThumbnailCache {
    private final class Box { let image: CGImage; init(_ i: CGImage) { image = i } }
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 600
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    static func get(_ name: NSString) -> Image? {
        cache.object(forKey: name).map { Image(decorative: $0.image, scale: 1) }
    }

    static func set(_ image: CGImage, for name: NSString) {
        cache.setObject(Box(image), forKey: name, cost: image.width * image.height * 4)
    }
}
