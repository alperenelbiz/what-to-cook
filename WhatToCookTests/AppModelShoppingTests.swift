import Foundation
import Testing
@testable import WhatToCook

@MainActor
struct AppModelShoppingTests {
    static let now = Date(timeIntervalSince1970: 1_796_119_200)
    static let earlier = Date(timeIntervalSince1970: 1_796_000_000)

    private func ingredient(_ id: String, _ name: String, deleted: Bool = false) -> Ingredient {
        Ingredient(id: id, name: name, category: .vegetable, changed: Self.earlier, deleted: deleted)
    }

    private func recipe(_ id: String, uses ids: [String]) -> Recipe {
        Recipe(id: id, name: "Çorba", type: .soup, lines: ids.map { IngredientLine(text: "1 \($0)", ingredientId: $0) },
               created: Self.earlier, updated: Self.earlier)
    }

    private func item(_ id: String, ingredientId: String? = nil, text: String? = nil,
                      recipeIds: [String] = []) -> ShoppingItem {
        ShoppingItem(id: id, ingredientId: ingredientId, text: text, recipeIds: recipeIds, changed: Self.earlier)
    }

    private func shopping(_ items: [ShoppingItem]) -> ShoppingFile { ShoppingFile(items: items) }

    private func model(_ snapshot: StoreSnapshot, undoWindow: Duration = .seconds(4)) async -> (AppModel, FakeStore) {
        let store = FakeStore(snapshot)
        let model = AppModel(store: store, now: { Self.now }, undoWindow: undoWindow)
        await model.load()
        return (model, store)
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<2000 {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("condition not reached")
    }

    @Test func addMissingAddsOnlyUnlisted() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu"),
                                                       ingredient("c", "Nane")]),
            pantry: PantryFile(items: ["c": PantryEntry(present: true, changed: Self.earlier)]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r"])]),
            recipes: ["r": recipe("r", uses: ["a", "b", "c"])])
        let (model, store) = await model(snapshot)
        #expect(await model.addMissing(of: "r"))
        #expect(model.shopping["a"]?.changed == Self.earlier)
        #expect(model.shopping["a"]?.recipeIds == ["r"])
        #expect(model.shopping["b"] == ShoppingItem(id: "b", ingredientId: "b", text: "Dereotu", recipeIds: ["r"],
                                                    changed: Self.now))
        #expect(model.shopping["c"] == nil)
        let saved = await store.shoppingSaves
        #expect(saved.count == 1)
        #expect(saved.last?.items.map(\.id).sorted() == ["a", "b"])
        // Everything missing is now listed: nothing to add, nothing written.
        #expect(await model.addMissing(of: "r") == false)
        #expect(await store.shoppingSaves.count == 1)
        #expect(await model.addMissing(of: "unknown") == false)
    }

    @Test func checkMarksPresentAndRemoves() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r"])]))
        let (model, store) = await model(snapshot)
        await model.check("a")
        #expect(model.shopping["a"]?.removed == true)
        #expect(model.shopping["a"]?.changed == Self.now)
        #expect(model.pantry["a"]?.present == true)
        #expect(model.pantry["a"]?.changed == Self.now)
        #expect(model.pendingUndo?.itemId == "a")
        #expect(model.pendingUndo?.previousPantry == nil)
        #expect(model.undoText == "Maydanoz artık kilerde")
        #expect(await store.pantrySaves.last?.items["a"]?.present == true)
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.removed == true)
    }

    @Test func undoRestoresBothFiles() async {
        let before = PantryEntry(present: false, changed: Self.earlier, extra: ["note": .string("x")])
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu")]),
            pantry: PantryFile(items: ["a": before]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r"]),
                                item("b", ingredientId: "b", text: "Dereotu")]),
            recipes: ["r": recipe("r", uses: ["a"])])
        let (model, store) = await model(snapshot)
        await model.check("a")
        await model.undoCheck()
        #expect(model.pendingUndo == nil)
        #expect(model.undoText == nil)
        #expect(model.shopping["a"]?.removed == false)
        #expect(model.shopping["a"]?.recipeIds == ["r"])
        #expect((model.shopping["a"]?.changed ?? .distantPast) > Self.now)
        #expect(model.pantry["a"]?.present == false)
        #expect(model.pantry["a"]?.extra == before.extra)
        #expect((model.pantry["a"]?.changed ?? .distantPast) > Self.now)
        #expect(await store.pantrySaves.last?.items["a"]?.present == false)
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.removed == false)

        // No pantry entry before the check: undo leaves the ingredient missing.
        await model.check("b")
        #expect(model.pendingUndo?.previousPantry == nil)
        await model.undoCheck()
        #expect(model.pantry["b"]?.present == false)
        #expect(model.shopping["b"]?.removed == false)
        // A second undo does nothing.
        let saves = await store.shoppingSaves.count
        await model.undoCheck()
        #expect(await store.shoppingSaves.count == saves)
    }

    @Test func undoAfterOtherEdit() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("x", "Nane")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r"])]))
        let (model, store) = await model(snapshot)
        // The check's pantry write is held: the toggle and the undo are queued behind it.
        await store.hold("pantry")
        let check = Task { await model.check("a") }
        await waitUntil { await store.heldCount == 1 }
        let toggle = Task { await model.setPresent("x", true) }
        await waitUntil { model.pantry["x"] != nil }
        let undo = Task { await model.undoCheck() }
        await waitUntil { model.pendingUndo == nil }
        await store.release()
        await check.value; await toggle.value; await undo.value
        #expect(model.pantry["x"]?.present == true)
        #expect(model.pantry["a"]?.present == false)
        #expect(model.shopping["a"]?.removed == false)
        let pantry = await store.pantrySaves.last
        #expect(pantry?.items["x"]?.present == true)
        #expect(pantry?.items["a"]?.present == false)
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.removed == false)
    }

    @Test func undoWindowExpires() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz")]))
        let (model, store) = await model(snapshot, undoWindow: .milliseconds(50))
        await model.check("a")
        #expect(model.pendingUndo != nil)
        for _ in 0..<200 where model.pendingUndo != nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(model.pendingUndo == nil)
        // Too late: nothing reverts.
        let saves = await store.shoppingSaves.count
        await model.undoCheck()
        #expect(model.shopping["a"]?.removed == true)
        #expect(model.pantry["a"]?.present == true)
        #expect(await store.shoppingSaves.count == saves)
    }

    @Test func newerCheckKeepsItsOwnWindow() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz"),
                                item("b", ingredientId: "b", text: "Dereotu")]))
        let sleeper = ManualSleeper()
        let store = FakeStore(snapshot)
        let model = AppModel(store: store, now: { Self.now }, undoSleep: sleeper.sleep)
        await model.load()
        await model.check("a")
        await waitUntil { sleeper.started == 1 }
        await model.check("b")
        // The newer check cancels the older window's timer.
        await waitUntil { sleeper.started == 2 }
        await waitUntil { sleeper.isCancelled(0) }
        #expect(sleeper.isCancelled(0))
        #expect(model.pendingUndo?.itemId == "b")
        // The newer window ends: its bar goes.
        sleeper.finish(1)
        await waitUntil { model.pendingUndo == nil }
        #expect(model.pendingUndo == nil)
    }

    @Test func reAddKeepsUnknownKeysOfRemovedItem() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([ShoppingItem(id: "a", ingredientId: "a", text: "Maydanoz", changed: Self.earlier,
                                             removed: true, extra: ["future": .string("x")])]))
        let (model, store) = await model(snapshot)
        #expect(await model.addToList(ingredientId: "a"))
        #expect(model.shopping["a"]?.removed == false)
        #expect(model.shopping["a"]?.extra == ["future": .string("x")])
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.extra == ["future": .string("x")])
    }

    @Test func undoDropsDeletedRecipeIds() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r", "s"])]),
            recipes: ["r": recipe("r", uses: ["a"]), "s": recipe("s", uses: ["a"])])
        let (model, store) = await model(snapshot)
        await model.check("a")
        await model.deleteRecipe("r")
        await model.undoCheck()
        #expect(model.shopping["a"]?.removed == false)
        #expect(model.shopping["a"]?.recipeIds == ["s"])
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.recipeIds == ["s"])
    }

    @Test func checkingDeletedIngredientItemWritesNoPantry() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz", deleted: true)]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz"),
                                item("u", ingredientId: "unknown", text: "Kekik")]))
        let (model, store) = await model(snapshot)
        await model.check("a")
        #expect(model.shopping["a"]?.removed == true)
        #expect(model.undoText == "Maydanoz listeden çıktı")
        await model.undoCheck()
        #expect(model.shopping["a"]?.removed == false)
        await model.check("u")
        #expect(model.shopping["u"]?.removed == true)
        await model.undoCheck()
        #expect(model.pantry.isEmpty)
        #expect(await store.pantrySaves.isEmpty)
        #expect(await store.shoppingSaves.count == 4)
    }

    @Test func setPresentRemovesListedItem() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu"),
                                                       ingredient("c", "Nane")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz"),
                                item("b", ingredientId: "b", text: "Dereotu")]))
        let (model, store) = await model(snapshot)
        await model.setPresent("a", true)
        #expect(model.shopping["a"]?.removed == true)
        #expect(model.shopping["a"]?.changed == Self.now)
        #expect(await store.shoppingSaves.last?.items.first { $0.id == "a" }?.removed == true)
        #expect(await store.pantrySaves.last?.items["a"]?.present == true)
        // Marking missing adds nothing and leaves a listed item alone.
        await model.setPresent("b", false)
        await model.setPresent("c", false)
        #expect(model.shopping["b"]?.removed == false)
        #expect(model.shopping["c"] == nil)
        #expect(await store.shoppingSaves.count == 1)
    }

    @Test func deleteRecipeDropsItsIdFromItems() async {
        let snapshot = StoreSnapshot(
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r", "s"]),
                                item("b", ingredientId: "b", text: "Dereotu", recipeIds: ["r"])]),
            recipes: ["r": recipe("r", uses: ["a", "b"]), "s": recipe("s", uses: ["a"])])
        let (model, store) = await model(snapshot)
        await model.deleteRecipe("r")
        #expect(model.shopping["a"]?.recipeIds == ["s"])
        #expect(model.shopping["b"]?.recipeIds == [])
        #expect(model.shopping["b"]?.removed == false)
        let saved = await store.shoppingSaves.last
        #expect(saved?.items.first { $0.id == "a" }?.recipeIds == ["s"])
        #expect(saved?.items.first { $0.id == "b" }?.recipeIds == [])
    }

    /// `FolderStore` loads a read-only `shopping.json` as an empty file, so the snapshot has no items here.
    @Test func readOnlyShoppingBlocksEdits() async {
        let reason = ReadOnlyReason.newerVersion
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("b", "Dereotu")]),
            shopping: ShoppingFile(),
            recipes: ["r": recipe("r", uses: ["a"])],
            readOnly: [FolderLayout.shoppingName: reason])
        let (model, store) = await model(snapshot)
        #expect(model.shopping.isEmpty)
        #expect(model.readOnly[FolderLayout.shoppingName] == reason)
        #expect(await model.addMissing(of: "r") == false)
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        model.message = nil
        #expect(await model.addFree("Süt") == false)
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        model.message = nil
        #expect(await model.addToList(ingredientId: "a") == false)
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        model.message = nil
        await model.check("x")
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        #expect(model.pendingUndo == nil)
        model.message = nil
        await model.removeFromList("x")
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        #expect(model.shopping.isEmpty)
        // A pantry toggle still works; the list it cannot write stays as it is.
        await model.setPresent("b", true)
        #expect(model.pantry["b"]?.present == true)
        #expect(model.shopping.isEmpty)
        #expect(await store.shoppingSaves.isEmpty)
        #expect(await store.pantrySaves.count == 1)
    }

    @Test func checkWithReadOnlyPantryBlocksLiveItemOnly() async {
        let reason = ReadOnlyReason.newerVersion
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz"), item("x", text: "Peçete")]),
            readOnly: [FolderLayout.pantryName: reason])
        let (model, store) = await model(snapshot)
        await model.check("a")
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        #expect(model.pendingUndo == nil)
        #expect(model.shopping["a"]?.removed == false)
        #expect(await store.shoppingSaves.isEmpty)
        #expect(await store.pantrySaves.isEmpty)
        // A free item touches no pantry, so it still goes through.
        model.message = nil
        await model.check("x")
        #expect(model.message == nil)
        #expect(model.pendingUndo?.itemId == "x")
        #expect(model.shopping["x"]?.removed == true)
        #expect(await store.shoppingSaves.count == 1)
        #expect(await store.pantrySaves.isEmpty)
    }

    @Test func undoBlockedByReadOnlyKeepsTheBar() async {
        let reason = ReadOnlyReason.newerVersion
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: shopping([item("a", ingredientId: "a", text: "Maydanoz")]))
        let (model, store) = await model(snapshot)
        await model.check("a")
        #expect(model.pendingUndo?.itemId == "a")
        // The pantry turns read-only inside the window (a newer build wrote it).
        var current = await store.snapshot
        current.readOnly = [FolderLayout.pantryName: reason]
        await store.setLoadOverride(current)
        await model.load()
        let pantrySaves = await store.pantrySaves.count
        let shoppingSaves = await store.shoppingSaves.count
        await model.undoCheck()
        #expect(model.message == "Değişiklik yapılamadı: \(reason)")
        #expect(model.pendingUndo?.itemId == "a")
        #expect(model.undoText == "Maydanoz artık kilerde")
        #expect(model.shopping["a"]?.removed == true)
        #expect(await store.pantrySaves.count == pantrySaves)
        #expect(await store.shoppingSaves.count == shoppingSaves)
    }

    @Test func deleteRecipeWithReadOnlyShoppingWritesNoList() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz")]),
            shopping: ShoppingFile(),
            recipes: ["r": recipe("r", uses: ["a"])],
            readOnly: [FolderLayout.shoppingName: ReadOnlyReason.newerVersion])
        let (model, store) = await model(snapshot)
        await model.deleteRecipe("r")
        #expect(model.recipes["r"] == nil)
        #expect(await store.deletedRecipes == ["r"])
        #expect(await store.shoppingSaves.isEmpty)
    }

    @Test func freeItemCheckTouchesNoPantry() async {
        let (model, store) = await model(StoreSnapshot())
        #expect(await model.addFree("  Peçete "))
        #expect(await model.addFree("peçete") == false)
        let id = try? #require(model.shopping.keys.first)
        guard let id else { return }
        #expect(model.shopping[id]?.text == "Peçete")
        #expect(model.shopping[id]?.ingredientId == nil)
        await model.check(id)
        #expect(model.shopping[id]?.removed == true)
        #expect(model.undoText == "Peçete listeden çıktı")
        #expect(model.pendingUndo?.previousPantry == nil)
        await model.undoCheck()
        #expect(model.shopping[id]?.removed == false)
        #expect(model.pantry.isEmpty)
        #expect(await store.pantrySaves.isEmpty)
        #expect(await store.shoppingSaves.count == 3)
    }

    @Test func addToListAddsIngredientWithoutRecipe() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Maydanoz"), ingredient("d", "Nane", deleted: true)]),
            shopping: shopping([ShoppingItem(id: "a", ingredientId: "a", text: "Maydanoz", recipeIds: ["r"],
                                             changed: Self.earlier, removed: true)]))
        let (model, store) = await model(snapshot)
        #expect(await model.addToList(ingredientId: "a"))
        #expect(model.shopping["a"] == ShoppingItem(id: "a", ingredientId: "a", text: "Maydanoz", recipeIds: [],
                                                    changed: Self.now))
        // Already listed, deleted or unknown: nothing to add.
        #expect(await model.addToList(ingredientId: "a") == false)
        #expect(await model.addToList(ingredientId: "d") == false)
        #expect(await model.addToList(ingredientId: "zz") == false)
        #expect(await store.shoppingSaves.count == 1)
        await model.removeFromList("a")
        #expect(model.shopping["a"]?.removed == true)
        #expect(model.pantry["a"] == nil)
        #expect(await store.pantrySaves.isEmpty)
    }

    @Test func typedIngredientNameLinksToTheIngredient() async {
        let snapshot = StoreSnapshot(
            ingredients: IngredientsFile(ingredients: [ingredient("a", "Taze soğan"), ingredient("d", "Nane", deleted: true)]))
        let (model, _) = await model(snapshot)
        // The exact name (Turkish case-folded, trimmed) of a live ingredient adds that ingredient, not a free item.
        #expect(await model.addFree("  TAZE SOĞAN "))
        #expect(model.shopping.keys.sorted() == ["a"])
        #expect(model.shopping["a"]?.ingredientId == "a")
        #expect(await model.addFree("taze soğan") == false)
        // A deleted ingredient's name, or a name that only starts the same, stays a free item.
        #expect(await model.addFree("Nane"))
        #expect(await model.addFree("Taze"))
        let free = model.shopping.values.filter { $0.ingredientId == nil }.compactMap(\.text).sorted()
        #expect(free == ["Nane", "Taze"])
    }

    @Test func failedShoppingSaveSetsMessage() async {
        let (model, store) = await model(StoreSnapshot())
        await store.setFailSaves(true)
        #expect(await model.addFree("Peçete") == false)
        #expect(model.message?.hasPrefix("Değişiklik kaydedilemedi: ") == true)
    }
}

/// An undo-window sleep the test ends by hand; records which sleeps were cancelled.
final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, Error>] = [:]
    private var cancelled: Set<Int> = []
    private var count = 0

    var started: Int { lock.withLock { count } }
    func isCancelled(_ index: Int) -> Bool { lock.withLock { cancelled.contains(index) } }

    func finish(_ index: Int) {
        lock.withLock { waiting.removeValue(forKey: index) }?.resume()
    }

    var sleep: @Sendable (Duration) async throws -> Void {
        { [self] _ in
            let index = lock.withLock { () -> Int in count += 1; return count - 1 }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    let early = lock.withLock { () -> Bool in
                        if cancelled.contains(index) { return true }
                        waiting[index] = c
                        return false
                    }
                    if early { c.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                let c = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                    cancelled.insert(index)
                    return waiting.removeValue(forKey: index)
                }
                c?.resume(throwing: CancellationError())
            }
        }
    }
}
