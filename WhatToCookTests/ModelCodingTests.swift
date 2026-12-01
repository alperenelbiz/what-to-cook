import Testing
import Foundation
@testable import WhatToCook

struct ModelCodingTests {
    private func object(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private let recipeJSON = """
    {
      "version": 1,
      "id": "6f1c",
      "name": "Mercimek koftesi",
      "type": "starter",
      "rating": 5,
      "lines": [{"text": "Yarim demet maydanoz", "amount": "2"}],
      "steps": ["Mercimegi yika"],
      "created": "2026-11-30T10:00:00Z",
      "updated": "2026-11-30T10:00:00Z"
    }
    """

    @Test func unknownKeysSurviveRoundTrip() throws {
        let recipe = try ModelCoding.decoder().decode(Recipe.self, from: Data(recipeJSON.utf8))
        let out = try ModelCoding.encoder().encode(recipe)
        let top = try object(out)
        #expect(top["rating"] as? Int == 5)
        let lines = try #require(top["lines"] as? [[String: Any]])
        #expect(lines.first?["amount"] as? String == "2")
    }

    @Test func nestedUnknownKeysSurvive() throws {
        let json = """
        {"id":"1","name":"x","type":"main",
         "nutrition":{"kcal":310,"fiber":3},
         "source":{"kind":"book","text":"s. 84","page":84},
         "created":"2026-11-30T10:00:00Z","updated":"2026-11-30T10:00:00Z"}
        """
        let recipe = try ModelCoding.decoder().decode(Recipe.self, from: Data(json.utf8))
        let top = try object(try ModelCoding.encoder().encode(recipe))
        let nutrition = try #require(top["nutrition"] as? [String: Any])
        let source = try #require(top["source"] as? [String: Any])
        #expect(nutrition["fiber"] as? Int == 3)
        #expect(source["page"] as? Int == 84)
    }

    @Test func absentOptionalsAreNotWritten() throws {
        let recipe = try ModelCoding.decoder().decode(Recipe.self, from: Data(recipeJSON.utf8))
        #expect(recipe.nutrition == nil && recipe.image == nil && recipe.source == nil && recipe.note == nil)
        let top = try object(try ModelCoding.encoder().encode(recipe))
        for key in ["nutrition", "image", "source", "note", "servings", "minutes"] {
            #expect(top[key] == nil)
        }
        let lines = try #require(top["lines"] as? [[String: Any]])
        #expect(lines.first?["ingredientId"] == nil)
    }

    @Test func datesWithAndWithoutFraction() throws {
        struct Box: Codable { var d: Date }
        let plain = try ModelCoding.decoder().decode(Box.self, from: Data(#"{"d":"2026-11-30T10:00:00Z"}"#.utf8))
        let frac = try ModelCoding.decoder().decode(Box.self, from: Data(#"{"d":"2026-11-30T10:00:00.250Z"}"#.utf8))
        #expect(frac.d.timeIntervalSince(plain.d) == 0.25)
        let text = String(decoding: try ModelCoding.encoder().encode(frac), as: UTF8.self)
        #expect(text.contains("2026-11-30T10:00:00.250Z"))
    }

    @Test func specSampleDecodes() throws {
        let json = """
        {
          "version": 1,
          "id": "6f1c0000-0000-0000-0000-000000000001",
          "name": "Mercimek köftesi",
          "type": "starter",
          "servings": 4,
          "minutes": 40,
          "nutrition": {"kcal": 310, "protein": 14, "carbs": 48, "fat": 7},
          "image": "6f1c.jpg",
          "lines": [{"text": "Yarım demet maydanoz", "ingredientId": "abc"}],
          "steps": ["Mercimeği yıka…", "…"],
          "source": {"kind": "book", "text": "Kitap, s. 84"},
          "note": "Pul biberi yarıya indir.",
          "created": "2026-11-30T10:00:00Z",
          "updated": "2026-11-30T10:00:00Z"
        }
        """
        let recipe = try ModelCoding.decoder().decode(Recipe.self, from: Data(json.utf8))
        #expect(recipe.type == .starter)
        #expect(recipe.nutrition?.kcal == 310)
        #expect(recipe.source?.kind == .book)
        #expect(recipe.lines.first?.ingredientId == "abc")
    }

    @Test func deletedFalseIsNotWritten() throws {
        let ing = Ingredient(id: "1", name: "Maydanoz", category: .vegetable,
                             changed: Date(timeIntervalSince1970: 0), deleted: false, extra: [:])
        let top = try object(try ModelCoding.encoder().encode(ing))
        #expect(top["deleted"] == nil)
        var gone = ing
        gone.deleted = true
        let top2 = try object(try ModelCoding.encoder().encode(gone))
        #expect(top2["deleted"] as? Bool == true)
    }

    @Test func unknownCategoryFails() {
        let json = #"{"id":"1","name":"Fistik","category":"nuts","changed":"2026-11-30T10:00:00Z"}"#
        #expect(throws: (any Error).self) {
            try ModelCoding.decoder().decode(Ingredient.self, from: Data(json.utf8))
        }
    }

    /// Both date forms the folder holds decode to the right instant, and encode back in the fractional form, on many
    /// threads at once (the formatters are shared).
    @Test func datesRoundTripInBothForms() async throws {
        struct Stamp: Codable, Equatable { let at: Date }
        let plain = Data(#"{"at":"2026-11-30T10:00:00Z"}"#.utf8), fractional = Data(#"{"at":"2026-11-30T10:00:00.123Z"}"#.utf8)
        let base = Date(timeIntervalSince1970: 1_796_032_800)
        @Sendable func encodedAt(_ stamp: Stamp) throws -> String? {
            (try JSONSerialization.jsonObject(with: ModelCoding.encoder().encode(stamp)) as? [String: Any])?["at"] as? String
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    for _ in 0..<50 {
                        let a = try ModelCoding.decoder().decode(Stamp.self, from: plain)
                        let b = try ModelCoding.decoder().decode(Stamp.self, from: fractional)
                        #expect(a.at == base)
                        #expect(abs(b.at.timeIntervalSince(base) - 0.123) < 0.0005)
                        #expect(try encodedAt(a) == "2026-11-30T10:00:00.000Z")
                        #expect(try encodedAt(b) == "2026-11-30T10:00:00.123Z")
                    }
                }
            }
            try await group.waitForAll()
        }
    }
}
