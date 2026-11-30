import Foundation
import Testing
@testable import WhatToCook

/// In-memory store: records what the model saved.
actor FakeStore: RecipeStore {
    var snapshot: StoreSnapshot
    var pantrySaves: [PantryFile] = []
    var ingredientSaves: [IngredientsFile] = []
    var recipeSaves: [Recipe] = []
    var deletedRecipes: [String] = []
    var images: [String: Data] = [:]
    var failSaves = false

    init(_ snapshot: StoreSnapshot = StoreSnapshot()) { self.snapshot = snapshot }

    struct Failure: LocalizedError { var errorDescription: String? { "disk dolu" } }

    func setFailSaves(_ value: Bool) { failSaves = value }

    func load() async throws -> StoreSnapshot { snapshot }

    func saveIngredients(_ file: IngredientsFile) async throws -> IngredientsFile {
        if failSaves { throw Failure() }
        ingredientSaves.append(file); snapshot.ingredients = file; return file
    }

    func savePantry(_ file: PantryFile) async throws -> PantryFile {
        if failSaves { throw Failure() }
        pantrySaves.append(file); snapshot.pantry = file; return file
    }

    func saveRecipe(_ recipe: Recipe) async throws {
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

    nonisolated func changes() -> AsyncStream<String> { AsyncStream { $0.finish() } }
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

    @Test func deleteRecipeRemovesIt() async {
        let (model, store) = await model(StoreSnapshot(recipes: ["r": recipe("r")]))
        await model.deleteRecipe("r")
        #expect(model.recipes["r"] == nil)
        #expect(await store.deletedRecipes == ["r"])
    }
}

extension FakeStore {
    func setSnapshot(_ value: StoreSnapshot) { snapshot = value }
}
