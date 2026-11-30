import XCTest

final class RecipesUITests: XCTestCase {
    /// Launches on a copy of the `folder-basic` fixture: "Mercimek çorbası" is ready, "Mercimek köftesi" misses two.
    private func launchWithFixture() throws -> XCUIApplication {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Fixtures", withExtension: nil))
        let fixture = fixtures.appendingPathComponent("folder-basic")
        try FileManager.default.copyItem(at: fixture, to: store.appendingPathComponent("folder"))
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path]
        app.launch()
        return app
    }

    func testSectionsAndDetail() throws {
        let app = try launchWithFixture()
        XCTAssertTrue(app.staticTexts["Hemen yapabilirsin"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Biraz eksik"].exists)
        XCTAssertFalse(app.staticTexts["Alışveriş gerek"].exists)

        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        XCTAssertTrue(app.staticTexts["Eksik · 2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Yarım demet maydanoz"].exists)
        XCTAssertTrue(app.staticTexts["4 dal taze soğan"].exists)
        XCTAssertTrue(app.staticTexts["Bağlı değil · 1"].exists)
    }
}
