import Foundation

/// Reports files that changed or appeared in the folder, by their path relative to it (`pantry.json`,
/// `recipes/<id>.json`). `changed` runs off the main actor and returns when the change has been handled.
nonisolated protocol FolderWatching: AnyObject, Sendable {
    func start(folder: URL, changed: @escaping @Sendable (String) async -> Void)
    func stop()
}

/// An `NSFilePresenter` on the folder: reports a changed, added or moved data file (another device's change arrives
/// through iCloud as a coordinated write), and a file that gained a conflict version. Which files count is
/// `relativePath(of:in:)`. Callbacks arrive on its own serial queue.
nonisolated final class FolderPresenter: NSObject, NSFilePresenter, FolderWatching, @unchecked Sendable {
    let presentedItemOperationQueue: OperationQueue
    private let lock = NSLock()
    private var folder: URL?
    private var changed: (@Sendable (String) async -> Void)?
    private var registered = false

    override init() {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "FolderPresenter"
        presentedItemOperationQueue = queue
        super.init()
    }

    var presentedItemURL: URL? { lock.withLock { folder } }

    func start(folder: URL, changed: @escaping @Sendable (String) async -> Void) {
        stop()
        lock.withLock {
            self.folder = folder
            self.changed = changed
            registered = true
        }
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() {
        let wasRegistered = lock.withLock {
            defer { registered = false; folder = nil; changed = nil }
            return registered
        }
        if wasRegistered { NSFileCoordinator.removeFilePresenter(self) }
    }

    func presentedSubitemDidChange(at url: URL) { report(url) }
    func presentedSubitemDidAppear(at url: URL) { report(url) }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { report(oldURL); report(newURL) }
    func presentedSubitem(at url: URL, didGain version: NSFileVersion) { report(url) }

    private func report(_ url: URL) {
        let (folder, changed) = lock.withLock { (self.folder, self.changed) }
        guard let folder, let changed, let path = Self.relativePath(of: url, in: folder) else { return }
        Task { await changed(path) }
    }

    /// The path of a data file relative to `folder`: a `*.json` directly in it (`pantry.json`) or in `recipes/`
    /// (`recipes/<id>.json`), or a photo `images/<id>.jpg`. Nil for anything else: a hidden file or iCloud placeholder, a
    /// file that is not JSON, a file in another subfolder, a recipe's conflict backup, a file outside the folder.
    static func relativePath(of url: URL, in folder: URL) -> String? {
        let inner = UserFolder.pathComponents(url), outer = UserFolder.pathComponents(folder)
        guard inner.count > outer.count, Array(inner.prefix(outer.count)) == outer else { return nil }
        let rest = Array(inner.dropFirst(outer.count))
        guard let name = rest.last, !name.hasPrefix(".") else { return nil }
        // A recipe photo: `images/<id>.jpg`.
        if rest.count == 2, rest[0] == FolderLayout.imagesFolder, name.hasSuffix(".jpg"), name.count > ".jpg".count {
            return rest.joined(separator: "/")
        }
        guard name.hasSuffix(".json") else { return nil }
        switch rest.count {
        case 1: return name
        case 2 where rest[0] == FolderLayout.recipesFolder && FolderLayout.recipeID(ofFileNamed: name) != nil:
            return rest.joined(separator: "/")
        default: return nil
        }
    }
}
