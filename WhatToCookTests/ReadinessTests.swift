import Testing
import Foundation
@testable import WhatToCook

struct ReadinessTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func ing(_ id: String, deleted: Bool = false) -> Ingredient {
        Ingredient(id: id, name: id, category: .other, changed: day, deleted: deleted)
    }

    private func recipe(_ id: String, _ name: String, type: RecipeType = .main,
                        links: [String?]) -> Recipe {
        Recipe(id: id, name: name, type: type,
               lines: links.map { IngredientLine(text: "line", ingredientId: $0) },
               created: day, updated: day)
    }

    private func pantry(_ present: [String]) -> [String: PantryEntry] {
        Dictionary(uniqueKeysWithValues: present.map { ($0, PantryEntry(present: true, changed: day)) })
    }

    @Test func sectionThresholds() {
        #expect(ReadinessSection.of(missingCount: 0) == .ready)
        #expect(ReadinessSection.of(missingCount: 1) == .fewMissing)
        #expect(ReadinessSection.of(missingCount: 2) == .fewMissing)
        #expect(ReadinessSection.of(missingCount: 3) == .needsShopping)
        #expect(ReadinessSection.of(missingCount: 7) == .needsShopping)
        #expect(ReadinessSection.ready.title == "Hemen yapabilirsin")
        #expect(ReadinessSection.fewMissing.title == "Biraz eksik")
        #expect(ReadinessSection.needsShopping.title == "Alışveriş gerek")
    }

    @Test func lineGroupsFollowTheRules() {
        let ings = ["onion": ing("onion"), "rice": ing("rice"), "gone": ing("gone", deleted: true)]
        let r = Recipe(id: "r", name: "Pilav", type: .main, lines: [
            IngredientLine(text: "1 soğan", ingredientId: "onion"),
            IngredientLine(text: "2 soğan", ingredientId: "onion"),
            IngredientLine(text: "pirinç", ingredientId: "rice"),
            IngredientLine(text: "su"),
            IngredientLine(text: "silinmiş", ingredientId: "gone"),
            IngredientLine(text: "bilinmeyen", ingredientId: "nope"),
        ], created: day, updated: day)
        let p = pantry(["rice"])
        let groups = Readiness.lineGroups(r, ingredients: ings, pantry: p)
        #expect(groups.missing.map(\.text) == ["1 soğan", "2 soğan"])
        #expect(groups.have.map(\.text) == ["pirinç"])
        #expect(groups.unlinked.map(\.text) == ["su", "silinmiş", "bilinmeyen"])
        // Two lines, one ingredient: the page header counts ingredients, like the row's "Eksik:" list.
        #expect(Readiness.of(r, ingredients: ings, pantry: p).missing.count == 1)
    }

    @Test func duplicateLinkCountsOnce() {
        let ings = ["onion": ing("onion"), "rice": ing("rice")]
        let r = recipe("r", "Pilav", links: ["onion", "onion", "rice"])
        let result = Readiness.of(r, ingredients: ings, pantry: pantry(["rice"]))
        #expect(result.dots.count == 2)
        #expect(result.dots == [TraceDot(ingredientId: "onion", present: false),
                                TraceDot(ingredientId: "rice", present: true)])
        #expect(result.missing.map(\.id) == ["onion"])
        #expect(result.section == .fewMissing)
    }

    @Test func unknownIdIsUnlinked() {
        let ings = ["rice": ing("rice")]
        let r = recipe("r", "Pilav", links: ["ghost", nil, "rice"])
        let result = Readiness.of(r, ingredients: ings, pantry: pantry(["rice"]))
        #expect(result.dots.map(\.ingredientId) == ["rice"])
        #expect(result.missing.isEmpty)
    }

    @Test func tombstonedIdIsUnlinked() {
        let ings = ["gone": ing("gone", deleted: true)]
        let result = Readiness.of(recipe("r", "X", links: ["gone"]), ingredients: ings, pantry: [:])
        #expect(result.dots.isEmpty)
        #expect(result.section == .ready)
    }

    @Test func sectionsSortAndHideEmpty() {
        let ings = Dictionary(uniqueKeysWithValues: ["a", "b", "c", "d"].map { ($0, ing($0)) })
        let pilav = recipe("1", "Pilav", links: ["a"])
        let menemen = recipe("2", "Menemen", links: ["b", "c"])
        let kofte = recipe("3", "Köfte", links: ["b", "d"])
        let sezar = recipe("4", "Sezar", links: ["a", "b"])
        let result = Readiness.sections([menemen, kofte, sezar, pilav], ingredients: ings,
                                        pantry: pantry(["a"]), type: nil)
        #expect(result.map(\.0) == [.ready, .fewMissing])
        #expect(result[0].1.map(\.name) == ["Pilav"])
        #expect(result[1].1.map(\.name) == ["Sezar", "Köfte", "Menemen"])
    }

    @Test func sectionsFromPrecomputedReadinessMatch() async throws {
        let snapshot = try await FolderStore(folder: try fixtureCopy("folder-basic")).load()
        let recipes = Array(snapshot.recipes.values)
        let ings = Dictionary(uniqueKeysWithValues: snapshot.ingredients.ingredients.map { ($0.id, $0) })
        let pan = snapshot.pantry.items
        let scored = recipes.map { ($0, Readiness.of($0, ingredients: ings, pantry: pan)) }
        for type in [nil] + RecipeType.allCases.map(Optional.some) {
            let old = Readiness.sections(recipes, ingredients: ings, pantry: pan, type: type)
            let new = Readiness.sections(scored, type: type)
            #expect(old.map(\.0) == new.map(\.0))
            #expect(old.map { $0.1.map(\.id) } == new.map { $0.1.map(\.id) })
        }
    }

    @Test func typeFilter() {
        let ings = ["a": ing("a")]
        let soup = recipe("1", "Mercimek", type: .soup, links: ["a"])
        let main = recipe("2", "Köfte", type: .main, links: ["a"])
        let result = Readiness.sections([soup, main], ingredients: ings, pantry: [:], type: .soup)
        #expect(result.flatMap(\.1).map(\.id) == ["1"])
    }

    @Test func usageListsRecipesLinkingIngredient() {
        let r1 = recipe("1", "A", links: ["x", "y"])
        let r2 = recipe("2", "B", links: ["y"])
        let r3 = recipe("3", "C", links: [nil])
        #expect(Readiness.usage(of: "y", in: [r1, r2, r3]).map(\.id) == ["1", "2"])
        #expect(Readiness.usage(of: "x", in: [r1, r2, r3]).map(\.id) == ["1"])
        #expect(Readiness.usage(of: "z", in: [r1, r2, r3]).isEmpty)
    }

    @Test func usageIndexMatchesUsage() async throws {
        let snapshot = try await FolderStore(folder: try fixtureCopy("folder-basic")).load()
        var recipes = Array(snapshot.recipes.values)
        recipes.append(recipe("dup", "Aaa", links: ["x", "x", nil]))
        let index = Readiness.usageIndex(recipes)
        let ids = Set(snapshot.ingredients.ingredients.map(\.id)).union(["x"])
        for id in ids {
            let expected = Set(Readiness.usage(of: id, in: recipes).map(\.id))
            let actual = (index[id] ?? []).map(\.id)
            #expect(Set(actual) == expected)
            #expect(actual.count == expected.count)
        }
        #expect(index["x"]?.count == 1)
        let names = (index.values.first(where: { $0.count > 1 }) ?? []).map(\.name)
        #expect(names == names.sorted { TurkishText.compare($0, $1) == .orderedAscending })
    }
}
