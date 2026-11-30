import Testing
import Foundation
@testable import WhatToCook

struct SuggestionsTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func ing(_ id: String, _ name: String, deleted: Bool = false) -> Ingredient {
        Ingredient(id: id, name: name, category: .other, changed: day, deleted: deleted)
    }

    private var all: [Ingredient] {
        [ing("maydanoz", "Maydanoz"), ing("dereotu", "Dereotu"), ing("kuru-sogan", "Kuru soğan")]
    }

    private func pantry(_ present: [String]) -> [String: PantryEntry] {
        Dictionary(uniqueKeysWithValues: present.map { ($0, PantryEntry(present: true, changed: day)) })
    }

    @Test func partialWordFindsIngredient() {
        let result = Suggestions.forLine("yarım demet maydan", ingredients: all, pantry: [:])
        #expect(result.first?.ingredient.id == "maydanoz")
    }

    @Test func uppercaseTurkishMatches() {
        let list = [ing("ispanak", "Ispanak")]
        #expect(Suggestions.forLine("ISPANAK", ingredients: list, pantry: [:]).map(\.ingredient.id) == ["ispanak"])
        #expect(Suggestions.forLine("izmir köftesi", ingredients: list, pantry: [:]).isEmpty)
    }

    @Test func deletedIngredientsNeverSuggested() {
        let list = [ing("maydanoz", "Maydanoz", deleted: true)]
        #expect(Suggestions.forLine("maydanoz", ingredients: list, pantry: [:]).isEmpty)
    }

    @Test func inPantryFlag() {
        let missing = Suggestions.forLine("maydanoz", ingredients: all, pantry: [:])
        #expect(missing.first?.inPantry == false)
        let there = Suggestions.forLine("maydanoz", ingredients: all, pantry: pantry(["maydanoz"]))
        #expect(there.first?.inPantry == true)
        let off = ["maydanoz": PantryEntry(present: false, changed: day)]
        #expect(Suggestions.forLine("maydanoz", ingredients: all, pantry: off).first?.inPantry == false)
    }

    @Test func newNameFromText() {
        #expect(Suggestions.newName(from: "yarım demet maydan") == "Maydan")
        #expect(Suggestions.newName(from: "bir tutam ıspanak") == "Ispanak")
        #expect(Suggestions.newName(from: "iki adet incir") == "İncir")
        #expect(Suggestions.newName(from: "1 su") == "1 su")
    }

    @Test func rankingByWordCountThenLength() {
        let list = [ing("a", "Kuru soğan"), ing("b", "Soğan"), ing("c", "Kuru fasulye")]
        let result = Suggestions.forLine("kuru soğan", ingredients: list, pantry: [:], limit: 5)
        #expect(result.map(\.ingredient.id) == ["a", "b", "c"])
        #expect(Suggestions.forLine("kuru soğan", ingredients: list, pantry: [:], limit: 1).count == 1)
    }
}
