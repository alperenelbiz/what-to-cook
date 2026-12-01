import Foundation

/// One name of a folder's listing with what the store needs to know about it without reading it.
nonisolated struct FolderEntry: Sendable, Equatable {
    /// The name in the folder; a placeholder keeps its `.<name>.icloud` name.
    let name: String
    /// The content modification date; nil when unknown.
    let modified: Date?
    /// The size in bytes; nil when unknown (a folder, or no answer).
    let size: Int?
    /// Whether iCloud keeps the file under its real name with no content on this device: the same rule as
    /// `ICloudFiles.isCloudOnly` (always false on the Mac).
    let cloudOnly: Bool
}

/// The files of the folder that iCloud keeps only in the cloud. iCloud Drive on the iPhone does not download a folder's
/// files by itself: each is a placeholder `.<name>.icloud` until it is asked for. At a load the store asks once for every
/// placeholder of a known file; the presenter reports each file when it arrives, and it is read then. Until then the
/// file is read-only ("iCloud'dan henüz inmedi") and never written.
nonisolated enum ICloudFiles {
    /// The names of the known files directly in the folder.
    static let known: Set<String> = [FolderLayout.ingredientsName, FolderLayout.pantryName, FolderLayout.shoppingName]

    /// Whether `name` is a known file of the folder itself.
    @Sendable static func isKnownInFolder(_ name: String) -> Bool { known.contains(name) }

    /// Whether `name` is a known file of `recipes/`: a recipe file, not a conflict backup.
    @Sendable static func isKnownInRecipes(_ name: String) -> Bool { FolderLayout.recipeID(ofFileNamed: name) != nil }

    /// The real names of the placeholders in `names` (a folder's listing) whose file is known, in listing order.
    static func placeholders(in names: [String], isKnown: (String) -> Bool) -> [String] {
        names.compactMap { name in
            guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return nil }
            let real = String(name.dropFirst().dropLast(".icloud".count))
            return isKnown(real) ? real : nil
        }
    }

    /// The names in `folder`, hidden ones included; none when it cannot be listed.
    static func listing(of folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    /// The resource keys `entries` fetches with the names. The downloading status only on the iPhone: on the Mac
    /// `isCloudOnly` is always false, and every ubiquitous key costs a lookup per file (about 270 ms for 400 recipes in
    /// iCloud Drive, against 28 ms for the date and size alone, measured 2026-12-01).
    private static let entryKeys: [URLResourceKey] = {
        #if os(iOS)
        [.contentModificationDateKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]
        #else
        [.contentModificationDateKey, .fileSizeKey]
        #endif
    }()

    /// Every name in `folder` (hidden ones included, as `listing`) with its date, size and cloud-only state, from one
    /// directory listing; none when it cannot be listed. A value that cannot be had is nil (cloud-only: false).
    static func entries(of folder: URL) -> [FolderEntry] {
        listed(folder, keys: entryKeys).map { url, values in
            FolderEntry(name: url.lastPathComponent, modified: values?.contentModificationDate, size: values?.fileSize,
                        cloudOnly: isCloudOnly(values))
        }
    }

    /// The names in `folder` iCloud reports with unresolved conflict versions, from one directory listing. A file that
    /// is not ubiquitous has none. Nil when the folder cannot be listed (no answer, which is not "no conflicts").
    @Sendable static func conflicted(in folder: URL) -> Set<String>? {
        guard let items = listedOrNil(folder, keys: [.ubiquitousItemHasUnresolvedConflictsKey]) else { return nil }
        return Set(items.compactMap { url, values in
            values?.ubiquitousItemHasUnresolvedConflicts == true ? url.lastPathComponent : nil
        })
    }

    /// Whether iCloud reports unresolved conflict versions of the file at `url` (the key `conflicted` lists).
    @Sendable static func hasConflicts(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey]))?.ubiquitousItemHasUnresolvedConflicts
            == true
    }

    private static func listed(_ folder: URL, keys: [URLResourceKey]) -> [(URL, URLResourceValues?)] {
        listedOrNil(folder, keys: keys) ?? []
    }

    private static func listedOrNil(_ folder: URL, keys: [URLResourceKey]) -> [(URL, URLResourceValues?)]? {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                      options: []) else { return nil }
        return urls.map { ($0, try? $0.resourceValues(forKeys: Set(keys))) }
    }

    /// `isCloudOnly` for values already fetched: not downloaded (a file that is not ubiquitous has no status).
    private static func isCloudOnly(_ values: URLResourceValues?) -> Bool {
        #if os(iOS)
        values?.ubiquitousItemDownloadingStatus == .notDownloaded
        #else
        false
        #endif
    }

    /// Whether iCloud keeps the file under its real name with no content on this device (a "dataless" file: its
    /// downloading status is not downloaded). A coordinated read of such a file waits for the download, with no end
    /// when there is no connection, so it is treated as a placeholder. Any error, or a file that is not ubiquitous, is
    /// false. On the Mac this is always false, with no lookup, and that is a known gap: with "Optimize Mac Storage"
    /// the Mac evicts files too and they exist there as dataless files, so a coordinated read of one may block while
    /// it downloads (and for as long as there is no connection). The Mac path accepts that wait; it does not check.
    @Sendable static func isCloudOnly(_ url: URL) -> Bool {
        #if os(iOS)
        guard let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true else { return false }
        return values.ubiquitousItemDownloadingStatus == .notDownloaded
        #else
        false
        #endif
    }

    /// Asks `download` once for each known file of `names` that is not on this device: a placeholder (by its real name),
    /// or a real name `cloudOnly` says is only in iCloud. By the file's real URL in `folder`, in listing order, each
    /// name once. Returns the names asked for.
    @discardableResult
    static func request(folder: URL, names: [String], isKnown: (String) -> Bool, download: (URL) -> Void,
                        cloudOnly: (URL) -> Bool = isCloudOnly) -> [String] {
        var asked: [String] = []
        for name in names {
            let real: String
            if let placeholder = placeholders(in: [name], isKnown: isKnown).first {
                real = placeholder
            } else if !name.hasPrefix("."), isKnown(name), cloudOnly(folder.appending(path: name)) {
                real = name
            } else {
                continue
            }
            guard !asked.contains(real) else { continue }
            asked.append(real)
            download(folder.appending(path: real))
        }
        return asked
    }
}
