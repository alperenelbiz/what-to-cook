import Foundation

nonisolated enum FileError: Error, Equatable {
    /// iCloud keeps the file as `.<name>.icloud`: it exists, but is not on this device yet. A download was asked for.
    case notDownloaded
    /// The file on disk is one this app must not replace: written by a newer version (`newerVersion`), or not readable
    /// as the file this app expects (malformed JSON, an unknown category, …), or read-only for this run.
    case notRewritable(newerVersion: Bool)
    /// A write that would create a file (this app had read none) found a file or an iCloud placeholder of that name on
    /// disk: it arrived after the read. Nothing was written.
    case appeared
    /// A recipe id or file name that is not one plain name inside the folder (empty, hidden, or with a `/`).
    case invalidName
}

/// What `settleConflicts` does with the versions of a file.
nonisolated enum ConflictPlan: Equatable, Sendable {
    /// The current file must not be rewritten: every version stays as it is.
    case leave
    /// This version (0 is the current one) becomes the file; every other version is saved beside it.
    case settle(winner: Int)
}

/// Reads and writes the files of the chosen folder. Every read and write goes through `NSFileCoordinator`: on the
/// iPhone that downloads a file iCloud has not fetched yet, and it keeps the app from reading a file the sync is still
/// writing. The file rules (what may be rewritten, how versions merge) belong to the caller; this layer only checks the
/// bytes on disk with the caller's rule inside the same coordinated write.
nonisolated enum CoordinatedFiles {
    // MARK: Reading and writing

    /// The file's contents; nil when there is no file.
    /// A file `cloudOnly` says is only in iCloud is asked for and throws `notDownloaded` before any coordination (a
    /// coordinated read of it would wait for the download).
    static func read(_ url: URL, cloudOnly: (URL) -> Bool = ICloudFiles.isCloudOnly) throws -> Data? {
        try refuseIfCloudOnly(url, cloudOnly: cloudOnly)
        let data = try coordinate(reading: url) { url -> Data? in
            do {
                return try Data(contentsOf: url)
            } catch where isNoSuchFile(error) {
                return nil
            }
        }
        if data == nil, FileManager.default.fileExists(atPath: placeholder(of: url).path) {
            // Not missing: reading it as empty and writing would replace the file on every device.
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            throw FileError.notDownloaded
        }
        return data
    }

    /// The contents of the files `names` (plain names in `folder`), read inside one reading coordination of the folder,
    /// which covers the files in it. A file that is missing, or that cannot be read, is absent from the result: the
    /// caller reads it alone with `read`, which says why. Throws only when the coordination fails. It checks no
    /// placeholder and no cloud-only state: the caller leaves those names out (a coordinated read of a cloud-only file
    /// waits for its download).
    static func readAll(in folder: URL, names: [String]) throws -> [String: Data] {
        try coordinate(reading: folder) { folder in
            var contents: [String: Data] = [:]
            for name in names where !name.isEmpty && !name.contains("/") {
                if let data = try? Data(contentsOf: folder.appending(path: name)) { contents[name] = data }
            }
            return contents
        }
    }

    /// Replaces the whole file, atomically. It never makes a folder: when the folder is gone the write fails, so a file is
    /// never put where the owner did not choose. Only `makeFolder` makes one.
    static func write(_ data: Data, to url: URL) throws {
        try coordinate(writing: url, options: .forReplacing) { url in try data.write(to: url, options: .atomic) }
    }

    /// Replaces a file, unless the file on disk at that moment (read inside the same coordinated write) is one this app
    /// must not rewrite: `refusal` says why (nil: it may). A file iCloud has not downloaded (`.<name>.icloud`) throws
    /// `notDownloaded`: writing beside it would replace it on every device.
    /// `creating` (the app has read no such file: the write would make it): any file or placeholder of that name on disk
    /// at that moment throws `appeared` and nothing is written. The check and the write are one coordinated write, so a
    /// file that arrives late is never replaced by a new one. It never makes a folder. A file `cloudOnly` says is only in
    /// iCloud counts as a placeholder, decided before any coordination (`appeared` when `creating`, else `notDownloaded`).
    static func writeChecked(_ data: Data, to url: URL, creating: Bool, refusal: (Data) -> FileError?,
                             cloudOnly: (URL) -> Bool = ICloudFiles.isCloudOnly) throws {
        try writeChecked(to: url, creating: creating, cloudOnly: cloudOnly) { onDisk -> (Data, Void) in
            if let onDisk, let reason = refusal(onDisk) { throw reason }
            return (data, ())
        }
    }

    /// `writeChecked` where the new bytes are made from the bytes on disk at that moment, inside the same coordinated
    /// write (a merge-before-write: nothing written by another device or `wtc.py` since the last read is lost). `make`
    /// gets the bytes on disk (nil: no file) and returns the bytes to write and a result; it throws to write nothing.
    static func writeChecked<T>(to url: URL, creating: Bool, cloudOnly: (URL) -> Bool = ICloudFiles.isCloudOnly,
                                make: (Data?) throws -> (Data, T)) throws -> T {
        if cloudOnly(url), let reason = placeholderRule(creating: creating, onDisk: nil, away: true) { throw reason }
        return try coordinate(writing: url, options: .forReplacing) { url in
            let onDisk: Data?
            do {
                onDisk = try Data(contentsOf: url)
            } catch where isNoSuchFile(error) {
                onDisk = nil
            }
            let away = FileManager.default.fileExists(atPath: placeholder(of: url).path)
            if let reason = placeholderRule(creating: creating, onDisk: onDisk, away: away) { throw reason }
            let (data, result) = try make(onDisk)
            try data.write(to: url, options: .atomic)
            return result
        }
    }

    /// Deletes a file, unless the file on disk at that moment is one this app must not remove (`refusal`). No file: nothing
    /// happens. A placeholder (or a cloud-only file) throws `notDownloaded`: its contents were never seen here.
    static func removeChecked(_ url: URL, refusal: (Data) -> FileError? = { _ in nil },
                              cloudOnly: (URL) -> Bool = ICloudFiles.isCloudOnly) throws {
        if cloudOnly(url) { throw FileError.notDownloaded }
        try coordinate(writing: url, options: .forDeleting) { url in
            let onDisk: Data?
            do {
                onDisk = try Data(contentsOf: url)
            } catch where isNoSuchFile(error) {
                onDisk = nil
            }
            if onDisk == nil, FileManager.default.fileExists(atPath: placeholder(of: url).path) {
                throw FileError.notDownloaded
            }
            guard let onDisk else { return }
            if let reason = refusal(onDisk) { throw reason }
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Makes one folder whose parent exists (the parent is never made). Nothing happens when the folder is there.
    static func makeFolder(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path]) }
            return
        }
        try coordinate(writing: url, options: []) { url in
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
    }

    // MARK: Conflict versions

    /// Settles the conflict versions iCloud keeps when two devices changed a file offline, by picking one version. The
    /// version `plan` picks becomes the file; every other version is first written beside it as
    /// `<name>.conflict-<yyyy-MM-dd-HHmmss>.json`. Only then are the conflict versions marked resolved and removed.
    /// Returns the first backup, or nil when nothing was settled. A version is never removed before its backup is written:
    /// when a backup fails, this throws and every version stays as it was. When `plan` says `.leave`, nothing is touched.
    /// `plan` gets every version as (modification date, bytes); index 0 is the current file.
    static func settleConflicts(of url: URL, plan: ([(date: Date, data: Data)]) -> ConflictPlan,
                                backupsAt now: Date) throws -> URL? {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return nil }
        let coordinator = NSFileCoordinator()
        return try coordinate(writing: url, options: .forMerging, coordinator: coordinator) { url in
            let versions = try versionContents(of: url, conflicts: conflicts)
            guard case .settle(let winner) = plan(versions) else { return nil }
            var backups: [URL] = []
            for (index, version) in versions.enumerated() where index != winner {
                // Inside an accessor, a second file is coordinated with the same coordinator.
                let backup = freeConflictURL(for: url, at: now)
                try coordinate(writing: backup, options: .forReplacing, coordinator: coordinator) { backup in
                    try version.data.write(to: backup, options: .atomic)
                }
                backups.append(backup)
            }
            if winner != 0 { try versions[winner].data.write(to: url, options: .atomic) }
            removeResolved(conflicts)
            return backups.first
        }
    }

    /// Settles the conflict versions of a file whose versions merge (entry by entry): `merge` gets every version's bytes
    /// (index 0 is the current file) and returns the bytes of the merged file, or nil to leave every version as it is.
    /// The merged file is written, then the conflict versions are marked resolved and removed: nothing is lost, so no
    /// backup is written. Returns true when the versions were merged.
    static func mergeConflicts(of url: URL, merge: ([Data]) -> Data?) throws -> Bool {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return false }
        return try coordinate(writing: url, options: .forMerging) { url in
            let versions = try versionContents(of: url, conflicts: conflicts)
            guard let merged = merge(versions.map(\.data)) else { return false }
            try merged.write(to: url, options: .atomic)
            removeResolved(conflicts)
            return true
        }
    }

    private static func versionContents(of url: URL, conflicts: [NSFileVersion]) throws -> [(date: Date, data: Data)] {
        let currentDate = NSFileVersion.currentVersionOfItem(at: url)?.modificationDate
            ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        var versions: [(date: Date, data: Data)] = [(currentDate, try Data(contentsOf: url))]
        for version in conflicts {
            versions.append((version.modificationDate ?? .distantPast, try Data(contentsOf: version.url)))
        }
        return versions
    }

    private static func removeResolved(_ conflicts: [NSFileVersion]) {
        for version in conflicts {
            version.isResolved = true
            // A resolved version that cannot be removed is no conflict any more; its contents are saved by the caller.
            try? version.remove()
        }
    }

    /// The index of the newest version; a tie keeps the earlier one (index 0 is the current version).
    static func newest(of versions: [(date: Date, data: Data)]) -> Int {
        newest(of: versions.map(\.date), among: Array(versions.indices))
    }

    /// The index of the newest date among `candidates` (indexes of `dates`, in order); a tie keeps the earlier one.
    static func newest(of dates: [Date], among candidates: [Int]) -> Int {
        var best = candidates[0]
        for index in candidates where dates[index] > dates[best] { best = index }
        return best
    }

    /// `6f1c….conflict-2026-11-12-101500.json` for `6f1c….json` (local time).
    static func conflictName(for url: URL, at date: Date) -> String {
        conflictName(for: url, at: date, number: 1)
    }

    /// The first backup name beside `url` that is not taken: the plain name, then `-2`, `-3`, …
    static func freeConflictURL(for url: URL, at date: Date) -> URL {
        let folder = url.deletingLastPathComponent()
        var number = 1
        while true {
            let candidate = folder.appending(path: conflictName(for: url, at: date, number: number))
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }

    private static func conflictName(for url: URL, at date: Date, number: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let suffix = number > 1 ? "-\(number)" : ""
        return "\(url.deletingPathExtension().lastPathComponent).conflict-\(formatter.string(from: date))\(suffix).json"
    }

    // MARK: Coordination

    private static func coordinate<T>(reading url: URL, _ body: (URL) throws -> T) throws -> T {
        var coordinatorError: NSError?
        var result: Result<T, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { url in
            result = Result { try body(url) }
        }
        if let coordinatorError { throw coordinatorError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private static func coordinate<T>(writing url: URL, options: NSFileCoordinator.WritingOptions,
                                      coordinator: NSFileCoordinator = NSFileCoordinator(),
                                      _ body: (URL) throws -> T) throws -> T {
        var coordinatorError: NSError?
        var result: Result<T, any Error>?
        coordinator.coordinate(writingItemAt: url, options: options, error: &coordinatorError) { url in
            result = Result { try body(url) }
        }
        if let coordinatorError { throw coordinatorError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }

    private static func isNoSuchFile(_ error: any Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain { return [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(error.code) }
        return error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)
    }

    /// A file `cloudOnly` says is only in iCloud is asked for once more and throws `notDownloaded`.
    static func refuseIfCloudOnly(_ url: URL, cloudOnly: (URL) -> Bool) throws {
        guard cloudOnly(url) else { return }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        throw FileError.notDownloaded
    }

    /// The one place where a write decides on a file that is not on this device (`away`: iCloud keeps it as a
    /// placeholder, or under its real name with no content). `creating` and any file or such a file there: `appeared`;
    /// no bytes on disk and such a file: `notDownloaded` (writing would replace it on every device).
    private static func placeholderRule(creating: Bool, onDisk: Data?, away: Bool) -> FileError? {
        if creating, onDisk != nil || away { return .appeared }
        if onDisk == nil, away { return .notDownloaded }
        return nil
    }

    /// Where iCloud keeps a file that is not downloaded: `.pantry.json.icloud`.
    static func placeholder(of url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).icloud")
    }
}
