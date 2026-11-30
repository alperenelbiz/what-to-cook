import Testing
import Foundation
@testable import WhatToCook

struct ShoppingModelTests {
    private func t(_ minutes: Int) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + Double(minutes) * 60)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func roundTripKeepsUnknownKeys() throws {
        let json = """
        {"version":1,"note":"top","items":[
          {"id":"x","ingredientId":"x","text":"Domates","recipeIds":["r1"],
           "changed":"2026-11-30T10:00:00Z","aisle":3}]}
        """
        let file = try ModelCoding.decoder().decode(ShoppingFile.self, from: Data(json.utf8))
        let top = try object(try ModelCoding.encoder().encode(file))
        #expect(top["note"] as? String == "top")
        let items = try #require(top["items"] as? [[String: Any]])
        #expect(items.first?["aisle"] as? Int == 3)
        #expect(items.first?["recipeIds"] as? [String] == ["r1"])
    }

    @Test func removedFalseNotWritten() throws {
        let live = ShoppingItem(id: "x", recipeIds: [], changed: t(0))
        let gone = ShoppingItem(id: "y", recipeIds: [], changed: t(0), removed: true)
        #expect(try object(try ModelCoding.encoder().encode(live))["removed"] == nil)
        #expect(try object(try ModelCoding.encoder().encode(gone))["removed"] as? Bool == true)
    }

    @Test func absentOptionalsNotWritten() throws {
        let item = ShoppingItem(id: "x", recipeIds: [], changed: t(0))
        let o = try object(try ModelCoding.encoder().encode(item))
        #expect(o["ingredientId"] == nil)
        #expect(o["text"] == nil)
    }

    @Test func mergeUnionsByIdLaterWins() {
        let a = ShoppingFile(items: [ShoppingItem(id: "x", recipeIds: ["r1"], changed: t(0)),
                                     ShoppingItem(id: "only-a", changed: t(0))])
        let b = ShoppingFile(items: [ShoppingItem(id: "x", recipeIds: ["r2"], changed: t(5)),
                                     ShoppingItem(id: "only-b", changed: t(0))])
        let merged = EntryMerge.merge(a, b)
        #expect(merged.items.map(\.id) == ["x", "only-a", "only-b"])
        #expect(merged.items.first?.recipeIds == ["r2"])
    }

    @Test func reAddAfterRemoveLaterWins() {
        let a = ShoppingFile(items: [ShoppingItem(id: "x", changed: t(0), removed: true)])
        let b = ShoppingFile(items: [ShoppingItem(id: "x", changed: t(1))])
        #expect(EntryMerge.merge(a, b).items.first?.removed == false)
        #expect(EntryMerge.merge(b, a).items.first?.removed == false)
    }

    @Test func removeAfterAddLaterWins() {
        let a = ShoppingFile(items: [ShoppingItem(id: "x", changed: t(0))])
        let b = ShoppingFile(items: [ShoppingItem(id: "x", changed: t(1), removed: true)])
        #expect(EntryMerge.merge(a, b).items.first?.removed == true)
        #expect(EntryMerge.merge(b, a).items.first?.removed == true)
    }
}
