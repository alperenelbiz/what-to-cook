import CoreGraphics
import Foundation
import Testing
@testable import WhatToCook

struct ThumbnailCacheTests {
    private func image() -> CGImage {
        let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    private let date = Date(timeIntervalSince1970: 1_796_119_200)

    @Test func sameDateHits() {
        let cache = ThumbnailCache()
        cache.set(image(), modified: date, for: "a|0|192")
        #expect(cache.get("a|0|192", modified: date) != nil)
    }

    @Test func otherDateMissesAndDropsTheEntry() {
        let cache = ThumbnailCache()
        cache.set(image(), modified: date, for: "a|0|192")
        #expect(cache.get("a|0|192", modified: date.addingTimeInterval(1)) == nil)
        // Dropped: the old date does not hit again.
        #expect(cache.get("a|0|192", modified: date) == nil)
    }

    @Test func missingFileIsAMiss() {
        let cache = ThumbnailCache()
        cache.set(image(), modified: date, for: "a|0|192")
        #expect(cache.get("a|0|192", modified: nil) == nil)
        #expect(ThumbnailCache.modified(URL(fileURLWithPath: "/nonexistent/photo.jpg")) == nil)
        #expect(ThumbnailCache.modified(nil) == nil)
    }

    @Test func realFileDateChangeIsSeen() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "thumb-\(UUID().uuidString).jpg")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = ThumbnailCache()
        let before = try #require(ThumbnailCache.modified(file))
        cache.set(image(), modified: before, for: "f")
        #expect(cache.get("f", modified: ThumbnailCache.modified(file)) != nil)
        try FileManager.default.setAttributes([.modificationDate: before.addingTimeInterval(60)], ofItemAtPath: file.path)
        #expect(cache.get("f", modified: ThumbnailCache.modified(file)) == nil)
    }

    @Test func removeAllEmptiesTheCache() {
        let cache = ThumbnailCache()
        cache.set(image(), modified: date, for: "a")
        cache.removeAll()
        #expect(cache.get("a", modified: date) == nil)
    }
}
