import Testing
import Foundation
@testable import WhatToCook

struct EntryMergeTests {
    private func t(_ minutes: Int) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + Double(minutes) * 60)
    }

    private func ing(_ id: String, _ name: String, at: Date, deleted: Bool = false) -> Ingredient {
        Ingredient(id: id, name: name, category: .other, changed: at, deleted: deleted)
    }

    @Test func offlineTogglesOnBothDevicesBothSurvive() {
        let a = PantryFile(items: [
            "x": PantryEntry(present: true, changed: t(60)),
            "y": PantryEntry(present: false, changed: t(0)),
        ])
        let b = PantryFile(items: [
            "x": PantryEntry(present: false, changed: t(0)),
            "y": PantryEntry(present: true, changed: t(65)),
        ])
        let merged = EntryMerge.merge(a, b)
        #expect(merged.items["x"]?.present == true)
        #expect(merged.items["y"]?.present == true)
    }

    @Test func laterChangeWinsPerEntry() {
        let a = ["x": PantryEntry(present: true, changed: t(60))]
        let b = ["x": PantryEntry(present: false, changed: t(61))]
        #expect(EntryMerge.merge(a, b)["x"]?.present == false)
        #expect(EntryMerge.merge(b, a)["x"]?.present == false)
    }

    @Test func ingredientAddedByScriptSurvivesOlderAppList() {
        let app = IngredientsFile(ingredients: [ing("a", "A", at: t(0))])
        let disk = IngredientsFile(ingredients: [ing("a", "A", at: t(0)), ing("b", "B", at: t(5))])
        let merged = EntryMerge.merge(app, disk)
        #expect(merged.ingredients.map(\.id) == ["a", "b"])
    }

    @Test func tombstoneBeatsOlderLiveEntry() {
        let a = IngredientsFile(ingredients: [ing("b", "B", at: t(120), deleted: true)])
        let b = IngredientsFile(ingredients: [ing("b", "B2", at: t(60))])
        #expect(EntryMerge.merge(a, b).ingredients.first?.deleted == true)
        #expect(EntryMerge.merge(b, a).ingredients.first?.deleted == true)
    }

    @Test func newerLiveBeatsOlderTombstone() {
        let a = IngredientsFile(ingredients: [ing("b", "B", at: t(60), deleted: true)])
        let b = IngredientsFile(ingredients: [ing("b", "Renamed", at: t(120))])
        let merged = EntryMerge.merge(a, b).ingredients.first
        #expect(merged?.deleted == false)
        #expect(merged?.name == "Renamed")
    }

    @Test func equalTimesTombstoneWins() {
        let a = ["b": ing("b", "B", at: t(60))]
        let b = ["b": ing("b", "B", at: t(60), deleted: true)]
        #expect(EntryMerge.merge(a, b)["b"]?.deleted == true)
        #expect(EntryMerge.merge(b, a)["b"]?.deleted == true)
    }

    @Test func pruneDropsOnlyOldTombstones() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let day: TimeInterval = 86_400
        let entries = [
            "old": ing("old", "O", at: now - 91 * day, deleted: true),
            "recent": ing("recent", "R", at: now - 89 * day, deleted: true),
            "live": ing("live", "L", at: now - 200 * day),
        ]
        let pruned = EntryMerge.pruneTombstones(entries, now: now)
        #expect(Set(pruned.keys) == ["recent", "live"])
    }

    @Test func fileExtraKeysKept() {
        let a = IngredientsFile(ingredients: [], extra: ["fromA": .int(1), "both": .string("a")])
        let b = IngredientsFile(ingredients: [], extra: ["fromB": .bool(true), "both": .string("b")])
        let merged = EntryMerge.merge(a, b)
        #expect(merged.extra["fromA"] == .int(1))
        #expect(merged.extra["fromB"] == .bool(true))
        #expect(merged.extra["both"] == .string("a"))
    }
}
