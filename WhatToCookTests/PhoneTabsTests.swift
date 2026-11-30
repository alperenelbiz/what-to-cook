import Testing
import Foundation
@testable import WhatToCook

struct PhoneTabsTests {
    private func item(_ id: String, removed: Bool = false) -> ShoppingItem {
        ShoppingItem(id: id, ingredientId: id, text: id, recipeIds: [],
                     changed: Date(timeIntervalSince1970: 1_800_000_000), removed: removed, extra: [:])
    }

    @Test func onlyShoppingCarriesABadge() {
        let items = ["a": item("a")]
        #expect(PhoneTabs.badge(.recipes, shopping: items) == 0)
        #expect(PhoneTabs.badge(.pantry, shopping: items) == 0)
        #expect(PhoneTabs.badge(.search, shopping: items) == 0)
        #expect(PhoneTabs.badge(.shopping, shopping: items) == 1)
    }

    @Test func shoppingBadgeCountsLiveItemsOnly() {
        let items = ["a": item("a"), "b": item("b"), "c": item("c", removed: true)]
        #expect(PhoneTabs.badge(.shopping, shopping: items) == 2)
        #expect(PhoneTabs.badge(.shopping, shopping: [:]) == 0)
    }

    @Test func startingTabFlagNamesTheTab() {
        #expect(PhoneTabs.tab(named: "pantry") == .pantry)
        #expect(PhoneTabs.tab(named: "shopping") == .shopping)
        #expect(PhoneTabs.tab(named: "search") == .search)
        #expect(PhoneTabs.tab(named: "recipes") == .recipes)
        #expect(PhoneTabs.tab(named: "nope") == nil)
    }
}
