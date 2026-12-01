import Foundation
import Testing
@testable import WhatToCook

/// In-memory store: records what the model saved.
actor FakeStore: RecipeStore {
    var snapshot: StoreSnapshot
    var pantrySaves: [PantryFile] = []
    var shoppingSaves: [ShoppingFile] = []
    var ingredientSaves: [IngredientsFile] = []
    var recipeSaves: [Recipe] = []
    var deletedRecipes: [String] = []
    var images: [String: Data] = [:]
    var failSaves = false
    /// The next ingredients save fails, later ones succeed.
    var failOnce = false
    /// "pantry", "shopping" or "recipe": the next such save waits until `release()`.
    var holdNext: String?
    var held: [CheckedContinuation<Void, Never>] = []
    var loadOverride: StoreSnapshot?
    /// How many times `load()` ran.
    var loadCount = 0
    /// Paths `changes()` yields (then the stream finishes).
    nonisolated let changePaths: [String]
    /// The wait before each path of `changePaths` after the first.
    nonisolated let changeGap: Duration

    init(_ snapshot: StoreSnapshot = StoreSnapshot(), changes: [String] = [], changeGap: Duration = .zero) {
        self.snapshot = snapshot
        self.changePaths = changes
        self.changeGap = changeGap
    }

    struct Failure: LocalizedError { var errorDescription: String? { "disk dolu" } }

    func setFailOnce() { failOnce = true }
    func setFailSaves(_ value: Bool) { failSaves = value }

    func load() async throws -> StoreSnapshot {
        loadCount += 1
        if let stale = loadOverride { loadOverride = nil; return stale }
        return snapshot
    }

    func hold(_ kind: String) { holdNext = kind }
    func setLoadOverride(_ value: StoreSnapshot) { loadOverride = value }
    var heldCount: Int { held.count }
    func release() { let all = held; held = []; all.forEach { $0.resume() } }

    private func holdIfAsked(_ kind: String) async {
        guard holdNext == kind else { return }
        holdNext = nil
        await withCheckedContinuation { held.append($0) }
    }

    func saveIngredients(_ file: IngredientsFile) async throws -> IngredientsFile {
        await holdIfAsked("ingredients")
        if failOnce { failOnce = false; throw Failure() }
        if failSaves { throw Failure() }
        ingredientSaves.append(file); snapshot.ingredients = file; return file
    }

    func savePantry(_ file: PantryFile) async throws -> PantryFile {
        await holdIfAsked("pantry")
        if failSaves { throw Failure() }
        pantrySaves.append(file); snapshot.pantry = file; return file
    }

    func saveShopping(_ file: ShoppingFile) async throws -> ShoppingFile {
        await holdIfAsked("shopping")
        if failSaves { throw Failure() }
        shoppingSaves.append(file); snapshot.shopping = file; return file
    }

    func saveRecipe(_ recipe: Recipe) async throws {
        await holdIfAsked("recipe")
        if failSaves { throw Failure() }
        recipeSaves.append(recipe); snapshot.recipes[recipe.id] = recipe
    }

    func deleteRecipe(id: String) async throws {
        deletedRecipes.append(id); snapshot.recipes[id] = nil
    }

    func saveImage(_ jpeg: Data, recipeId: String) async throws -> String {
        let name = "\(recipeId).jpg"
        images[name] = jpeg
        return name
    }

    nonisolated func imageURL(_ name: String) -> URL { URL(fileURLWithPath: "/images/\(name)") }

    nonisolated func changes() -> AsyncStream<String> {
        let paths = changePaths, gap = changeGap
        return AsyncStream { continuation in
            guard gap > .zero else {
                paths.forEach { continuation.yield($0) }
                continuation.finish()
                return
            }
            Task {
                for (index, path) in paths.enumerated() {
                    if index > 0 { try? await Task.sleep(for: gap) }
                    continuation.yield(path)
                }
                continuation.finish()
            }
        }
    }
}

@MainActor
struct AppModelTests {
    static let now = Date(timeIntervalSince1970: 1_796_119_200)
    static let earlier = Date(timeIntervalSince1970: 1_796_000_000)

    private func ingredient(_ id: String, _ name: String) -> Ingredient {
        Ingredient(id: id, name: name, category: .vegetable, changed: Self.earlier)
    }

    private func recipe(_ id: String, uses ingredientId: String? = nil) -> Recipe {
        Recipe(id: id, name: "Çorba", type: .main,
               lines: ingredientId.map { [IngredientLine(text: "1 demet", ingredientId: $0)] } ?? [],
               created: Self.earlier, updated: Self.earlier)
    }

    private func model(_ snapshot: StoreSnapshot) async -> (AppModel, FakeStore) {
        let store = FakeStore(snapshot)
        let model = AppModel(store: store, now: { Self.now })
        await model.load()
        return (model, store)
    }

    private func fixtureModel() async throws -> AppModel {
        let snapshot = try await FolderStore(folder: try fixtureCopy("folder-basic")).load()
        return (await model(snapshot)).0
    }

    @Test func modelUsageFollowsRecipeChanges() async throws {
        let model = try await fixtureModel()
        let maydanoz = FolderStoreTests.maydanoz
        let before = model.usage(of: maydanoz).map(\.id)
        let added = Recipe(id: "new", name: "Yeni", type: .main,
                           lines: [IngredientLine(text: "1 demet", ingredientId: maydanoz)],
                           created: Self.earlier, updated: Self.earlier)
        await model.save(added, photo: nil)
        let after = model.usage(of: maydanoz).map(\.id)
        #expect(after.contains("new"))
        #expect(after.count == before.count + 1)
    }

    @Test func modelReadinessFollowsPantry() async throws {
        let model = try await fixtureModel()
        let kofte = try #require(model.recipes[FolderStoreTests.kofte])
        let before = model.readiness(of: kofte)
        #expect(before.missing.contains { $0.id == FolderStoreTests.maydanoz })
        #expect(before == Readiness.of(kofte, ingredients: model.ingredients, pantry: model.pantry))
        await model.setPresent(FolderStoreTests.maydanoz, true)
        let after = model.readiness(of: kofte)
        #expect(after.missing.count == before.missing.count - 1)
        #expect(after == Readiness.of(kofte, ingredients: model.ingredients, pantry: model.pantry))
    }

    @Test func togglePersistsWithTimestamp() async {
        let (model, store) = await model(StoreSnapshot())
        await model.setPresent("x", true)
        let saves = await store.pantrySaves
        #expect(saves.count == 1)
        #expect(saves.first?.items["x"]?.present == true)
        #expect(saves.first?.items["x"]?.changed == Self.now)
        #expect(model.pantry["x"]?.present == true)
    }

    @Test func deleteUsedIngredientIsRefused() async {
        let snapshot = StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
                                     recipes: ["r": recipe("r", uses: "a")])
        let (model, store) = await model(snapshot)
        let used = await model.deleteIngredient("a")
        #expect(used.map(\.id) == ["r"])
        #expect(await store.ingredientSaves.isEmpty)
        #expect(model.ingredients["a"]?.deleted == false)
    }

    @Test func deleteUnusedWritesTombstone() async {
        let snapshot = StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]))
        let (model, store) = await model(snapshot)
        let used = await model.deleteIngredient("a")
        #expect(used.isEmpty)
        let saved = await store.ingredientSaves.last?.ingredients.first { $0.id == "a" }
        #expect(saved?.deleted == true)
        #expect(saved?.changed == Self.now)
        #expect(model.ingredients["a"]?.deleted == true)
    }

    @Test func duplicateNameRefused() async {
        let snapshot = StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]))
        let (model, store) = await model(snapshot)
        let added = await model.addIngredient(name: "maydanoz", category: .vegetable)
        #expect(added == nil)
        #expect(model.message != nil)
        #expect(await store.ingredientSaves.isEmpty)
    }

    @Test func addIngredientSaves() async {
        let (model, store) = await model(StoreSnapshot())
        let added = await model.addIngredient(name: "  Dereotu ", category: .vegetable)
        #expect(added?.name == "Dereotu")
        #expect(added?.changed == Self.now)
        #expect(await store.ingredientSaves.count == 1)
        #expect(model.ingredients.count == 1)
    }

    @Test func saveRecipeSetsUpdatedAndStoresPhoto() async {
        let (model, store) = await model(StoreSnapshot())
        let jpeg = Data([1, 2, 3])
        await model.save(recipe("r"), photo: jpeg)
        let saved = await store.recipeSaves.first
        #expect(saved?.updated == Self.now)
        #expect(saved?.image == "r.jpg")
        #expect(await store.images["r.jpg"] == jpeg)
        #expect(model.recipes["r"]?.image == "r.jpg")
    }

    @Test func removePhotoDropsTheReferenceAndKeepsTheFile() async {
        let (model, store) = await model(StoreSnapshot())
        await model.save(recipe("r"), photo: Data([1, 2, 3]))
        #expect(model.recipes["r"]?.image == "r.jpg")
        // An edit with no photo keeps it; an edit that removes it drops the reference only.
        var edited = recipe("r")
        edited.name = "Başka"
        await model.save(edited, photo: nil)
        #expect(model.recipes["r"]?.image == "r.jpg")
        await model.save(edited, photo: nil, removePhoto: true)
        #expect(model.recipes["r"]?.image == nil)
        #expect(await store.recipeSaves.last?.image == nil)
        #expect(await store.images["r.jpg"] == Data([1, 2, 3]))
    }

    @Test func readOnlyFileBlocksEdits() async {
        let (model, store) = await model(StoreSnapshot(readOnly: ["pantry.json": ReadOnlyReason.newerVersion]))
        await model.setPresent("x", true)
        #expect(model.pantry["x"] == nil)
        #expect(model.message != nil)
        #expect(await store.pantrySaves.isEmpty)
    }

    @Test func failedSaveSetsMessage() async {
        let (model, store) = await model(StoreSnapshot())
        await store.setFailSaves(true)
        await model.setPresent("x", true)
        #expect(model.message?.hasPrefix("Değişiklik kaydedilemedi: ") == true)
    }

    @Test func conflictBackupNoticeSurvivesLaterLoad() async {
        let (model, store) = await model(StoreSnapshot(conflictBackups: ["recipes/r.conflict-1.json"]))
        #expect(model.message?.contains("recipes/r.conflict-1.json") == true)
        await store.setSnapshot(StoreSnapshot())
        await model.load()
        #expect(model.message?.contains("recipes/r.conflict-1.json") == true)
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<2000 {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("condition not reached")
    }

    @Test func toggleDuringInFlightSaveSurvives() async {
        let (model, store) = await model(StoreSnapshot())
        await store.hold("pantry")
        let a = Task { await model.setPresent("a", true) }
        await waitUntil { await store.heldCount == 1 }
        let b = Task { await model.setPresent("b", true) }
        await waitUntil { model.pantry["b"] != nil }
        await store.release()
        await a.value; await b.value
        #expect(model.pantry["a"]?.present == true)
        #expect(model.pantry["b"]?.present == true)
        let last = await store.pantrySaves.last
        #expect(last?.items["a"]?.present == true)
        #expect(last?.items["b"]?.present == true)
    }

    @Test func reloadDuringEditKeepsEdit() async {
        let (model, store) = await model(StoreSnapshot())
        await store.hold("pantry")
        let edit = Task { await model.setPresent("b", true) }
        await waitUntil { await store.heldCount == 1 }
        await store.setLoadOverride(StoreSnapshot())
        let reload = Task { await model.load() }
        await store.release()
        await edit.value; await reload.value
        #expect(model.pantry["b"]?.present == true)
    }

    @Test func saveThenDeleteStaysDeleted() async {
        let (model, store) = await model(StoreSnapshot())
        await store.hold("recipe")
        let save = Task { await model.save(recipe("r"), photo: nil) }
        await waitUntil { await store.heldCount == 1 }
        let delete = Task { await model.deleteRecipe("r") }
        await waitUntil { model.recipes["r"] == nil }
        await store.release()
        await save.value; await delete.value
        #expect(model.recipes["r"] == nil)
        #expect(await store.snapshot.recipes["r"] == nil)
    }

    @Test func addIngredientFailedSaveReturnsNil() async {
        let (model, store) = await model(StoreSnapshot())
        await store.setFailSaves(true)
        let added = await model.addIngredient(name: "Dereotu", category: .vegetable)
        #expect(added == nil)
        #expect(model.ingredients.isEmpty)
        #expect(model.message?.hasPrefix("Değişiklik kaydedilemedi: ") == true)
    }

    @Test func queuedSaveKeepsPhotoOfEarlierSave() async {
        let (model, store) = await model(StoreSnapshot())
        await store.hold("recipe")
        let first = Task { await model.save(recipe("r"), photo: Data([1, 2, 3])) }
        await waitUntil { await store.heldCount == 1 }
        // The second save carries no photo: the form was opened before the first save finished.
        let second = Task { await model.save(recipe("r"), photo: nil) }
        await waitUntil { model.recipes["r"]?.updated == Self.now }
        await store.release()
        await first.value; await second.value
        #expect(await store.recipeSaves.count == 2)
        #expect(await store.snapshot.recipes["r"]?.image == "r.jpg")
        #expect(model.recipes["r"]?.image == "r.jpg")
    }

    @Test func failedAddIsNotWrittenByQueuedIngredientSave() async {
        let (model, store) = await model(StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("b", "Maydanoz")])))
        await store.hold("ingredients")
        await store.setFailOnce()
        let add = Task { await model.addIngredient(name: "Dereotu", category: .vegetable) }
        await waitUntil { await store.heldCount == 1 }
        let update = Task { await model.updateIngredient(ingredient("b", "Maydanoz demeti")) }
        await waitUntil { model.ingredients["b"]?.name == "Maydanoz demeti" }
        await store.release()
        let added = await add.value
        await update.value
        #expect(added == nil)
        let last = await store.ingredientSaves.last
        #expect(last?.ingredients.map(\.name) == ["Maydanoz demeti"])
        #expect(model.ingredients.values.map(\.name) == ["Maydanoz demeti"])
    }

    @Test func editOfEntryFromFutureClockStillWins() async {
        let future = Self.now.addingTimeInterval(3600)
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [Ingredient(id: "a", name: "Maydanoz", category: .vegetable, changed: future)]),
            pantry: PantryFile(items: ["a": PantryEntry(present: false, changed: future)]))
        let (model, store) = await model(snapshot)
        await model.setPresent("a", true)
        let stamped = model.pantry["a"]?.changed
        #expect((stamped ?? .distantPast) > future)
        #expect(model.pantry["a"]?.present == true)
        // A reload that brings the old disk version back does not undo the toggle.
        await store.setSnapshot(snapshot)
        await model.load()
        #expect(model.pantry["a"]?.present == true)

        var renamed = ingredient("a", "Dereotu")
        renamed.changed = future
        #expect(await model.updateIngredient(renamed))
        #expect((model.ingredients["a"]?.changed ?? .distantPast) > future)
        await store.setSnapshot(snapshot)
        await model.load()
        #expect(model.ingredients["a"]?.name == "Dereotu")
    }

    @Test func updateIngredientRefusesTakenName() async {
        let snapshot = StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu")]))
        let (model, store) = await model(snapshot)
        #expect(await model.updateIngredient(ingredient("b", "maydanoz")) == false)
        #expect(model.message != nil)
        #expect(model.ingredients["b"]?.name == "Dereotu")
        #expect(await store.ingredientSaves.isEmpty)
        // Its own name is not a duplicate.
        #expect(await model.updateIngredient(ingredient("b", "Dereotu")))
    }

    @Test func updateIngredientFailedSaveRestoresAndReportsFalse() async {
        let (model, store) = await model(StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")])))
        await store.setFailSaves(true)
        #expect(await model.updateIngredient(ingredient("a", "Dereotu")) == false)
        #expect(model.ingredients["a"]?.name == "Maydanoz")
    }

    @Test func failedUpdateDoesNotUndoLaterEdit() async {
        let (model, store) = await model(StoreSnapshot(ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")])))
        await store.hold("ingredients")
        await store.setFailOnce()
        let first = Task { await model.updateIngredient(ingredient("a", "Dereotu")) }
        await waitUntil { await store.heldCount == 1 }
        // B is made from A's in-memory state, while A's save is still running.
        let second = Task { await model.updateIngredient(ingredient("a", "Nane")) }
        await waitUntil { model.ingredients["a"]?.name == "Nane" }
        await store.release()
        #expect(await first.value == false)
        #expect(await second.value)
        #expect(model.ingredients["a"]?.name == "Nane")
        let last = await store.ingredientSaves.last
        #expect(last?.ingredients.first { $0.id == "a" }?.name == "Nane")
    }

    @Test func saveReportsFailureAndBlock() async {
        let (model, store) = await model(StoreSnapshot())
        await store.setFailSaves(true)
        #expect(await model.save(recipe("r"), photo: nil) == false)
        await store.setFailSaves(false)
        #expect(await model.save(recipe("r"), photo: nil))
        let (blocked, _) = await self.model(StoreSnapshot(readOnly: [FolderLayout.recipePath("x"): ReadOnlyReason.newerVersion]))
        #expect(await blocked.save(recipe("x"), photo: nil) == false)
    }

    @Test func flushReturnsOnlyAfterAHeldSaveIsReleased() async {
        let (model, store) = await model(StoreSnapshot())
        await store.hold("pantry")
        let edit = Task { await model.setPresent("a", true) }
        await waitUntil { await store.heldCount == 1 }
        #expect(model.hasPendingWork)
        let flushed = FlagBox()
        let flush = Task { await model.flush(); flushed.set() }
        for _ in 0..<200 { await Task.yield() }
        #expect(flushed.value == false)
        #expect(await store.pantrySaves.isEmpty)
        await store.release()
        await flush.value
        #expect(flushed.value)
        #expect(await store.pantrySaves.count == 1)
        await edit.value
        #expect(model.hasPendingWork == false)
    }

    @Test func flushWithNothingQueuedReturns() async {
        let (model, _) = await model(StoreSnapshot())
        await model.flush()
        #expect(model.hasPendingWork == false)
    }

    @Test func aPhotoChangeOnDiskIsObservablePerRecipe() async {
        let (model, _) = await model(StoreSnapshot(recipes: ["r": recipe("r"), "s": recipe("s")]))
        #expect(model.imageVersion("r") == 0)
        model.noteImageChanged(path: "images/r.jpg")
        #expect(model.imageVersion("r") == 1)
        #expect(model.imageVersion("s") == 0)
        model.noteImageChanged(path: "pantry.json")
        model.noteImageChanged(path: "recipes/r.json")
        model.noteImageChanged(path: "images/.jpg")
        #expect(model.imageVersion("r") == 1)
        model.noteImageChanged(path: "images/r.jpg")
        #expect(model.imageVersion("r") == 2)
    }

    @Test func replacingAPhotoThroughASaveBumpsItsVersion() async {
        let (model, _) = await model(StoreSnapshot())
        await model.save(recipe("r"), photo: Data([1]))
        #expect(model.imageVersion("r") == 1)
        await model.save(recipe("r"), photo: Data([2]))
        #expect(model.imageVersion("r") == 2)
        await model.save(recipe("r"), photo: nil)
        #expect(model.imageVersion("r") == 2)
    }

    @Test func aRecipeFromTheFutureStillGetsALaterUpdated() async {
        var future = recipe("r")
        future.updated = Self.now.addingTimeInterval(3600)
        let (model, store) = await model(StoreSnapshot(recipes: ["r": future]))
        await model.save(recipe("r"), photo: nil)
        let saved = await store.recipeSaves.last
        #expect(saved?.updated == future.updated.addingTimeInterval(0.001))
        #expect(model.recipes["r"]?.updated == future.updated.addingTimeInterval(0.001))
    }

    @Test func ingredientsAreWrittenInCategoryThenNameOrder() async {
        let list = [
            Ingredient(id: "4", name: "Süt", category: .dairy, changed: Self.earlier),
            Ingredient(id: "2", name: "Zeytin", category: .vegetable, changed: Self.earlier),
            Ingredient(id: "1", name: "Mercimek", category: .protein, changed: Self.earlier),
            Ingredient(id: "3", name: "Ispanak", category: .vegetable, changed: Self.earlier),
            Ingredient(id: "5", name: "ısırgan", category: .vegetable, changed: Self.earlier),
        ]
        let (model, store) = await model(StoreSnapshot(ingredients: IngredientsFile(ingredients: list)))
        await model.addIngredient(name: "Zencefil", category: .vegetable)
        await model.addIngredient(name: "Elma", category: .fruit)
        let names = await store.ingredientSaves.last?.ingredients.map(\.name)
        // Folded names compare by code point, so the dotless ı sorts after z: the order is only meant to be stable.
        #expect(names == ["Mercimek", "Zencefil", "Zeytin", "Ispanak", "ısırgan", "Elma", "Süt"])
    }

    @Test func deleteRecipeRemovesIt() async {
        let (model, store) = await model(StoreSnapshot(recipes: ["r": recipe("r")]))
        await model.deleteRecipe("r")
        #expect(model.recipes["r"] == nil)
        #expect(await store.deletedRecipes == ["r"])
    }
}

final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool { lock.withLock { flag } }
    func set() { lock.withLock { flag = true } }
}

extension FakeStore {
    func setSnapshot(_ value: StoreSnapshot) { snapshot = value }
}
