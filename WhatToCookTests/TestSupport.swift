import Foundation
@testable import WhatToCook

func tempDir() -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "wtc-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private final class BundleToken {}

/// A copy of `Fixtures/<name>` in a new temporary directory; a test never touches the fixture itself.
func fixtureCopy(_ name: String) throws -> URL {
    let bundle = Bundle(for: BundleToken.self)
    guard let fixtures = bundle.url(forResource: "Fixtures", withExtension: nil) else {
        throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Fixtures"])
    }
    let copy = tempDir().appending(path: name, directoryHint: .isDirectory)
    try FileManager.default.copyItem(at: fixtures.appending(path: name), to: copy)
    return copy
}

/// Marks real temporary files as cloud-only by name, for the injected `cloudOnly` check.
final class CloudOnlyMarks: @unchecked Sendable {
    private let lock = NSLock()
    private var names: Set<String>

    init(_ names: Set<String> = []) { self.names = names }

    func set(_ names: Set<String>) { lock.withLock { self.names = names } }

    var check: @Sendable (URL) -> Bool {
        { [self] url in lock.withLock { names.contains(url.lastPathComponent) } }
    }
}
