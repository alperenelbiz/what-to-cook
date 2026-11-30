import Testing
import Foundation
@testable import WhatToCook

struct ShoppingRulesTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private var stamp: (Date?) -> Date { { _ in Date(timeIntervalSince1970: 1_800_000_100) } }

    private func ing(_ id: String, _ name: String, _ category: IngredientCategory = .other,
                     deleted: Bool = false) -> Ingredient {
        Ingredient(id: id, name: name, category: category, changed: day, deleted: deleted)
    }

    private func recipe(_ id: String, _ name: String) -> Recipe {
        Recipe(id: id, name: name, type: .main, lines: [], created: day, updated: day)
    }

    @Test func addMissingCreatesOneItemPerIngredient() {
        let items = ShoppingRules.addMissing([ing("a", "Süt"), ing("b", "Un")], recipeId: "r1",
                                             to: [:], stamp: stamp)
        #expect(items.count == 2)
        #expect(items["a"]?.ingredientId == "a")
        #expect(items["a"]?.text == "Süt")
        #expect(items["a"]?.recipeIds == ["r1"])
        #expect(items["a"]?.removed == false)
        #expect(items["a"]?.changed == Date(timeIntervalSince1970: 1_800_000_100))
    }

    @Test func sameIngredientFromTwoRecipesIsOneItem() {
        var items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r1", to: [:], stamp: stamp)
        items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r2", to: items, stamp: stamp)
        #expect(items.count == 1)
        #expect(items["a"]?.recipeIds == ["r1", "r2"])
        items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r2", to: items, stamp: stamp)
        #expect(items["a"]?.recipeIds == ["r1", "r2"])
    }

    @Test func removingRecipeKeepsItemForOther() {
        var items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r1", to: [:], stamp: stamp)
        items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r2", to: items, stamp: stamp)
        items = ShoppingRules.removingRecipe("r1", from: items, stamp: stamp)
        #expect(items["a"]?.recipeIds == ["r2"])
        #expect(items["a"]?.removed == false)
    }

    @Test func itemWithNoRecipeLeftStays() {
        var items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r1", to: [:], stamp: stamp)
        items = ShoppingRules.removingRecipe("r1", from: items, stamp: stamp)
        #expect(items["a"]?.recipeIds == [])
        #expect(items["a"]?.removed == false)
        #expect(ShoppingRules.liveCount(items) == 1)
    }

    @Test func removedItemRevivesWithNewRecipeOnly() {
        var items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r1", to: [:], stamp: stamp)
        items["a"]?.removed = true
        items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r2", to: items, stamp: stamp)
        #expect(items["a"]?.removed == false)
        #expect(items["a"]?.recipeIds == ["r2"])
    }

    @Test func revivedItemKeepsUnknownKeys() {
        var items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r1", to: [:], stamp: stamp)
        items["a"]?.removed = true
        items["a"]?.extra = ["future": .string("x")]
        items = ShoppingRules.addMissing([ing("a", "Süt")], recipeId: "r2", to: items, stamp: stamp)
        #expect(items["a"]?.removed == false)
        #expect(items["a"]?.extra == ["future": .string("x")])
    }

    @Test func freeDuplicateIgnored() {
        var items = ShoppingRules.addFree("Deterjan", to: [:], id: "f1", now: day)
        items = ShoppingRules.addFree(" deterjan ", to: items, id: "f2", now: day)
        items = ShoppingRules.addFree("   ", to: items, id: "f3", now: day)
        #expect(items.count == 1)
        #expect(items["f1"]?.text == "Deterjan")
        #expect(items["f1"]?.ingredientId == nil)
    }

    @Test func groupsFollowCategoryOrderThenNotInPantry() {
        let ingredients = ["a": ing("a", "Süt", .dairy), "b": ing("b", "Tavuk", .protein),
                           "c": ing("c", "Çilek", .fruit), "d": ing("d", "Zeytin", .fruit)]
        var items = ShoppingRules.addMissing(Array(ingredients.values), recipeId: "r1", to: [:], stamp: stamp)
        items = ShoppingRules.addFree("Deterjan", to: items, id: "f1", now: day)
        let result = ShoppingRules.groups(items, ingredients: ingredients, recipes: ["r1": recipe("r1", "Çorba")])
        #expect(result.map(\.0) == [.category(.protein), .category(.fruit), .category(.dairy), .notInPantry])
        #expect(result[1].1.map(\.name) == ["Çilek", "Zeytin"])
        #expect(result[0].1[0].recipeNames == ["Çorba"])
        #expect(result[3].1.map(\.name) == ["Deterjan"])
        #expect(ShoppingGroup.notInPantry.title == "Kilerde olmayanlar")
        #expect(ShoppingGroup.category(.dairy).title == "Süt ürünü")
    }

    @Test func deletedIngredientItemShowsUnderNotInPantryByText() {
        let items = ShoppingRules.addMissing([ing("a", "Süt", .dairy), ing("b", "Un", .carb)], recipeId: "r1",
                                             to: [:], stamp: stamp)
        let ingredients = ["a": ing("a", "Süt", .dairy, deleted: true)]
        let result = ShoppingRules.groups(items, ingredients: ingredients, recipes: [:])
        #expect(result.map(\.0) == [.notInPantry])
        #expect(result[0].1.map(\.name) == ["Süt", "Un"])
        #expect(result[0].1[0].recipeNames == [])
    }

    @Test func buttonStates() {
        let a = ing("a", "Süt"), b = ing("b", "Un")
        let none: [String: ShoppingItem] = [:]
        #expect(ShoppingRules.button(missing: [a, b], items: none, recipeId: "r1") == .add(2))
        let one = ShoppingRules.addMissing([a], recipeId: "r1", to: none, stamp: stamp)
        #expect(ShoppingRules.button(missing: [a, b], items: one, recipeId: "r1") == .add(1))
        let both = ShoppingRules.addMissing([b], recipeId: "r1", to: one, stamp: stamp)
        #expect(ShoppingRules.button(missing: [a, b], items: both, recipeId: "r1") == .onList)
        #expect(ShoppingRules.button(missing: [], items: both, recipeId: "r1") == .hidden)
    }

    /// 2026-11-30: a recipe whose missing ingredients are listed for another recipe can still add its name.
    @Test func buttonCountsListedItemsWithoutThisRecipe() {
        let a = ing("a", "Maydanoz"), b = ing("b", "Un")
        let forSoup = ShoppingRules.addMissing([a], recipeId: "soup", to: [:], stamp: stamp)
        #expect(ShoppingRules.button(missing: [a], items: forSoup, recipeId: "kofte") == .add(1))
        #expect(ShoppingRules.button(missing: [a, b], items: forSoup, recipeId: "kofte") == .add(2))
        let both = ShoppingRules.addMissing([a], recipeId: "kofte", to: forSoup, stamp: stamp)
        #expect(both["a"]?.recipeIds == ["soup", "kofte"])
        #expect(ShoppingRules.button(missing: [a], items: both, recipeId: "kofte") == .onList)
        #expect(ShoppingRules.liveCount(both) == 1)
    }
}
