import XCTest

final class LaunchUITests: XCTestCase {
    func testLaunchShowsWindow() {
        let store = FileManager.default.temporaryDirectory
            .appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }
}
