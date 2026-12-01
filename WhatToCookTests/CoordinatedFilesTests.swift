import Foundation
import Testing
@testable import WhatToCook

/// Coordinated reads and writes in a temporary directory. The conflict path itself (`NSFileVersion` conflict versions)
/// needs two devices and iCloud: only its pure parts are tested here (and the store's decisions in `FolderStoreTests`).
struct CoordinatedFilesTests {
    @Test func readWriteAndMissing() throws {
        let file = tempDir().appending(path: "deep/pantry.json")
        #expect(try CoordinatedFiles.read(file) == nil); try CoordinatedFiles.makeFolder(file.deletingLastPathComponent())
        try CoordinatedFiles.write(Data("{}".utf8), to: file); #expect(try CoordinatedFiles.read(file) == Data("{}".utf8))
    }

    @Test func aWriteReplacesTheWholeFile() throws {
        let file = tempDir().appending(path: "pantry.json")
        try CoordinatedFiles.write(Data("a longer first text".utf8), to: file)
        try CoordinatedFiles.write(Data("short".utf8), to: file)
        #expect(try CoordinatedFiles.read(file) == Data("short".utf8))
    }

    /// A write never makes a folder: a folder that is gone stays gone. Only `makeFolder` makes one, and never its parent.
    @Test func aWriteNeverMakesAFolder() throws {
        let gone = tempDir().appending(path: "not-there")
        #expect(throws: (any Error).self) { try CoordinatedFiles.write(Data("{}".utf8), to: gone.appending(path: "pantry.json")) }
        #expect(throws: (any Error).self) { try CoordinatedFiles.write(Data("{}".utf8), to: gone.appending(path: "recipes/a.json")) }
        #expect(throws: (any Error).self) { try CoordinatedFiles.makeFolder(gone.appending(path: "recipes")) }
        #expect(!FileManager.default.fileExists(atPath: gone.path))
    }

    /// iCloud keeps a file that is not downloaded as `.<name>.icloud`. Such a file is not missing: reading it as empty and
    /// writing would replace the owner's file.
    @Test func aFileThatIsNotDownloadedIsNotMissing() throws {
        let dir = tempDir()
        try Data().write(to: dir.appending(path: ".pantry.json.icloud"))
        #expect(throws: FileError.notDownloaded) { try CoordinatedFiles.read(dir.appending(path: "pantry.json")) }
    }

    /// A placeholder is never written over, and a create finds any file that arrived after the read.
    @Test func aCheckedWriteRefusesPlaceholdersAndLateFiles() throws {
        let dir = tempDir(), file = dir.appending(path: "pantry.json")
        try Data().write(to: dir.appending(path: ".pantry.json.icloud"))
        #expect(throws: FileError.notDownloaded) {
            try CoordinatedFiles.writeChecked(Data("{}".utf8), to: file, creating: false, refusal: { _ in nil })
        }
        #expect(throws: FileError.appeared) {
            try CoordinatedFiles.writeChecked(Data("{}".utf8), to: file, creating: true, refusal: { _ in nil })
        }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let other = dir.appending(path: "ingredients.json")
        try Data("old".utf8).write(to: other)
        #expect(throws: FileError.appeared) {
            try CoordinatedFiles.writeChecked(Data("{}".utf8), to: other, creating: true, refusal: { _ in nil })
        }
        #expect(throws: FileError.notRewritable(newerVersion: true)) {
            try CoordinatedFiles.writeChecked(Data("{}".utf8), to: other, creating: false,
                                              refusal: { _ in .notRewritable(newerVersion: true) })
        }
        #expect(try Data(contentsOf: other) == Data("old".utf8))
        try CoordinatedFiles.writeChecked(Data("new".utf8), to: other, creating: false, refusal: { _ in nil })
        #expect(try Data(contentsOf: other) == Data("new".utf8))
    }

    /// The merge form gets the bytes on disk inside the write; a throw writes nothing.
    @Test func aCheckedWriteMakesItsBytesFromTheDisk() throws {
        let file = tempDir().appending(path: "pantry.json")
        let seen = try CoordinatedFiles.writeChecked(to: file, creating: true) { onDisk in (Data("a".utf8), onDisk) }
        #expect(seen == nil)
        let second = try CoordinatedFiles.writeChecked(to: file, creating: false) { onDisk in
            ((onDisk ?? Data()) + Data("b".utf8), onDisk)
        }
        #expect(second == Data("a".utf8))
        #expect(throws: FileError.invalidName) {
            try CoordinatedFiles.writeChecked(to: file, creating: false) { _ -> (Data, Void) in throw FileError.invalidName }
        }
        #expect(try Data(contentsOf: file) == Data("ab".utf8))
    }

    @Test func aCheckedRemove() throws {
        let dir = tempDir(), file = dir.appending(path: "a.json")
        try CoordinatedFiles.removeChecked(file)                                    // no file: nothing happens
        try Data("x".utf8).write(to: file)
        #expect(throws: FileError.notRewritable(newerVersion: true)) {
            try CoordinatedFiles.removeChecked(file, refusal: { _ in .notRewritable(newerVersion: true) })
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
        try CoordinatedFiles.removeChecked(file)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try Data().write(to: dir.appending(path: ".b.json.icloud"))
        #expect(throws: FileError.notDownloaded) { try CoordinatedFiles.removeChecked(dir.appending(path: "b.json")) }
    }

    @Test func theNewestVersionWins() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func v(_ seconds: TimeInterval, _ text: String) -> (date: Date, data: Data) { (t.addingTimeInterval(seconds), Data(text.utf8)) }
        #expect(CoordinatedFiles.newest(of: [v(0, "current"), v(30, "b"), v(10, "c")]) == 1)
        #expect(CoordinatedFiles.newest(of: [v(60, "current"), v(30, "b")]) == 0)
        // A tie keeps the current version: nothing is rewritten for nothing.
        #expect(CoordinatedFiles.newest(of: [v(5, "current"), v(5, "b")]) == 0)
        #expect(CoordinatedFiles.newest(of: [v(0, "current")]) == 0)
    }

    @Test func theBackupName() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 10, minute: 15, second: 0)))
        let file = URL(fileURLWithPath: "/x/recipes/6f1c.json")
        #expect(CoordinatedFiles.conflictName(for: file, at: date) == "6f1c.conflict-2026-11-12-101500.json")
    }

    /// A second backup in the same second gets a number; an existing file is never overwritten.
    @Test func aBackupNeverOverwritesAFile() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 10, minute: 15, second: 0)))
        let dir = tempDir(), file = dir.appending(path: "6f1c.json")
        #expect(CoordinatedFiles.freeConflictURL(for: file, at: date).lastPathComponent == "6f1c.conflict-2026-11-12-101500.json")
        try Data("x".utf8).write(to: dir.appending(path: "6f1c.conflict-2026-11-12-101500.json"))
        #expect(CoordinatedFiles.freeConflictURL(for: file, at: date).lastPathComponent == "6f1c.conflict-2026-11-12-101500-2.json")
    }

    /// A local file has no conflict versions: nothing changes and no backup is made.
    @Test func noConflictMeansNoBackup() throws {
        let dir = tempDir(), file = dir.appending(path: "6f1c.json")
        try CoordinatedFiles.write(Data("{}".utf8), to: file)
        #expect(try CoordinatedFiles.settleConflicts(of: file, plan: { _ in .settle(winner: 0) }, backupsAt: Date()) == nil)
        #expect(try CoordinatedFiles.mergeConflicts(of: file, merge: { _ in Data("merged".utf8) }) == false)
        #expect(try CoordinatedFiles.settleConflicts(of: dir.appending(path: "gone.json"), plan: { _ in .settle(winner: 0) },
                                                     backupsAt: Date()) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["6f1c.json"])
        #expect(try CoordinatedFiles.read(file) == Data("{}".utf8))
    }

    /// The real presenter: a coordinated write (as iCloud makes when another device changed a file) reaches the callback
    /// with its path relative to the folder, also in `recipes/`. A hidden file, a file that is not JSON, a file in another
    /// subfolder, a conflict backup and anything after `stop()` never do.
    @Test(.timeLimit(.minutes(1))) func thePresenterReportsACoordinatedWrite() async throws {
        let dir = tempDir()
        let (reported, sink) = AsyncStream.makeStream(of: String.self)
        let presenter = FolderPresenter()
        presenter.start(folder: dir) { path in sink.yield(path) }
        try CoordinatedFiles.makeFolder(dir.appending(path: "sub"))
        try CoordinatedFiles.makeFolder(dir.appending(path: "recipes"))
        for name in [".hidden.json", "notes.txt", "sub/x.json", "recipes/a.conflict-2026-11-12-101500.json",
                     "recipes/6f1c.json", "pantry.json"] {
            try CoordinatedFiles.write(Data("{}".utf8), to: dir.appending(path: name))
        }
        var paths: Set<String> = []
        for await path in reported {
            paths.insert(path)
            if paths.isSuperset(of: ["pantry.json", "recipes/6f1c.json"]) { break }
        }
        #expect(paths == ["pantry.json", "recipes/6f1c.json"])
        presenter.stop()
        try CoordinatedFiles.write(Data("{}".utf8), to: dir.appending(path: "ingredients.json"))
        try await Task.sleep(for: .milliseconds(500))
        sink.finish()
        var late: [String] = []
        for await path in reported { late.append(path) }
        #expect(!late.contains("ingredients.json"), "\(late)")
    }

    @Test func whichPathsArePresented() {
        let folder = URL(fileURLWithPath: "/tmp/f")
        func path(_ p: String) -> String? { FolderPresenter.relativePath(of: URL(fileURLWithPath: p), in: folder) }
        #expect(path("/tmp/f/pantry.json") == "pantry.json")
        #expect(path("/private/tmp/f/ingredients.json") == "ingredients.json")
        #expect(path("/tmp/f/recipes/6f1c.json") == "recipes/6f1c.json")
        #expect(path("/tmp/f/images/6f1c.jpg") == "images/6f1c.jpg")
        for p in ["/tmp/f", "/tmp/f/.pantry.json.icloud", "/tmp/f/recipes/.6f1c.json.icloud", "/tmp/f/images/.a.jpg.icloud",
                  "/tmp/f/images/.jpg", "/tmp/f/images/a.png", "/tmp/f/images/x/a.jpg", "/tmp/f/recipes/a.jpg", "/tmp/f/a.jpg",
                  "/tmp/f/recipes/6f1c.conflict-2026-11-12-101500.json", "/tmp/f/images/a.json", "/tmp/f/recipes",
                  "/tmp/f/recipes/x/y.json", "/tmp/g/pantry.json", "/tmp/f-other/pantry.json", "/tmp/f/notes.txt"] {
            #expect(path(p) == nil, "\(p)")
        }
    }

    /// A file iCloud keeps with no content on the device is never read with a coordinated read (that read would wait
    /// for the download): the read says not downloaded at once, and the file is left as it is.
    @Test(.timeLimit(.minutes(1))) func aCloudOnlyFileThrowsNotDownloadedWithoutAWait() throws {
        let file = tempDir().appending(path: "pantry.json"), bytes = Data(#"{"version":1,"items":{}}"#.utf8)
        try bytes.write(to: file)
        let cloudOnly = CloudOnlyMarks(["pantry.json"]).check
        #expect(throws: FileError.notDownloaded) { try CoordinatedFiles.read(file, cloudOnly: cloudOnly) }
        #expect(try Data(contentsOf: file) == bytes)
    }

    /// No write replaces a cloud-only file: the create rule says it appeared, any other write that it is not
    /// downloaded; its bytes stay.
    @Test func aWriteNeverReplacesACloudOnlyFile() throws {
        let file = tempDir().appending(path: "pantry.json"), bytes = Data(#"{"version":1,"items":{}}"#.utf8)
        try bytes.write(to: file)
        let cloudOnly = CloudOnlyMarks(["pantry.json"]).check
        let new = Data(#"{"version":1,"items":{"a":{}}}"#.utf8)
        #expect(throws: FileError.notDownloaded) {
            try CoordinatedFiles.writeChecked(new, to: file, creating: false, refusal: { _ in nil }, cloudOnly: cloudOnly)
        }
        #expect(throws: FileError.appeared) {
            try CoordinatedFiles.writeChecked(new, to: file, creating: true, refusal: { _ in nil }, cloudOnly: cloudOnly)
        }
        #expect(throws: FileError.notDownloaded) { try CoordinatedFiles.removeChecked(file, cloudOnly: cloudOnly) }
        #expect(try Data(contentsOf: file) == bytes)
    }
    /// One coordination for many files: every file that exists is returned with its bytes; a missing one is absent.
    @Test func readAllReturnsEveryExistingFile() throws {
        let dir = tempDir()
        try Data("one".utf8).write(to: dir.appending(path: "a.json"))
        try Data("two".utf8).write(to: dir.appending(path: "b.json"))
        try Data("not asked".utf8).write(to: dir.appending(path: "c.json"))
        let read = try CoordinatedFiles.readAll(in: dir, names: ["a.json", "b.json", "missing.json"])
        #expect(read.count == 2)
        #expect(read["a.json"] == (try Data(contentsOf: dir.appending(path: "a.json"))))
        #expect(read["b.json"] == (try Data(contentsOf: dir.appending(path: "b.json"))))
        #expect(read["missing.json"] == nil)
    }
}
