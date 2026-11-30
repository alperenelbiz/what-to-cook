import Foundation

/// The store on one folder of JSON files (spec 7.2): `ingredients.json`, `pantry.json`, `recipes/<id>.json` and
/// `images/<id>.jpg`. Every read and write goes through `CoordinatedFiles`; one actor keeps the writes on one serial path.
///
/// Rules:
/// - The entry files (`ingredients.json`, `pantry.json`) are merged with the file on disk inside every coordinated write
///   (merge-before-write), so a change made by `wtc.py` or the other device since the last read is kept. Tombstones
///   older than 90 days are dropped on write. Their iCloud conflict versions are merged in, then removed.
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

    init(folder: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.folder = folder
        self.now = now
    }

    // MARK: Loading

    func load() async throws -> StoreSnapshot {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            // A folder that is gone must not load as empty: the app would show nothing and its saves would fail.
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path])
        }
        readOnly = [:]
        existing = []
        let recipesURL = folder.appending(path: FolderLayout.recipesFolder)
        Self.requestDownloads(in: folder, isKnown: ICloudFiles.isKnownInFolder)
        Self.requestDownloads(in: recipesURL, isKnown: ICloudFiles.isKnownInRecipes)

        var snapshot = StoreSnapshot()
        snapshot.ingredients = readEntryFile(FolderLayout.ingredientsName, merge: Self.mergedIngredients) ?? IngredientsFile()
        snapshot.pantry = readEntryFile(FolderLayout.pantryName, merge: Self.mergedPantry) ?? PantryFile()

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
        return snapshot
    }

    /// Reads one entry file after merging its conflict versions. Nil when it is missing or read-only (then recorded).
    private func readEntryFile<F: Decodable>(_ name: String, merge: @escaping ([Data], Date) -> Data?) -> F? {
        let url = folder.appending(path: name), date = now()
        // A failed merge leaves every version as it is; the current file is still read below.
        _ = try? CoordinatedFiles.mergeConflicts(of: url) { merge($0, date) }
        return read(F.self, path: name)
    }

    /// Reads one recipe file after settling its conflict versions. Nil when it is read-only (then recorded).
    private func readRecipe(id: String) -> Recipe? {
        let path = FolderLayout.recipePath(id), url = folder.appending(path: path)
        // A failed backup throws before any version is removed: every version stays, the current file is read below.
        _ = try? CoordinatedFiles.settleConflicts(of: url, plan: { Self.recipeConflictPlan($0.map(\.data)) },
                                                  backupsAt: now())
        guard let recipe = read(Recipe.self, path: path) else { return nil }
        guard recipe.id == id else {
            // Saving it would write another file than the one read: never rewrite it.
            readOnly[path] = ReadOnlyReason.unreadable
            return nil
        }
        return recipe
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
            merged.ingredients = Self.pruned(merged.ingredients, now: date)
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
        var image: String?
        try CoordinatedFiles.removeChecked(folder.appending(path: path)) { onDisk in
            if let reason = Self.recipeRefusal(onDisk) { return reason }
            image = (try? Self.decodeChecked(Recipe.self, from: onDisk))?.image
            return nil
        }
        existing.remove(path)
        // The recipe is gone: a photo left behind is only a stray file, so its removal does not fail the delete.
        var names = ["\(id).jpg"]
        if let image, FolderLayout.isPlainName(image), !names.contains(image) { names.append(image) }
        for name in names {
            try? CoordinatedFiles.removeChecked(folder.appending(path: FolderLayout.imagesFolder).appending(path: name))
        }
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

    private nonisolated static func pruned(_ ingredients: [Ingredient], now: Date) -> [Ingredient] {
        let kept = EntryMerge.pruneTombstones(Dictionary(ingredients.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                                              now: now)
        return ingredients.filter { kept[$0.id] != nil }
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

    /// Which version of a recipe file wins (index 0 is the current file). A current file this app must not rewrite:
    /// `.leave`. Else the newest `updated` among the versions this app reads wins, but a version with no lines and no
    /// steps never wins over one with data; a tie keeps the earlier version. A conflict version this app cannot read never
    /// wins; it is saved beside the file like every other loser, so nothing is lost.
    nonisolated static func recipeConflictPlan(_ versions: [Data]) -> ConflictPlan {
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
            file.ingredients = pruned(file.ingredients, now: now)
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
