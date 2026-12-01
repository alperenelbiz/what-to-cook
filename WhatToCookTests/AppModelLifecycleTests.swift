import Foundation
import Synchronization
import Testing
@testable import WhatToCook

/// The iPhone lifecycle of the model: read again when active, flush before the background task ends.
@MainActor
struct AppModelLifecycleTests {
    static let now = Date(timeIntervalSince1970: 1_796_119_200)
    static let earlier = Date(timeIntervalSince1970: 1_796_000_000)

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<400 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("condition not reached")
    }

    /// Another device wrote `shopping.json` while the app was away: the next read has the item, and an edit that was
    /// still being saved stays (merged, not replaced).
    @Test func becameActiveReadsAgain() async {
        let store = FakeStore(StoreSnapshot())
        let model = AppModel(store: store, now: { Self.now })
        await model.load()
        #expect(model.shopping["milk"] == nil)

        await store.hold("pantry")
        let edit = Task { await model.setPresent("rice", true) }
        await waitUntil { await store.heldCount == 1 }

        var arrived = StoreSnapshot()
        arrived.shopping.items = [ShoppingItem(id: "milk", ingredientId: "milk", text: "Süt", changed: Self.earlier)]
        await store.setLoadOverride(arrived)
        let active = Task { await model.sceneBecameActive() }
        await store.release()
        await edit.value; await active.value

        #expect(model.shopping["milk"]?.text == "Süt")
        #expect(model.pantry["rice"]?.present == true)
    }

    @Test func backgroundFlushWaitsForQueuedSave() async {
        let store = FakeStore(StoreSnapshot())
        let model = AppModel(store: store, now: { Self.now })
        await model.load()
        await store.hold("pantry")
        let edit = Task { await model.setPresent("rice", true) }
        await waitUntil { await store.heldCount == 1 }
        #expect(model.hasPendingWork)

        model.sceneWentToBackground()
        let flushed = Task { () -> Bool in
            await model.flush()
            return !model.hasPendingWork
        }
        for _ in 0..<20 { await Task.yield() }
        #expect(model.hasPendingWork)            // still held: the flush has not returned

        await store.release()
        let settled = await flushed.value
        #expect(settled)
        #expect(!model.hasPendingWork)
        await edit.value
        let saved = await store.pantrySaves.last
        #expect(saved?.items["rice"]?.present == true)
    }

    // MARK: Fewer reloads, fewer reassignments

    @Test func photoOnlyBurstDoesNotLoad() async {
        let store = FakeStore(StoreSnapshot(), changes: ["images/x.jpg", "images/x.jpg"])
        let model = AppModel(store: store, now: { Self.now })
        await model.watch()
        try? await Task.sleep(for: .milliseconds(600))
        #expect(model.imageVersion("x") == 2)
        #expect(await store.loadCount == 0)
    }

    @Test func mixedBurstLoadsOnce() async {
        let store = FakeStore(StoreSnapshot(), changes: ["images/x.jpg", "recipes/a.json", "pantry.json"])
        let model = AppModel(store: store, now: { Self.now })
        await model.watch()
        await waitUntil { await store.loadCount >= 1 }
        try? await Task.sleep(for: .milliseconds(600))
        #expect(await store.loadCount == 1)
        #expect(model.imageVersion("x") == 1)
    }

    /// The store checks unchanged recipe files for conflicts only every 60 s, so a burst with a `recipes/` path is
    /// followed by one more load once that interval has passed (shortened here).
    @Test func recipeBurstIsFollowedByOneLoadAfterTheInterval() async {
        let store = FakeStore(StoreSnapshot(), changes: ["recipes/x.json"])
        let model = AppModel(store: store, now: { Self.now }, conflictFollowUp: .milliseconds(400))
        await model.watch()
        await waitUntil { await store.loadCount >= 1 }
        #expect(await store.loadCount == 1)
        await waitUntil { await store.loadCount >= 2 }
        try? await Task.sleep(for: .milliseconds(900))
        #expect(await store.loadCount == 2)
    }

    @Test func pantryOnlyBurstHasNoFollowUp() async {
        let store = FakeStore(StoreSnapshot(), changes: ["pantry.json"])
        let model = AppModel(store: store, now: { Self.now }, conflictFollowUp: .milliseconds(200))
        await model.watch()
        await waitUntil { await store.loadCount >= 1 }
        try? await Task.sleep(for: .milliseconds(900))
        #expect(await store.loadCount == 1)
    }

    /// Two bursts inside the interval: each loads, but only one follow-up is waiting.
    @Test func twoRecipeBurstsInsideTheIntervalHaveOneFollowUp() async {
        let store = FakeStore(StoreSnapshot(), changes: ["recipes/a.json", "recipes/b.json"], changeGap: .milliseconds(500))
        let model = AppModel(store: store, now: { Self.now }, conflictFollowUp: .milliseconds(1000))
        await model.watch()
        // Loads at about 0.3 s and 0.8 s; the single follow-up at about 1.3 s; a second one would come at about 1.8 s.
        try? await Task.sleep(for: .milliseconds(2600))
        #expect(await store.loadCount == 3)
    }

    @Test func reloadWithoutChangesKeepsCollections() async {
        var snapshot = StoreSnapshot()
        snapshot.ingredients = IngredientsFile(ingredients: [Ingredient(id: "a", name: "Un", category: .carb, changed: Self.earlier)])
        snapshot.pantry.items = ["a": PantryEntry(present: true, changed: Self.earlier)]
        snapshot.shopping.items = [ShoppingItem(id: "m", ingredientId: "m", text: "Süt", changed: Self.earlier)]
        snapshot.recipes = ["r": Recipe(id: "r", name: "Çorba", type: .main, lines: [], created: Self.earlier, updated: Self.earlier)]
        let model = AppModel(store: FakeStore(snapshot), now: { Self.now })
        await model.load()

        let fired = Mutex(false)
        withObservationTracking {
            _ = model.recipes; _ = model.pantry; _ = model.ingredients; _ = model.shopping; _ = model.readOnly
        } onChange: { fired.withLock { $0 = true } }
        await model.load()
        #expect(!fired.withLock { $0 })
        #expect(model.recipes.count == 1)
    }
}

/// The pure decisions behind the folder store's step log.
struct FolderStepLogTests {
    @Test func transitionsNameTheFilesThatChanged() {
        let t = FolderStore.transitions(
            waiting: ["pantry.json", "recipes/a.json", "gone.json", "shopping.json"],
            missing: ["shopping.json", "ingredients.json", "recipes/b.json", "other.txt"],
            existing: ["pantry.json", "recipes/a.json", "shopping.json"])
        // Turned cloud-only now: ingredients and recipe b; shopping was already waiting; other.txt has no kind.
        #expect(t.notDownloaded == [.ingredients, .recipe])
        // Arrived: pantry and recipe a (on disk now); gone.json is unknown.
        #expect(t.arrived == [.pantry, .recipe])
    }

    @Test func aWaitingFileThatVanishedIsNotArrived() {
        let t = FolderStore.transitions(waiting: ["pantry.json"], missing: [], existing: [])
        #expect(t.arrived.isEmpty)
        #expect(t.notDownloaded.isEmpty)
    }

    @Test func unchangedFilesGiveNothing() {
        let t = FolderStore.transitions(waiting: ["shopping.json"], missing: ["shopping.json"], existing: ["shopping.json"])
        #expect(t.notDownloaded.isEmpty && t.arrived.isEmpty)
    }

    @Test func folderReadCountsOnlyDownloadedEntryFiles() {
        let existing: Set = ["ingredients.json", "pantry.json", "shopping.json", "recipes/a.json"]
        #expect(FolderStore.downloadedEntryFiles(existing: existing, missing: ["shopping.json"]) == 2)
        #expect(FolderStore.downloadedEntryFiles(existing: existing, missing: []) == 3)
        #expect(FolderStore.downloadedEntryFiles(existing: [], missing: []) == 0)
    }
}
