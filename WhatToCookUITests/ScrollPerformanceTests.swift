import XCTest
import ImageIO
import UniformTypeIdentifiers

/// Scroll hitch measurement on a generated folder (~400 recipes with photos, ~370 ingredients).
/// Slow and it takes the pointer, so it is skipped unless `WTC_SCROLL=1` is set:
/// `TEST_RUNNER_WTC_SCROLL=1 xcodebuild test -scheme WhatToCookUI -destination 'platform=macOS' -only-testing WhatToCookUITests/ScrollPerformanceTests`
final class ScrollPerformanceTests: XCTestCase {
    private static let recipeCount = 400
    private static let ingredientCount = 370

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WTC_SCROLL"] == "1", "set TEST_RUNNER_WTC_SCROLL=1 to run")
        continueAfterFailure = false
    }

    // `measure` records one set of metrics per test method, so each screen is its own test.
    func testScrollPantry() throws {
        let app = try launchOnGeneratedFolder()
        app.outlines.staticTexts["Kiler"].firstMatch.click()
        XCTAssertTrue(app.checkBoxes.firstMatch.waitForExistence(timeout: 60))
        measureScroll(app)
    }

    func testScrollRecipes() throws {
        let app = try launchOnGeneratedFolder()
        XCTAssertTrue(app.staticTexts["Hemen yapabilirsin"].waitForExistence(timeout: 60)
                      || app.staticTexts["Biraz eksik"].waitForExistence(timeout: 60))
        measureScroll(app)
    }

    private func measureScroll(_ app: XCUIApplication) {
        // The detail pane holds the second scroll view; the first scroll view in the window is the list or the grid.
        let target = app.scrollViews.firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            for _ in 0..<4 { target.swipeUp(velocity: .fast) }
            for _ in 0..<4 { target.swipeDown(velocity: .fast) }
        }
    }

    private func launchOnGeneratedFolder() throws -> XCUIApplication {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("wtc-scroll-\(UUID().uuidString)")
        let folder = store.appendingPathComponent("folder")
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Fixtures", withExtension: nil))
        let basic = fixtures.appendingPathComponent("folder-basic")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("recipes"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("images"), withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: store) }

        let categories = ["protein", "carb", "vegetable", "fruit", "spice", "oilSauce", "dairy", "other"]
        var ingredients: [[String: Any]] = []
        var pantryItems: [String: Any] = [:]
        var ids: [String] = []
        for i in 0..<Self.ingredientCount {
            let id = UUID().uuidString
            ids.append(id)
            ingredients.append(["id": id, "name": "Malzeme \(i)", "category": categories[i % categories.count],
                                "changed": "2026-11-01T10:00:00Z"])
            if i % 3 != 0 { pantryItems[id] = ["present": true, "changed": "2026-11-01T10:00:00Z"] }
        }
        try write(["version": 1, "ingredients": ingredients], to: folder.appendingPathComponent("ingredients.json"))
        try write(["version": 1, "items": pantryItems], to: folder.appendingPathComponent("pantry.json"))

        let template = try Data(contentsOf: basic.appendingPathComponent("recipes/7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e01.json"))
        let types = ["soup", "main", "starter", "salad", "dessert", "breakfast", "other"]
        let jpeg = try Self.makeJPEG()
        for r in 0..<Self.recipeCount {
            var recipe = try XCTUnwrap(JSONSerialization.jsonObject(with: template) as? [String: Any])
            let id = UUID().uuidString
            recipe["id"] = id
            recipe["name"] = "Tarif \(r)"
            recipe["type"] = types[r % types.count]
            recipe["image"] = "\(id).jpg"
            recipe["lines"] = (0..<4).map { k in
                ["text": "1 adet malzeme", "ingredientId": ids[(r * 7 + k * 13) % ids.count]]
            }
            try write(recipe, to: folder.appendingPathComponent("recipes/\(id).json"))
            try jpeg.write(to: folder.appendingPathComponent("images/\(id).jpg"))
        }

        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path]
        app.launch()
        return app
    }

    private func write(_ object: Any, to url: URL) throws {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: url)
    }

    /// A 1600x1200 noisy gradient, about the size of a stored recipe photo.
    private static func makeJPEG() throws -> Data {
        let w = 1600, h = 1200
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        var seed: UInt32 = 12345
        for y in 0..<h { for x in 0..<w {
            seed = seed &* 1664525 &+ 1013904223
            let i = (y * w + x) * 4
            pixels[i] = UInt8(truncatingIfNeeded: x / 7 &+ Int(seed >> 28))
            pixels[i + 1] = UInt8(truncatingIfNeeded: y / 5 &+ Int(seed >> 28))
            pixels[i + 2] = UInt8(truncatingIfNeeded: (x + y) / 11)
        } }
        let ctx = try XCTUnwrap(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }
}
