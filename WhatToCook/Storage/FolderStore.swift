import Foundation

/// The store on one folder of JSON files (spec 7.2): `ingredients.json`, `pantry.json`, `shopping.json`,
/// `recipes/<id>.json` and `images/<id>.jpg`. Every read and write goes through `CoordinatedFiles`; one actor keeps the
/// writes on one serial path.
///
/// Rules:
/// - The entry files (`ingredients.json`, `pantry.json`, `shopping.json`) are merged with the file on disk inside every
///   coordinated write (merge-before-write), so a change made by `wtc.py` or the other device since the last read is
///   kept. Tombstones older than 90 days are dropped on write. Their iCloud conflict versions are merged in, then removed.
/// - A recipe file is written whole. Of its conflict versions the newest by `updated` wins; the others are saved beside
///   it as `<id>.conflict-<yyyy-MM-dd-HHmmss>.json`. A version with no lines and no steps never wins over one with data.
/// - A file with malformed JSON, a `version` above 1, a decode error or one iCloud has not downloaded is read-only for
///   the run (`StoreSnapshot.readOnly`): every save to it throws `notRewritable` and writes nothing. The bytes on disk are
///   also checked inside each write, so a file that turned unreadable after the load is never replaced either.
/// - A missing entry file loads as empty; the first save creates it. `recipes/` and `images/` are made by the first write
///   that needs them, only inside the chosen folder (which is never made).
actor FolderStore: RecipeStore {
    nonisolated let folder: URL
    private let now: @Sendable () -> Date
    /// The read-only files of the last load, by relative path, with their reason.
    private var readOnly: [String: String] = [:]
    /// The relative paths of the files the last load (or a later write) found on disk: a save to any other path creates
    /// its file (`creating`: a file that arrived meanwhile is not replaced).
    private var existing: Set<String> = []
    /// The conflict backups written by the current load, by relative path.
    private var backups: [String] = []
    private let resolver: ConflictResolver
    /// The files the last load found only in iCloud, by relative path: one that is read in a later load has arrived.
    private var waiting: Set<String> = []

    /// `resolver` is the `NSFileVersion` plumbing; tests pass a fake, since a real conflict needs two devices.
    init(folder: URL, now: @escaping @Sendable () -> Date = Date.init, resolver: ConflictResolver = .files) {
        self.folder = folder
        self.now = now
        self.resolver = resolver
    }

    // MARK: Loading

    func load() async throws -> StoreSnapshot {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            // A folder that is gone must not load as empty: the app would show nothing and its saves would fail.
            StepLog.note(.folderMissing)
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path])
        }
        readOnly = [:]
        existing = []
        backups = []
        let recipesURL = folder.appending(path: FolderLayout.recipesFolder)
        Self.requestDownloads(in: folder, isKnown: ICloudFiles.isKnownInFolder)
        Self.requestDownloads(in: recipesURL, isKnown: ICloudFiles.isKnownInRecipes)

        var snapshot = StoreSnapshot()
        snapshot.ingredients = readEntryFile(FolderLayout.ingredientsName, merge: Self.mergedIngredients) ?? IngredientsFile()
        snapshot.pantry = readEntryFile(FolderLayout.pantryName, merge: Self.mergedPantry) ?? PantryFile()
        snapshot.shopping = readEntryFile(FolderLayout.shoppingName, merge: Self.mergedShopping) ?? ShoppingFile()

        for name in ICloudFiles.listing(of: recipesURL).sorted() {
            if let real = ICloudFiles.placeholders(in: [name], isKnown: ICloudFiles.isKnownInRecipes).first {
                // A recipe of the same name that is on disk too is read below, and its reason, if any, replaces this one.
                let path = "\(FolderLayout.recipesFolder)/\(real)"
                if !existing.contains(path) { readOnly[path] = ReadOnlyReason.notDownloaded }
                continue
            }
            guard let id = FolderLayout.recipeID(ofFileNamed: name) else { continue }
            if let recipe = readRecipe(id: id) { snapshot.recipes[id] = recipe }
        }
        snapshot.readOnly = readOnly
        snapshot.conflictBackups = backups
        noteStep(of: snapshot)
        return snapshot
    }

    /// The step-log lines of a load: the files that are only in iCloud now, the ones that arrived since the last load,
    /// and the read itself. Kinds and counts only.
    private func noteStep(of snapshot: StoreSnapshot) {
        let missing = Set(readOnly.filter { $0.value == ReadOnlyReason.notDownloaded }.keys)
        let changes = Self.transitions(waiting: waiting, missing: missing, existing: existing)
        changes.notDownloaded.forEach { StepLog.note(.fileNotDownloaded($0)) }
        changes.arrived.forEach { StepLog.note(.fileArrived($0)) }
        waiting = missing
        StepLog.note(.folderRead(files: Self.downloadedEntryFiles(existing: existing, missing: missing),
                                 recipes: snapshot.recipes.count))
    }

    /// Which files turned cloud-only (in `missing`, not in `waiting`) and which arrived (in `waiting`, no longer
    /// `missing`, read from disk now: in `existing`), by kind, in path order. Paths of no known kind are left out.
    nonisolated static func transitions(waiting: Set<String>, missing: Set<String>, existing: Set<String>)
        -> (notDownloaded: [StepLogFile], arrived: [StepLogFile]) {
        (missing.subtracting(waiting).sorted().compactMap { StepLogFile(path: $0) },
         waiting.subtracting(missing).filter { existing.contains($0) }.sorted().compactMap { StepLogFile(path: $0) })
    }

    /// How many of the three entry files are on this device: read from disk, not only in iCloud.
    nonisolated static func downloadedEntryFiles(existing: Set<String>, missing: Set<String>) -> Int {
        [FolderLayout.ingredientsName, FolderLayout.pantryName, FolderLayout.shoppingName]
            .filter { existing.contains($0) && !missing.contains($0) }.count
    }

    /// Reads one entry file after merging its conflict versions. Nil when it is missing or read-only (then recorded).
    /// A conflict version of a newer `version` leaves every version as it is and makes the file read-only: this build
    /// must not write over what a newer build wrote.
    private func readEntryFile<F: Decodable>(_ name: String, merge: @escaping ([Data], Date) -> Data?) -> F? {
        let url = folder.appending(path: name), date = now()
        var newer = false
        // A failed merge leaves every version as it is; the current file is still read below.
        _ = try? resolver.merge(url) { versions in
            newer = Self.anyNewer(versions)
            return newer ? nil : merge(versions, date)
        }
        let file = read(F.self, path: name)
        if newer {
            readOnly[name] = ReadOnlyReason.newerVersion
            return nil
        }
        return file
    }

    /// Reads one recipe file after settling its conflict versions. Nil when it is read-only (then recorded). A backup
    /// written for a losing version is added to `backups`; a version of a newer `version` makes the file read-only.
    private func readRecipe(id: String) -> Recipe? {
        let path = FolderLayout.recipePath(id), url = folder.appending(path: path)
        var newer = false
        // A failed backup throws before any version is removed: every version stays, the current file is read below.
        let backup = try? resolver.settle(url, { versions in
            newer = Self.anyNewer(versions.map(\.data))
            return Self.recipeConflictPlan(versions.map(\.data))
        }, now())
        if let backup, let backupPath = relativePath(of: backup) { backups.append(backupPath) }
        let recipe = read(Recipe.self, path: path)
        if newer {
            readOnly[path] = ReadOnlyReason.newerVersion
            return nil
        }
        guard let recipe else { return nil }
        guard recipe.id == id else {
            // Saving it would write another file than the one read: never rewrite it.
            readOnly[path] = ReadOnlyReason.unreadable
            return nil
        }
        return recipe
    }

    /// `url`'s path relative to the folder (`recipes/<id>.conflict-….json`); nil outside it.
    private func relativePath(of url: URL) -> String? {
        let inner = UserFolder.pathComponents(url), outer = UserFolder.pathComponents(folder)
        guard inner.count > outer.count, Array(inner.prefix(outer.count)) == outer else { return nil }
        return inner.dropFirst(outer.count).joined(separator: "/")
    }

    /// The decoded file at `path`; nil when there is none, or when it is read-only (recorded with its reason).
    private func read<T: Decodable>(_ type: T.Type, path: String) -> T? {
        let data: Data?
        do {
            data = try CoordinatedFiles.read(folder.appending(path: path))
        } catch FileError.notDownloaded {
            existing.insert(path)
            readOnly[path] = ReadOnlyReason.notDownloaded
            return nil
        } catch {
            readOnly[path] = ReadOnlyReason.unreadable
            return nil
        }
        guard let data else { return nil }
        existing.insert(path)
        readOnly[path] = nil
        do {
            return try Self.decodeChecked(T.self, from: data)
        } catch {
            readOnly[path] = Self.reason(error)
            return nil
        }
    }

    private nonisolated static func requestDownloads(in folder: URL, isKnown: (String) -> Bool) {
        ICloudFiles.request(folder: folder, names: ICloudFiles.listing(of: folder), isKnown: isKnown) { url in
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
    }

    // MARK: Entry files

    func saveIngredients(_ file: IngredientsFile) async throws -> IngredientsFile {
        try saveEntryFile(file, path: FolderLayout.ingredientsName) { memory, disk, date in
            var merged = EntryMerge.merge(memory, disk ?? IngredientsFile())
            merged.ingredients = Self.pruned(merged.ingredients, id: \.id, now: date).inFileOrder()
            return merged
        }
    }

    func savePantry(_ file: PantryFile) async throws -> PantryFile {
        try saveEntryFile(file, path: FolderLayout.pantryName) { memory, disk, date in
            var merged = EntryMerge.merge(memory, disk ?? PantryFile())
            merged.items = EntryMerge.pruneTombstones(merged.items, now: date)
            return merged
        }
    }

    func saveShopping(_ file: ShoppingFile) async throws -> ShoppingFile {
        try saveEntryFile(file, path: FolderLayout.shoppingName) { memory, disk, date in
            var merged = EntryMerge.merge(memory, disk ?? ShoppingFile())
            merged.items = Self.pruned(merged.items, id: \.id, now: date)
            return merged
        }
    }

    /// One coordinated write: read the file on disk, merge `file` into it, write the result, return it.
    private func saveEntryFile<F: Codable>(_ file: F, path: String, merge: (F, F?, Date) -> F) throws -> F {
        try refuseIfReadOnly(path)
        let date = now(), creating = !existing.contains(path)
        do {
            let merged = try CoordinatedFiles.writeChecked(to: folder.appending(path: path), creating: creating) { onDisk in
                let disk = try onDisk.map { try Self.decodeChecked(F.self, from: $0) }
                let merged = merge(file, disk, date)
                return (try Self.encode(merged), merged)
            }
            existing.insert(path)
            return merged
        } catch FileError.appeared {
            // The file arrived after the load: nothing was written; the next save merges with it.
            existing.insert(path)
            throw FileError.appeared
        }
    }

    // MARK: Recipes

    func saveRecipe(_ recipe: Recipe) async throws {
        try Self.checkID(recipe.id)
        let path = FolderLayout.recipePath(recipe.id)
        try refuseIfReadOnly(path)
        try CoordinatedFiles.makeFolder(folder.appending(path: FolderLayout.recipesFolder))
        let data = try Self.encode(recipe)
        do {
            try CoordinatedFiles.writeChecked(data, to: folder.appending(path: path), creating: !existing.contains(path),
                                              refusal: Self.recipeRefusal)
            existing.insert(path)
        } catch FileError.appeared {
            existing.insert(path)
            throw FileError.appeared
        }
    }

    func deleteRecipe(id: String) async throws {
        try Self.checkID(id)
        let path = FolderLayout.recipePath(id)
        try refuseIfReadOnly(path)
        try CoordinatedFiles.removeChecked(folder.appending(path: path), refusal: Self.recipeRefusal)
        existing.remove(path)
        // Only the photo `saveImage` wrote for this id: a recipe's `image` field may name a photo another recipe uses.
        // The recipe is gone: a photo left behind is only a stray file, so its removal does not fail the delete.
        try? CoordinatedFiles.removeChecked(folder.appending(path: FolderLayout.imagesFolder).appending(path: "\(id).jpg"))
    }

    // MARK: Photos

    func saveImage(_ jpeg: Data, recipeId: String) async throws -> String {
        try Self.checkID(recipeId)
        let name = "\(recipeId).jpg"
        try CoordinatedFiles.makeFolder(folder.appending(path: FolderLayout.imagesFolder))
        try CoordinatedFiles.write(jpeg, to: folder.appending(path: FolderLayout.imagesFolder).appending(path: name))
        return name
    }

    /// Only the last path component of `name` is used, so the URL is always inside `images/`.
    nonisolated func imageURL(_ name: String) -> URL {
        folder.appending(path: FolderLayout.imagesFolder).appending(path: URL(fileURLWithPath: name).lastPathComponent)
    }

    // MARK: Changes

    /// Each call watches the folder with its own presenter, until the stream is no longer iterated.
    nonisolated func changes() -> AsyncStream<String> {
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        let presenter = FolderPresenter()
        presenter.start(folder: folder) { path in continuation.yield(path) }
        continuation.onTermination = { _ in presenter.stop() }
        return stream
    }

    // MARK: Rules

    private func refuseIfReadOnly(_ path: String) throws {
        guard let reason = readOnly[path] else { return }
        throw FileError.notRewritable(newerVersion: reason == ReadOnlyReason.newerVersion)
    }

    private nonisolated static func checkID(_ id: String) throws {
        guard FolderLayout.recipeID(ofFileNamed: "\(id).json") == id else { throw FileError.invalidName }
    }

    private nonisolated static func recipeRefusal(_ onDisk: Data) -> FileError? {
        do {
            _ = try decodeChecked(Recipe.self, from: onDisk)
            return nil
        } catch {
            return error
        }
    }

    /// `entries` without the tombstones older than 90 days, in their order.
    private nonisolated static func pruned<E: MergeableEntry>(_ entries: [E], id: (E) -> String, now: Date) -> [E] {
        let kept = EntryMerge.pruneTombstones(Dictionary(entries.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a }),
                                              now: now)
        return entries.filter { kept[id($0)] != nil }
    }

    /// The `version` of a file, read before the file is decoded (a type such as `Recipe` does not keep it).
    private nonisolated struct VersionPeek: Decodable {
        let version: Int
    }

    /// Decodes a file of this app, or says why it must not be rewritten: a `version` above 1 is `newerVersion`; malformed
    /// JSON, a missing or non-integer `version`, a `version` below 1 and any decode error (an unknown category or type)
    /// are not readable. The version is checked before the type is decoded.
    nonisolated static func decodeChecked<T: Decodable>(_ type: T.Type, from data: Data) throws(FileError) -> T {
        let decoder = ModelCoding.decoder()
        guard let peek = try? decoder.decode(VersionPeek.self, from: data) else {
            throw .notRewritable(newerVersion: false)
        }
        if peek.version > FolderLayout.fileVersion { throw .notRewritable(newerVersion: true) }
        guard peek.version >= 1, let value = try? decoder.decode(T.self, from: data) else {
            throw .notRewritable(newerVersion: false)
        }
        return value
    }

    /// The Turkish reason shown for a file this run must not write.
    nonisolated static func reason(_ error: FileError) -> String {
        switch error {
        case .notDownloaded: ReadOnlyReason.notDownloaded
        case .notRewritable(newerVersion: true): ReadOnlyReason.newerVersion
        case .notRewritable(newerVersion: false), .appeared, .invalidName: ReadOnlyReason.unreadable
        }
    }

    nonisolated static func encode<T: Encodable>(_ value: T) throws -> Data {
        var data = try ModelCoding.encoder().encode(value)
        data.append(0x0A)
        return data
    }

    // MARK: Conflict decisions

    /// Whether any of the versions was written by a newer build (`version` above 1).
    nonisolated static func anyNewer(_ versions: [Data]) -> Bool {
        let decoder = ModelCoding.decoder()
        return versions.contains { data in
            (try? decoder.decode(VersionPeek.self, from: data)).map { $0.version > FolderLayout.fileVersion } == true
        }
    }

    /// Which version of a recipe file wins (index 0 is the current file). A current file this app must not rewrite, or
    /// any version of a newer `version` (a newer build's file is never written over, nor demoted to a backup):
    /// `.leave`. Else the newest `updated` among the versions this app reads wins, but a version with no lines and no
    /// steps never wins over one with data; a tie keeps the earlier version. A malformed conflict version (not a newer
    /// one) never wins; it is saved beside the file like every other loser, so nothing is lost.
    nonisolated static func recipeConflictPlan(_ versions: [Data]) -> ConflictPlan {
        if anyNewer(versions) { return .leave }
        let recipes = versions.map { try? decodeChecked(Recipe.self, from: $0) }
        guard let current = recipes.first, current != nil else { return .leave }
        let readable = recipes.indices.filter { recipes[$0] != nil }
        let withData = readable.filter { recipes[$0].map { !$0.lines.isEmpty || !$0.steps.isEmpty } == true }
        let candidates = withData.isEmpty ? readable : withData
        let dates = recipes.map { $0?.updated ?? .distantPast }
        return .settle(winner: CoordinatedFiles.newest(of: dates, among: candidates))
    }

    /// The merge of every version of `ingredients.json` (index 0 is the current file), entry by entry, with old
    /// tombstones dropped, as bytes to write. Nil when any version is one this app cannot read: every version stays.
    nonisolated static func mergedIngredients(_ versions: [Data], now: Date) -> Data? {
        mergedVersions(versions) { (a: IngredientsFile, b: IngredientsFile) in EntryMerge.merge(a, b) } prune: { file in
            var file = file
            file.ingredients = pruned(file.ingredients, id: \.id, now: now).inFileOrder()
            return file
        }
    }

    /// The merge of every version of `pantry.json`; see `mergedIngredients`.
    nonisolated static func mergedPantry(_ versions: [Data], now: Date) -> Data? {
        mergedVersions(versions) { (a: PantryFile, b: PantryFile) in EntryMerge.merge(a, b) } prune: { file in
            var file = file
            file.items = EntryMerge.pruneTombstones(file.items, now: now)
            return file
        }
    }

    /// The merge of every version of `shopping.json`, in merged order; see `mergedIngredients`.
    nonisolated static func mergedShopping(_ versions: [Data], now: Date) -> Data? {
        mergedVersions(versions) { (a: ShoppingFile, b: ShoppingFile) in EntryMerge.merge(a, b) } prune: { file in
            var file = file
            file.items = pruned(file.items, id: \.id, now: now)
            return file
        }
    }

    private nonisolated static func mergedVersions<F: Codable>(_ versions: [Data], merge: (F, F) -> F,
                                                               prune: (F) -> F) -> Data? {
        var files: [F] = []
        for data in versions {
            guard let file = try? decodeChecked(F.self, from: data) else { return nil }
            files.append(file)
        }
        guard let first = files.first else { return nil }
        return try? encode(prune(files.dropFirst().reduce(first, merge)))
    }
}

/// The `NSFileVersion` plumbing of `FolderStore`: thin, so the decisions stay in pure functions. Tests pass a fake that
/// calls the decision with chosen versions, since a real conflict version needs two devices.
nonisolated struct ConflictResolver: Sendable {
    /// Settles a recipe file's versions by the plan; returns the first backup written, nil when nothing was settled.
    var settle: @Sendable (_ url: URL, _ plan: ([(date: Date, data: Data)]) -> ConflictPlan, _ now: Date) throws -> URL?
    /// Merges an entry file's versions (nil from the merge: leave them); true when merged.
    var merge: @Sendable (_ url: URL, _ merge: ([Data]) -> Data?) throws -> Bool

    static let files = ConflictResolver(
        settle: { url, plan, now in try CoordinatedFiles.settleConflicts(of: url, plan: plan, backupsAt: now) },
        merge: { url, merge in try CoordinatedFiles.mergeConflicts(of: url, merge: merge) })
}
