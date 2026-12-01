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
        ZStack {
            Rectangle().fill(.quaternary)
            if let picture {
                picture.resizable().scaledToFill()
            } else {
                Image(systemName: placeholder).foregroundStyle(.secondary)
            }
        }
        .task(id: Key(url: url, version: version)) {
            let key = ThumbnailKey(path: url?.path, version: version, maxPixels: maxPixels)
            if let cached = ThumbnailCache.get(key) {
                picture = Image(decorative: cached, scale: 1)
                return
            }
            picture = nil
            if let cg = await Self.load(url, maxPixels: maxPixels) {
                ThumbnailCache.set(cg, for: key)
                picture = Image(decorative: cg, scale: 1)
            }
        }
    }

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
private nonisolated struct ThumbnailKey: Hashable {
    let path: String?
    let version: Int
    let maxPixels: Int
}

private enum ThumbnailCache {
    private final class Box { let key: ThumbnailKey; let image: CGImage; init(_ k: ThumbnailKey, _ i: CGImage) { key = k; image = i } }
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 600
        return cache
    }()

    private static func name(_ key: ThumbnailKey) -> NSString {
        "\(key.path ?? "")|\(key.version)|\(key.maxPixels)" as NSString
    }

    static func get(_ key: ThumbnailKey) -> CGImage? { cache.object(forKey: name(key))?.image }

    static func set(_ image: CGImage, for key: ThumbnailKey) { cache.setObject(Box(key, image), forKey: name(key)) }
}
