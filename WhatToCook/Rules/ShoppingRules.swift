import Foundation

nonisolated enum ShoppingGroup: Hashable, Sendable {
    case category(IngredientCategory)
    case notInPantry

    var title: String {
        switch self {
        case .category(let c): c.title
        case .notInPantry: "Kilerde olmayanlar"
        }
    }
}

nonisolated struct ShoppingRow: Identifiable, Equatable, Sendable {
    let item: ShoppingItem
    let name: String
    let recipeNames: [String]
    var id: String { item.id }
}

nonisolated enum MissingButton: Equatable, Sendable {
    case add(Int), onList, hidden
}

nonisolated enum ShoppingRules {
    /// Adds each missing ingredient to the list for `recipeId`. A live item gets the recipe id (once); a removed or
    /// absent item is written fresh with this recipe only.
    static func addMissing(_ missing: [Ingredient], recipeId: String, to items: [String: ShoppingItem],
                           stamp: (Date?) -> Date) -> [String: ShoppingItem] {
        var result = items
        for ingredient in missing {
            if var item = result[ingredient.id], !item.removed {
                guard !item.recipeIds.contains(recipeId) else { continue }
                item.recipeIds.append(recipeId)
                item.changed = stamp(item.changed)
                result[ingredient.id] = item
            } else {
                // A revived tombstone keeps the keys this build does not know.
                let previous = result[ingredient.id]
                result[ingredient.id] = ShoppingItem(id: ingredient.id, ingredientId: ingredient.id,
                                                     text: ingredient.name, recipeIds: [recipeId],
                                                     changed: stamp(previous?.changed), removed: false,
                                                     extra: previous?.extra ?? [:])
            }
        }
        return result
    }

    /// Adds a free-text item. Empty text, or text equal (folded) to a live free item, changes nothing.
    static func addFree(_ text: String, to items: [String: ShoppingItem], id: String,
                        now: Date) -> [String: ShoppingItem] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        let folded = TurkishText.fold(trimmed)
        let duplicate = items.values.contains {
            !$0.removed && $0.ingredientId == nil && TurkishText.fold($0.text ?? "") == folded
        }
        guard !duplicate else { return items }
        var result = items
        result[id] = ShoppingItem(id: id, text: trimmed, changed: now)
        return result
    }

    /// Drops `recipeId` from live items that hold it. An item left with no recipe stays on the list.
    static func removingRecipe(_ recipeId: String, from items: [String: ShoppingItem],
                               stamp: (Date?) -> Date) -> [String: ShoppingItem] {
        var result = items
        for (key, var item) in items where !item.removed && item.recipeIds.contains(recipeId) {
            item.recipeIds.removeAll { $0 == recipeId }
            item.changed = stamp(item.changed)
            result[key] = item
        }
        return result
    }

    static func groups(_ items: [String: ShoppingItem], ingredients: [String: Ingredient],
                       recipes: [String: Recipe]) -> [(ShoppingGroup, [ShoppingRow])] {
        var buckets: [ShoppingGroup: [ShoppingRow]] = [:]
        for item in items.values where !item.removed {
            let names = item.recipeIds.compactMap { recipes[$0]?.name }
            if let id = item.ingredientId, let ingredient = ingredients[id], !ingredient.deleted {
                buckets[.category(ingredient.category), default: []]
                    .append(ShoppingRow(item: item, name: ingredient.name, recipeNames: names))
            } else {
                buckets[.notInPantry, default: []]
                    .append(ShoppingRow(item: item, name: item.text ?? "", recipeNames: names))
            }
        }
        let order = IngredientCategory.allCases.map { ShoppingGroup.category($0) } + [.notInPantry]
        return order.compactMap { group in
            guard let rows = buckets[group] else { return nil }
            let sorted = rows.sorted {
                let c = TurkishText.compare($0.name, $1.name)
                return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
            }
            return (group, sorted)
        }
    }

    /// `n` = missing ingredients with no live item, or with a live item that does not name `recipeId` yet (listed
    /// for another recipe: adding puts this recipe's name under it, the list count stays). `.onList` when every
    /// missing ingredient is listed for this recipe.
    static func button(missing: [Ingredient], items: [String: ShoppingItem], recipeId: String) -> MissingButton {
        guard !missing.isEmpty else { return .hidden }
        let n = missing.filter { ingredient in
            guard let item = items[ingredient.id], !item.removed else { return true }
            return !item.recipeIds.contains(recipeId)
        }.count
        return n == 0 ? .onList : .add(n)
    }

    static func liveCount(_ items: [String: ShoppingItem]) -> Int {
        items.values.filter { !$0.removed }.count
    }
}
