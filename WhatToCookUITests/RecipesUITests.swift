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

        // Rows: meta without kcal, trace label, and the "Eksik:" line.
        XCTAssertTrue(app.staticTexts["Çorba · 35 dk"].exists)
        XCTAssertTrue(app.staticTexts["Ara sıcak · 40 dk"].exists)
        XCTAssertTrue(app.staticTexts["Eksik: maydanoz, taze soğan"].exists)
        XCTAssertTrue(app.otherElements["4 malzemenin 2 tanesi evde"].exists)
        XCTAssertTrue(app.otherElements["2 malzemenin 2 tanesi evde"].exists)

        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        XCTAssertTrue(app.staticTexts["Eksik · 2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Yarım demet maydanoz"].exists)
        XCTAssertTrue(app.staticTexts["4 dal taze soğan"].exists)
        XCTAssertTrue(app.staticTexts["Bağlı değil · 1"].exists)
    }
}
