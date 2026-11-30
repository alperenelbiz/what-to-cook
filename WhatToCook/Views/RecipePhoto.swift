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
            picture = nil
            picture = await Self.load(url, maxPixels: maxPixels)
        }
    }

    private struct Key: Hashable { let url: URL?; let version: Int }

    private nonisolated static func load(_ url: URL?, maxPixels: Int) async -> Image? {
        guard let url else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> Image? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return Image(decorative: cg, scale: 1)
        }.value
    }
}
