import XCTest

/// Launches the Debug app on a temporary copy of the `folder-basic` fixture. The store root holds `folder/`.
enum FixtureLaunch {
    static func start(_ testCase: XCTestCase, extraArguments: [String] = [],
                      prepare: (URL) throws -> Void = { _ in }) throws -> (app: XCUIApplication, folder: URL) {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: type(of: testCase)).url(forResource: "Fixtures", withExtension: nil))
        let folder = store.appendingPathComponent("folder")
        try FileManager.default.copyItem(at: fixtures.appendingPathComponent("folder-basic"), to: folder)
        try prepare(folder)
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path] + extraArguments
        app.launch()
        return (app, folder)
    }
}
