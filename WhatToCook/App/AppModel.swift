import Foundation
import Observation

/// The state the views read. Every user action changes memory first, then saves through the store on one serial path:
/// saves, loads and reloads run one after the other, in the order they were asked for.
@MainActor @Observable
final class AppModel {
    /// Every ingredient by id, tombstones (`deleted`) included: the file needs them to merge. Views skip `deleted`.
    private(set) var ingredients: [String: Ingredient] = [:]
    private(set) var pantry: [String: PantryEntry] = [:]
    private(set) var recipes: [String: Recipe] = [:]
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

    init(store: RecipeStore, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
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
        ingredients = EntryMerge.merge(ingredients, disk)
    }

    private func mergePantry(_ file: PantryFile) {
        pantryFileInfo = file
        pantry = EntryMerge.merge(pantry, file.items)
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
            // Recipes with a queued job keep the memory version (a pending delete stays deleted).
            var merged = snapshot.recipes.filter { pendingRecipes[$0.key] == nil }
            for id in pendingRecipes.keys { merged[id] = recipes[id] }
            recipes = merged
            readOnly = snapshot.readOnly
            // Only the load that settled a conflict reports it; a later empty list must not hide the notice.
            if let path = snapshot.conflictBackups.first {
                message = "Bir tarifin iki farklı sürümü vardı; eski sürüm şuraya kaydedildi: \(path)"
            }
        } catch {
            message = "Klasör okunamadı: \(error.localizedDescription)"
        }
    }

    /// Reloads on every change in the folder; a burst of events costs one reload.
    func watch() async {
        var scheduled = false
        for await path in store.changes() {
            noteImageChanged(path: path)
            if scheduled { continue }
            scheduled = true
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                scheduled = false
                await self.load()
            }
        }
    }

    // MARK: Pantry

    func setPresent(_ ingredientId: String, _ present: Bool) async {
        guard !isBlocked(FolderLayout.pantryName) else { return }
        pantry[ingredientId] = PantryEntry(present: present, changed: stamp(after: pantry[ingredientId]?.changed),
                                           extra: pantry[ingredientId]?.extra ?? [:])
        await savePantry()
    }

    @discardableResult
    private func savePantry() async -> Bool {
        await serial {
            var file = self.pantryFileInfo
            file.items = self.pantry
            do {
                self.mergePantry(try await self.store.savePantry(file))
                return true
            } catch {
                await self.reload()
                self.fail(error)
                return false
            }
        }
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
        let used = Readiness.usage(of: id, in: Array(recipes.values))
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
    func save(_ recipe: Recipe, photo: Data?) async -> Bool {
        guard !isBlocked(FolderLayout.recipePath(recipe.id)) else { return false }
        var recipe = recipe
        // Never earlier than the recipe it replaces: a file written by a faster clock must not win over this edit.
        recipe.updated = stamp(after: recipes[recipe.id]?.updated)
        // A save without a photo keeps the one memory already has (an earlier save may have just stored it).
        if recipe.image == nil, photo == nil, let kept = recipes[recipe.id]?.image { recipe.image = kept }
        recipes[recipe.id] = recipe
        let toSave = recipe
        beginRecipeJob(recipe.id)
        return await serial { () -> Bool in
            var recipe = toSave
            // An earlier queued save may have stored a photo this one does not know about: keep it.
            if recipe.image == nil, let kept = self.recipes[recipe.id]?.image { recipe.image = kept }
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
            }
        }
    }
}
