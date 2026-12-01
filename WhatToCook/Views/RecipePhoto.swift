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
        let shown = picture ?? ThumbnailCache.shared.get(cacheName, modified: ThumbnailCache.modified(url))
            .map { Image(decorative: $0, scale: 1) }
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
            // The date is read before the decode: a file that changes meanwhile is decoded again at the next lookup.
            let modified = ThumbnailCache.modified(url)
            if let cached = ThumbnailCache.shared.get(name, modified: modified) {
                picture = Image(decorative: cached, scale: 1)
                return
            }
            picture = nil
            if let modified, let cg = await Self.load(url, maxPixels: maxPixels), !Task.isCancelled {
                ThumbnailCache.shared.set(cg, modified: modified, for: name)
                picture = Image(decorative: cg, scale: 1)
            }
        }
    }

    private var cacheName: String { "\(url?.path ?? "")|\(version)|\(maxPixels)" }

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
