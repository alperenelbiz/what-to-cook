import Foundation
import Observation

/// The state the views read. Every user action changes memory first, then saves through the store on one serial path:
/// saves, loads and reloads run one after the other, in the order they were asked for.
@MainActor @Observable
final class AppModel {
    /// Every ingredient by id, tombstones (`deleted`) included: the file needs them to merge. Views skip `deleted`.
    private(set) var ingredients: [String: Ingredient] = [:] { didSet { dataChanged() } }
    private(set) var pantry: [String: PantryEntry] = [:] { didSet { dataChanged() } }
    /// Every shopping item by id, removed ones (tombstones) included: the file needs them to merge. Views skip `removed`.
    private(set) var shopping: [String: ShoppingItem] = [:]
    private(set) var recipes: [String: Recipe] = [:] {
        didSet { usageCache = nil; dataChanged() }
    }
    /// Files this run must not write, by path relative to the folder, with the Turkish reason.
    private(set) var readOnly: [String: String] = [:]
    /// Per recipe id, a number that grows whenever its photo file changed on disk or was replaced by a save: a view
    /// that loads the photo includes it in what triggers a new load (the file name stays `<id>.jpg`).
    private(set) var imageVersions: [String: Int] = [:]
    /// The last thing the user must be told. The view clears it.
    var message: String?

    @ObservationIgnored private let store: RecipeStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var tail: Task<Void, Never>?
    // Versions and unknown keys of the files, kept so a rewrite does not lose them (spec 7.2).
    @ObservationIgnored private var ingredientsFileInfo = IngredientsFile()
    @ObservationIgnored private var pantryFileInfo = PantryFile()
    @ObservationIgnored private var shoppingFileInfo = ShoppingFile()
    /// How long the "Geri al" bar of a check stays.
    @ObservationIgnored private let undoWindow: Duration
    /// Waits out the undo window; throws when cancelled. Tests inject one they end by hand.
    @ObservationIgnored private let undoSleep: @Sendable (Duration) async throws -> Void

    /// How long after a burst with a recipe path `watch` loads once more: the store checks unchanged recipe files for
    /// conflicts only every `FolderStore.conflictScanInterval`, so a conflict that arrived inside that window is settled
    /// by this load. Tests shorten it.
    @ObservationIgnored private let conflictFollowUp: Duration

    init(store: RecipeStore, now: @escaping () -> Date = Date.init, undoWindow: Duration = .seconds(4),
         conflictFollowUp: Duration = .seconds(FolderStore.conflictScanInterval),
         undoSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.store = store
        self.now = now
        self.undoWindow = undoWindow
        self.conflictFollowUp = conflictFollowUp
        self.undoSleep = undoSleep
    }

    // MARK: Derived data

    /// Grows whenever `recipes`, `pantry` or `ingredients` is assigned. The derived-data accessors read it, so a view
    /// that calls them is re-rendered when the data changes; the caches themselves are not observed.
    private var revision = 0
    @ObservationIgnored private var usageCache: [String: [Recipe]]?
    @ObservationIgnored private var readinessCache: [String: (lines: [IngredientLine], result: RecipeReadiness)] = [:]

    private func dataChanged() {
        revision += 1
        readinessCache.removeAll(keepingCapacity: true)
    }

    /// The recipes that link `ingredientId`, by name (index built once per change of the recipes).
    func usage(of ingredientId: String) -> [Recipe] {
        _ = revision
        if usageCache == nil { usageCache = Readiness.usageIndex(recipes.values) }
        return usageCache?[ingredientId] ?? []
    }

    /// `Readiness.of` for the current data, computed once per recipe until the data changes. A cached result is
    /// used only for the same lines, so a stale or edited copy of a recipe is never answered with another's result.
    func readiness(of recipe: Recipe) -> RecipeReadiness {
        _ = revision
        if let hit = readinessCache[recipe.id], hit.lines == recipe.lines { return hit.result }
        let result = Readiness.of(recipe, ingredients: ingredients, pantry: pantry)
        readinessCache[recipe.id] = (recipe.lines, result)
        return result
    }

    func imageVersion(_ recipeId: String) -> Int { imageVersions[recipeId, default: 0] }

    /// A change in the folder at `path` (relative): a photo `images/<id>.jpg` bumps that recipe's version.
    func noteImageChanged(path: String) {
        let prefix = FolderLayout.imagesFolder + "/", suffix = ".jpg"
        guard path.hasPrefix(prefix), path.hasSuffix(suffix), path.count > prefix.count + suffix.count else { return }
        imageVersions[String(path.dropFirst(prefix.count).dropLast(suffix.count)), default: 0] += 1
    }

    /// Where a recipe's photo file is (it may not exist: the view shows a placeholder then).
    func imageURL(_ name: String) -> URL { store.imageURL(name) }

    /// The `changed` stamp of a local edit: never earlier than the entry it was made from, so a clock that runs behind
    /// (or a file written by a faster clock) cannot make the entry merge win over the edit.
    private func stamp(after previous: Date?) -> Date {
        guard let previous else { return now() }
        return max(now(), previous.addingTimeInterval(0.001))
    }

    // MARK: Serial path

    private func serial<T: Sendable>(_ work: @escaping @MainActor () async -> T) async -> T {
        let previous = tail
        let task = Task { () -> T in
            await previous?.value
            return await work()
        }
        let mine = Task { _ = await task.value }
        tail = mine
        queued += 1
        defer { queued -= 1 }
        return await task.value
    }

    /// Jobs on the serial path that have not ended.
    @ObservationIgnored private var queued = 0

    /// True while a save, load or delete is queued or running.
    var hasPendingWork: Bool { queued > 0 }

    /// Returns when every job queued so far (and any queued while waiting) has ended. The Mac calls it before it quits.
    func flush() async {
        while let last = tail {
            await last.value
            if tail == last { return }
        }
    }

    private func fail(_ error: Error) {
        message = "Değişiklik kaydedilemedi: \(error.localizedDescription)"
    }

    /// Recipe ids with a queued or running save or delete: memory is the truth for them until the last job ends.
    @ObservationIgnored private var pendingRecipes: [String: Int] = [:]

    private func beginRecipeJob(_ id: String) { pendingRecipes[id, default: 0] += 1 }
    private func endRecipeJob(_ id: String) {
        let left = (pendingRecipes[id] ?? 1) - 1
        pendingRecipes[id] = left > 0 ? left : nil
    }

    /// Entry-level merge: an edit made after the file was read has a later `changed` and survives; real changes from
    /// disk still arrive. An own write echoed back is harmless.
    private func mergeIngredients(_ file: IngredientsFile) {
        ingredientsFileInfo = file
        let disk = Dictionary(file.ingredients.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let merged = EntryMerge.merge(ingredients, disk)
        if ingredients != merged { ingredients = merged }
    }

    private func mergePantry(_ file: PantryFile) {
        pantryFileInfo = file
        let merged = EntryMerge.merge(pantry, file.items)
        if pantry != merged { pantry = merged }
    }

    private func mergeShopping(_ file: ShoppingFile) {
        shoppingFileInfo = file
        let disk = Dictionary(file.items.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let merged = EntryMerge.merge(shopping, disk)
        if shopping != merged { shopping = merged }
    }

    /// Blocks an edit of a read-only file and says why.
    private func isBlocked(_ path: String) -> Bool {
        guard let reason = readOnly[path] else { return false }
        message = "Değişiklik yapılamadı: \(reason)"
        return true
    }

    // MARK: Loading

    func load() async {
        await serial { await self.reload() }
    }

    private func reload() async {
        do {
            let snapshot = try await store.load()
            mergeIngredients(snapshot.ingredients)
            mergePantry(snapshot.pantry)
            mergeShopping(snapshot.shopping)
            // Recipes with a queued job keep the memory version (a pending delete stays deleted).
            var merged = snapshot.recipes.filter { pendingRecipes[$0.key] == nil }
            for id in pendingRecipes.keys { merged[id] = recipes[id] }
            // Assign only on a difference (not through inout: that would notify observers anyway).
            if recipes != merged { recipes = merged }
            if readOnly != snapshot.readOnly { readOnly = snapshot.readOnly }
            // Only the load that settled a conflict reports it; a later empty list must not hide the notice.
            if let path = snapshot.conflictBackups.first {
                message = "Bir tarifin iki farklı sürümü vardı; eski sürüm şuraya kaydedildi: \(path)"
            }
        } catch {
            message = "Klasör okunamadı: \(error.localizedDescription)"
        }
    }

    /// The app went to the background (iPhone). Only the log: the caller flushes inside its background task, so queued
    /// writes finish and nothing new is started.
    func sceneWentToBackground() {
        StepLog.note(.background)
    }

    /// The app is active again (iPhone): reads the folder through the same path as a folder change, so memory is
    /// merged with the files (a file another device wrote, or one that arrived from iCloud meanwhile) and never replaced.
    func sceneBecameActive() async {
        StepLog.note(.resume)
        await load()
    }

    /// Reloads on every change in the folder; a burst of events costs one reload.
    func watch() async {
        var scheduled = false, followUpPending = false, burstHasRecipe = false
        for await path in store.changes() {
            noteImageChanged(path: path)
            // A photo alone changes only its version; every other path (or one we cannot classify) reloads.
            if path.hasPrefix(FolderLayout.imagesFolder + "/") { continue }
            if path.hasPrefix(FolderLayout.recipesFolder + "/") { burstHasRecipe = true }
            if scheduled { continue }
            scheduled = true
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                scheduled = false
                let wantsFollowUp = burstHasRecipe && !followUpPending
                burstHasRecipe = false
                if wantsFollowUp { followUpPending = true }
                await self.load()
                guard wantsFollowUp else { return }
                // One more load once the store's conflict-scan window has passed, at most one waiting at a time.
                try? await Task.sleep(for: self.conflictFollowUp)
                followUpPending = false
                await self.load()
            }
        }
    }

    // MARK: Pantry

    /// Marking an ingredient present also takes its live item off the shopping list (unless `shopping.json` is
    /// read-only: the pantry is still written, the list stays as it is). Marking it missing adds nothing to the list.
    func setPresent(_ ingredientId: String, _ present: Bool) async {
        guard !isBlocked(FolderLayout.pantryName) else { return }
        pantry[ingredientId] = PantryEntry(present: present, changed: stamp(after: pantry[ingredientId]?.changed),
                                           extra: pantry[ingredientId]?.extra ?? [:])
        var listed = false
        if present, readOnly[FolderLayout.shoppingName] == nil, var item = shopping[ingredientId], !item.removed {
            item.removed = true
            item.changed = stamp(after: item.changed)
            shopping[ingredientId] = item
            listed = true
        }
        await saveFiles(pantry: true, shopping: listed)
    }

    /// Writes the files from memory in ONE job on the serial path, pantry first, so no other job runs between the two
    /// writes. Each file is built when the job runs, so it carries every edit made while the job was queued.
    @discardableResult
    private func saveFiles(pantry savesPantry: Bool, shopping savesShopping: Bool) async -> Bool {
        await serial {
            do {
                if savesPantry {
                    var file = self.pantryFileInfo
                    file.items = self.pantry
                    self.mergePantry(try await self.store.savePantry(file))
                }
                if savesShopping { try await self.writeShopping() }
                return true
            } catch {
                await self.reload()
                self.fail(error)
                return false
            }
        }
    }

    /// Only inside a serial job.
    private func writeShopping() async throws {
        var file = shoppingFileInfo
        file.items = shopping.values.sorted { $0.id < $1.id }
        mergeShopping(try await store.saveShopping(file))
    }

    // MARK: Shopping list

    /// What one check changed, so "Geri al" can put it back.
    struct ShoppingUndo: Equatable {
        let itemId: String
        let previousItem: ShoppingItem
        /// The pantry entry before the check; nil when there was none or the check did not touch the pantry.
        let previousPantry: PantryEntry?
    }

    /// The last check, while its "Geri al" bar shows (`undoWindow`).
    private(set) var pendingUndo: ShoppingUndo?
    /// Whether `pendingUndo`'s check wrote the pantry (the item had a live ingredient). Set with `pendingUndo`.
    @ObservationIgnored private var undoTouchesPantry = false
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?

    /// The text of the "Geri al" bar.
    var undoText: String? {
        guard let undo = pendingUndo else { return nil }
        if undoTouchesPantry, let id = undo.previousItem.ingredientId, let ingredient = ingredients[id] {
            return "\(ingredient.name) artık kilerde"
        }
        return "\(undo.previousItem.text ?? "") listeden çıktı"
    }

    /// The ingredient an item stands for, when it is live; a deleted or unknown one is nil (the item is then free text).
    private func liveIngredient(of item: ShoppingItem) -> Ingredient? {
        guard let id = item.ingredientId, let ingredient = ingredients[id], !ingredient.deleted else { return nil }
        return ingredient
    }

    /// Adds the recipe's missing ingredients. False when nothing was changed (file blocked, no such recipe, every
    /// missing one already listed for it, save failed); `message` says why when the user must know.
    @discardableResult
    func addMissing(of recipeId: String) async -> Bool {
        guard !isBlocked(FolderLayout.shoppingName), let recipe = recipes[recipeId] else { return false }
        let missing = Readiness.of(recipe, ingredients: ingredients, pantry: pantry).missing
        let updated = ShoppingRules.addMissing(missing, recipeId: recipeId, to: shopping, stamp: stamp(after:))
        guard updated != shopping else { return false }
        shopping = updated
        return await saveFiles(pantry: false, shopping: true)
    }

    /// Adds a free-text item. Text equal (Turkish case-folded, trimmed) to a live ingredient's name adds that
    /// ingredient instead, so checking it marks the pantry. False when nothing was changed (file blocked, text empty
    /// or already listed, save failed).
    @discardableResult
    func addFree(_ text: String) async -> Bool {
        guard !isBlocked(FolderLayout.shoppingName) else { return false }
        let folded = TurkishText.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if !folded.isEmpty,
           let match = ingredients.values.first(where: { !$0.deleted && TurkishText.fold($0.name) == folded }) {
            return await addToList(ingredientId: match.id)
        }
        let updated = ShoppingRules.addFree(text, to: shopping, id: UUID().uuidString.lowercased(), now: now())
        guard updated != shopping else { return false }
        shopping = updated
        return await saveFiles(pantry: false, shopping: true)
    }

    /// Adds an ingredient with no recipe. False when nothing was changed (file blocked, ingredient deleted or
    /// unknown, already listed, save failed).
    @discardableResult
    func addToList(ingredientId: String) async -> Bool {
        guard !isBlocked(FolderLayout.shoppingName) else { return false }
        guard let ingredient = ingredients[ingredientId], !ingredient.deleted else { return false }
        if let item = shopping[ingredientId], !item.removed { return false }
        // A revived tombstone keeps the keys this build does not know.
        shopping[ingredientId] = ShoppingItem(id: ingredientId, ingredientId: ingredientId, text: ingredient.name,
                                              changed: stamp(after: shopping[ingredientId]?.changed),
                                              extra: shopping[ingredientId]?.extra ?? [:])
        return await saveFiles(pantry: false, shopping: true)
    }

    /// Takes the item off the list. An item with a live ingredient also marks it present in the pantry; both files
    /// are written in one job. The "Geri al" bar shows for `undoWindow`.
    func check(_ itemId: String) async {
        guard !isBlocked(FolderLayout.shoppingName), let previous = shopping[itemId], !previous.removed else { return }
        let ingredient = liveIngredient(of: previous)
        if ingredient != nil, isBlocked(FolderLayout.pantryName) { return }
        var item = previous
        item.removed = true
        item.changed = stamp(after: previous.changed)
        shopping[itemId] = item
        var previousPantry: PantryEntry?
        if let ingredient {
            previousPantry = pantry[ingredient.id]
            pantry[ingredient.id] = PantryEntry(present: true, changed: stamp(after: previousPantry?.changed),
                                                extra: previousPantry?.extra ?? [:])
        }
        showUndo(ShoppingUndo(itemId: itemId, previousItem: previous, previousPantry: previousPantry),
                 touchesPantry: ingredient != nil)
        await saveFiles(pantry: ingredient != nil, shopping: true)
    }

    private func showUndo(_ undo: ShoppingUndo?, touchesPantry: Bool = false) {
        undoExpiry?.cancel()
        undoExpiry = nil
        pendingUndo = undo
        undoTouchesPantry = touchesPantry
        guard let undo else { return }
        let window = undoWindow, sleep = undoSleep
        undoExpiry = Task { [weak self] in
            try? await sleep(window)
            // A newer check cancelled this task; the equality check also covers a cancel that came too late.
            guard !Task.isCancelled, let self, self.pendingUndo == undo else { return }
            self.showUndo(nil)
        }
    }

    /// Puts back what the last check changed, with fresh stamps so the restore wins every merge. The pantry is written
    /// only when the check wrote it.
    func undoCheck() async {
        guard let undo = pendingUndo else { return }
        let touchesPantry = undoTouchesPantry
        let ingredientId = undo.previousItem.ingredientId
        guard !isBlocked(FolderLayout.shoppingName) else { return }
        if touchesPantry, isBlocked(FolderLayout.pantryName) { return }
        showUndo(nil)
        var item = undo.previousItem
        // A recipe deleted inside the window (its delete skipped the removed item) is not brought back.
        item.recipeIds.removeAll { recipes[$0] == nil }
        item.changed = stamp(after: shopping[undo.itemId]?.changed)
        shopping[undo.itemId] = item
        if touchesPantry, let ingredientId {
            // No entry before the check: the ingredient goes back to missing (the pantry has no tombstones).
            let before = undo.previousPantry
            pantry[ingredientId] = PantryEntry(present: before?.present ?? false,
                                               changed: stamp(after: pantry[ingredientId]?.changed),
                                               extra: before?.extra ?? [:])
        }
        await saveFiles(pantry: touchesPantry, shopping: true)
    }

    /// Takes the item off the list without touching the pantry.
    func removeFromList(_ itemId: String) async {
        guard !isBlocked(FolderLayout.shoppingName), var item = shopping[itemId], !item.removed else { return }
        item.removed = true
        item.changed = stamp(after: item.changed)
        shopping[itemId] = item
        await saveFiles(pantry: false, shopping: true)
    }

    // MARK: Ingredients

    func addIngredient(name: String, category: IngredientCategory) async -> Ingredient? {
        guard !isBlocked(FolderLayout.ingredientsName) else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            message = "Malzeme adı boş olamaz"
            return nil
        }
        let folded = TurkishText.fold(trimmed)
        if ingredients.values.contains(where: { !$0.deleted && TurkishText.fold($0.name) == folded }) {
            message = "\(trimmed) zaten var"
            return nil
        }
        let ingredient = Ingredient(id: UUID().uuidString.lowercased(), name: trimmed, category: category, changed: now())
        ingredients[ingredient.id] = ingredient
        // A failed save drops the entry inside the job, before a queued save can write it.
        guard await saveIngredients(rollback: ingredient.id) else { return nil }
        return ingredient
    }

    /// False when nothing was changed (file blocked, name empty or taken, save failed); `message` says why.
    @discardableResult
    func updateIngredient(_ ingredient: Ingredient) async -> Bool {
        guard !isBlocked(FolderLayout.ingredientsName) else { return false }
        let trimmed = ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            message = "Malzeme adı boş olamaz"
            return false
        }
        let folded = TurkishText.fold(trimmed)
        if ingredients.values.contains(where: { !$0.deleted && $0.id != ingredient.id && TurkishText.fold($0.name) == folded }) {
            message = "\(trimmed) zaten var"
            return false
        }
        let before = ingredients[ingredient.id]
        var changed = ingredient
        changed.name = trimmed
        changed.changed = stamp(after: before?.changed)
        ingredients[changed.id] = changed
        guard await saveIngredients(restore: before, id: changed.id, stamp: changed.changed) else { return false }
        return true
    }

    /// Returns the recipes that use the ingredient and changes nothing when there are any; otherwise writes a tombstone.
    func deleteIngredient(_ id: String) async -> [Recipe] {
        let used = usage(of: id)
        guard used.isEmpty else { return used }
        guard !isBlocked(FolderLayout.ingredientsName), var ingredient = ingredients[id] else { return [] }
        ingredient.deleted = true
        ingredient.changed = stamp(after: ingredient.changed)
        ingredients[id] = ingredient
        await saveIngredients()
        return []
    }

    @discardableResult
    private func saveIngredients(rollback: String? = nil, restore: Ingredient? = nil, id: String? = nil,
                                 stamp: Date? = nil) async -> Bool {
        await serial {
            var file = self.ingredientsFileInfo
            file.ingredients = Array(self.ingredients.values).inFileOrder()
            do {
                self.mergeIngredients(try await self.store.saveIngredients(file))
                return true
            } catch {
                // Never saved: the caller must not hold an id that does not exist.
                if let rollback { self.ingredients[rollback] = nil }
                // Only this edit is undone: a later edit of the same ingredient (another stamp) stays.
                if let restore, let id, self.ingredients[id]?.changed == stamp { self.ingredients[id] = restore }
                await self.reload()
                self.fail(error)
                return false
            }
        }
    }

    // MARK: Recipes

    /// `photo` is already scaled JPEG (`PhotoScaler`).
    /// False when the recipe was not saved (file blocked or disk failure); `message` says why.
    @discardableResult
    /// `removePhoto` drops the recipe's photo reference (the file in `images/` stays; the app never deletes it).
    func save(_ recipe: Recipe, photo: Data?, removePhoto: Bool = false) async -> Bool {
        guard !isBlocked(FolderLayout.recipePath(recipe.id)) else { return false }
        var recipe = recipe
        let dropsPhoto = removePhoto && photo == nil
        if dropsPhoto { recipe.image = nil }
        // Never earlier than the recipe it replaces: a file written by a faster clock must not win over this edit.
        recipe.updated = stamp(after: recipes[recipe.id]?.updated)
        // A save without a photo keeps the one memory already has (an earlier save may have just stored it).
        if !dropsPhoto, recipe.image == nil, photo == nil, let kept = recipes[recipe.id]?.image { recipe.image = kept }
        recipes[recipe.id] = recipe
        let toSave = recipe
        beginRecipeJob(recipe.id)
        return await serial { () -> Bool in
            var recipe = toSave
            // An earlier queued save may have stored a photo this one does not know about: keep it.
            if !dropsPhoto, recipe.image == nil, let kept = self.recipes[recipe.id]?.image { recipe.image = kept }
            do {
                if let photo {
                    recipe.image = try await self.store.saveImage(photo, recipeId: recipe.id)
                    self.imageVersions[recipe.id, default: 0] += 1
                    // Memory was set before queueing; only the photo name is new (unless the recipe is gone meanwhile).
                    if self.recipes[recipe.id] != nil { self.recipes[recipe.id]?.image = recipe.image }
                }
                try await self.store.saveRecipe(recipe)
                self.endRecipeJob(recipe.id)
                return true
            } catch {
                // A failed job stops pinning memory, so the reload brings back what is really on disk.
                self.endRecipeJob(recipe.id)
                await self.reload()
                self.fail(error)
                return false
            }
        }
    }

    func deleteRecipe(_ id: String) async {
        guard !isBlocked(FolderLayout.recipePath(id)) else { return }
        recipes[id] = nil
        beginRecipeJob(id)
        await serial {
            do {
                try await self.store.deleteRecipe(id: id)
                self.endRecipeJob(id)
            } catch {
                self.endRecipeJob(id)
                await self.reload()
                self.fail(error)
                return
            }
            // Only once the recipe is gone: a failed delete brings the recipe back and leaves the list as it was.
            // Done inside the job, on memory as it is then, so list edits made while the job was queued are kept.
            guard self.readOnly[FolderLayout.shoppingName] == nil else { return }
            let updated = ShoppingRules.removingRecipe(id, from: self.shopping, stamp: self.stamp(after:))
            guard updated != self.shopping else { return }
            self.shopping = updated
            do {
                try await self.writeShopping()
            } catch {
                await self.reload()
                self.fail(error)
            }
        }
    }
}
