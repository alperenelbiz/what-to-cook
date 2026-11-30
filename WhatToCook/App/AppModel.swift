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

    // MARK: Serial path

    private func serial<T: Sendable>(_ work: @escaping @MainActor () async -> T) async -> T {
        let previous = tail
        let task = Task { () -> T in
            await previous?.value
            return await work()
        }
        tail = Task { _ = await task.value }
        return await task.value
    }

    private func fail(_ error: Error) {
        message = "Değişiklik kaydedilemedi: \(error.localizedDescription)"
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
            ingredientsFileInfo = snapshot.ingredients
            pantryFileInfo = snapshot.pantry
            ingredients = Dictionary(snapshot.ingredients.ingredients.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            pantry = snapshot.pantry.items
            recipes = snapshot.recipes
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
        for await _ in store.changes() {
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
        pantry[ingredientId] = PantryEntry(present: present, changed: now(),
                                           extra: pantry[ingredientId]?.extra ?? [:])
        await savePantry()
    }

    private func savePantry() async {
        await serial {
            var file = self.pantryFileInfo
            file.items = self.pantry
            do {
                let merged = try await self.store.savePantry(file)
                self.pantryFileInfo = merged
                self.pantry = merged.items
            } catch {
                self.fail(error)
                await self.reload()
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
        await saveIngredients()
        return ingredient
    }

    func updateIngredient(_ ingredient: Ingredient) async {
        guard !isBlocked(FolderLayout.ingredientsName) else { return }
        var changed = ingredient
        changed.changed = now()
        ingredients[changed.id] = changed
        await saveIngredients()
    }

    /// Returns the recipes that use the ingredient and changes nothing when there are any; otherwise writes a tombstone.
    func deleteIngredient(_ id: String) async -> [Recipe] {
        let used = Readiness.usage(of: id, in: Array(recipes.values))
        guard used.isEmpty else { return used }
        guard !isBlocked(FolderLayout.ingredientsName), var ingredient = ingredients[id] else { return [] }
        ingredient.deleted = true
        ingredient.changed = now()
        ingredients[id] = ingredient
        await saveIngredients()
        return []
    }

    private func saveIngredients() async {
        await serial {
            var file = self.ingredientsFileInfo
            file.ingredients = Array(self.ingredients.values)
            do {
                let merged = try await self.store.saveIngredients(file)
                self.ingredientsFileInfo = merged
                self.ingredients = Dictionary(merged.ingredients.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            } catch {
                self.fail(error)
                await self.reload()
            }
        }
    }

    // MARK: Recipes

    /// `photo` is already scaled JPEG (`PhotoScaler`).
    func save(_ recipe: Recipe, photo: Data?) async {
        guard !isBlocked(FolderLayout.recipePath(recipe.id)) else { return }
        var recipe = recipe
        recipe.updated = now()
        recipes[recipe.id] = recipe
        let toSave = recipe
        await serial {
            var recipe = toSave
            do {
                if let photo {
                    recipe.image = try await self.store.saveImage(photo, recipeId: recipe.id)
                }
                try await self.store.saveRecipe(recipe)
                self.recipes[recipe.id] = recipe
            } catch {
                self.fail(error)
                await self.reload()
            }
        }
    }

    func deleteRecipe(_ id: String) async {
        guard !isBlocked(FolderLayout.recipePath(id)) else { return }
        recipes[id] = nil
        await serial {
            do {
                try await self.store.deleteRecipe(id: id)
            } catch {
                self.fail(error)
                await self.reload()
            }
        }
    }
}
