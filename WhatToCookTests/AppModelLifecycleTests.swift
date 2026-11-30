import Foundation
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
}
