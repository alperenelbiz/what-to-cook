import XCTest

/// Starts the Debug app in the iOS Simulator on a temporary copy of the `folder-basic` fixture and keeps pictures of the
/// screen. The app in the simulator reads the store root this runner makes under its own temporary directory directly
/// (`-store <root>`; the folder is `<root>/folder`). After every test, also a failed one, the app is terminated and the
/// root is removed.
@MainActor
class PhoneUITestCase: XCTestCase {
    /// The Debug app (project.yml): only this app is launched, never the installed one.
    nonisolated static let debugBundleID = "com.alperenelbiz.WhatToCook.debug"

    private(set) var app: XCUIApplication?
    private(set) var root: URL?

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        app?.terminate()
        if let root {
            try? FileManager.default.removeItem(at: root)
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path), "the store root is left: \(root.path)")
        }
        app = nil
        root = nil
        try await super.tearDown()
    }

    /// Launches the app with `-store <fresh root>` then `extra`. `prepare` gets the folder (a copy of `folder-basic`)
    /// before the app starts, to change its files.
    @discardableResult
    func launch(_ extra: [String] = [], prepare: (URL) throws -> Void = { _ in }) -> XCUIApplication {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "wtc-phone-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.root = root                                        // tearDown removes it, also when `prepare` fails
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let bundle = Bundle(for: PhoneUITestCase.self)
            let fixtures = try XCTUnwrap(bundle.url(forResource: "Fixtures", withExtension: nil))
            let folder = root.appending(path: "folder", directoryHint: .isDirectory)
            try FileManager.default.copyItem(at: fixtures.appending(path: "folder-basic"), to: folder)
            try prepare(folder)
        } catch {
            XCTFail("the store root could not be prepared: \(error)")
        }
        let app = XCUIApplication(bundleIdentifier: Self.debugBundleID)
        app.launchArguments = ["-store", root.path] + extra
        self.app = app
        app.launch()
        return app
    }

    /// A picture of the whole simulator screen, kept in the result bundle as the attachment `name`.
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
