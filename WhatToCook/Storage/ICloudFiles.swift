import Foundation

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
