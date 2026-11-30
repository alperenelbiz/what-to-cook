import XCTest

final class FolderUITests: XCTestCase {
    func testFirstRunAsksForFolder() {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path, "-askFolder", "YES"]
        app.launch()

        let title = app.staticTexts["Tarifleri nerede tutalım?"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Klasör seç…"].exists)
        let icloud = app.buttons["iCloud Drive'ı kullan"]
        XCTAssertTrue(icloud.exists)

        icloud.click()
        XCTAssertTrue(app.staticTexts["Tarifler"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(title.waitForExistence(timeout: 2))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.appendingPathComponent("icloud/What to Cook").path))
    }
}
