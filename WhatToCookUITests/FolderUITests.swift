import XCTest

final class FolderUITests: XCTestCase {
    private func launch(askFolder: Bool) -> (XCUIApplication, URL) {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path] + (askFolder ? ["-askFolder", "YES"] : [])
        app.launch()
        return (app, store)
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 20) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        wait(for: [gone], timeout: timeout)
    }

    func testFirstRunAsksForFolder() {
        let (app, store) = launch(askFolder: true)
        let title = app.staticTexts["Tarifleri nerede tutalım?"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Klasör seç…"].exists)
        let icloud = app.buttons["iCloud Drive'ı kullan"]
        XCTAssertTrue(icloud.exists)

        icloud.click()
        waitUntilGone(title)
        XCTAssertTrue(app.staticTexts["Tarifler"].firstMatch.exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.appendingPathComponent("icloud/What to Cook").path))
    }

    /// "Klasörü değiştir…" in Settings opens one sheet, and none in the main window.
    func testSettingsOpensExactlyOneFolderSheet() {
        let (app, _) = launch(askFolder: true)
        let title = app.staticTexts["Tarifleri nerede tutalım?"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        app.buttons["iCloud Drive'ı kullan"].click()
        waitUntilGone(title)

        app.typeKey(",", modifierFlags: .command)
        let change = app.buttons["Klasörü değiştir…"]
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        change.click()
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Tarifleri nerede tutalım?").count, 1)
    }
}
