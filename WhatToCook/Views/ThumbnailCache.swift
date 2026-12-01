import Foundation
import ImageIO

/// Decoded thumbnails by name (file path, image version and pixel size), so a row that scrolls back in does not decode
/// again. Each image keeps the content modification date of its file at the time it was decoded: a lookup with another
/// date, or for a file that is gone, is a miss, so a photo changed behind the app's back (or after an image version
/// started again at 0) is never shown stale.
nonisolated final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private final class Box {
        let image: CGImage
        let modified: Date
        init(_ image: CGImage, _ modified: Date) { self.image = image; self.modified = modified }
    }

    private let cache: NSCache<NSString, Box>

    init(countLimit: Int = 600, totalCostLimit: Int = 64 * 1024 * 1024) {
        cache = NSCache<NSString, Box>()
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimit
    }

    /// The content modification date of `url`; nil when the file is missing or cannot be read.
    static func modified(_ url: URL?) -> Date? {
        guard var url else { return nil }
        // A URL caches the values it fetched: a long-lived one would keep reporting the first date.
        url.removeAllCachedResourceValues()
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// The cached image when it was decoded from a file with this modification date (`modified`: nil, a missing file,
    /// is always a miss). A stale entry is dropped.
    func get(_ name: String, modified: Date?) -> CGImage? {
        let key = name as NSString
        guard let box = cache.object(forKey: key) else { return nil }
        guard let modified, box.modified == modified else {
            cache.removeObject(forKey: key)
            return nil
        }
        return box.image
    }

    func set(_ image: CGImage, modified: Date, for name: String) {
        cache.setObject(Box(image, modified), forKey: name as NSString, cost: image.width * image.height * 4)
    }

    func removeAll() { cache.removeAllObjects() }
}
