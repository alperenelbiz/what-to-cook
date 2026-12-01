import Foundation

nonisolated enum ReadinessSection: Int, CaseIterable, Sendable {
    case ready, fewMissing, needsShopping

    var title: String {
        switch self {
        case .ready: "Hemen yapabilirsin"
        case .fewMissing: "Biraz eksik"
        case .needsShopping: "Alışveriş gerek"
        }
    }

    static func of(missingCount: Int) -> ReadinessSection {
        switch missingCount {
        case ..<1: .ready
        case 1...2: .fewMissing
        default: .needsShopping
        }
    }
}

nonisolated struct TraceDot: Equatable, Sendable {
    let ingredientId: String
    let present: Bool
}

nonisolated struct RecipeReadiness: Equatable, Sendable {
    let recipeId: String
    let dots: [TraceDot]
    let missing: [Ingredient]

    var section: ReadinessSection { .of(missingCount: missing.count) }
}

/// A recipe's ingredient lines by group (recipe page). Same rules as `Readiness.of`: a line whose ingredient is
/// missing from the pantry (no entry counts as missing) is `missing`, one that is present is `have`, one with no link,
/// an unknown id or a deleted ingredient is `unlinked`. Every line is in exactly one group, in recipe order.
nonisolated struct LineGroups: Equatable, Sendable {
    var missing: [IngredientLine] = []
    var have: [IngredientLine] = []
    var unlinked: [IngredientLine] = []
}

nonisolated enum Readiness {
    static func lineGroups(_ recipe: Recipe, ingredients: [String: Ingredient],
                           pantry: [String: PantryEntry]) -> LineGroups {
        var groups = LineGroups()
        for line in recipe.lines {
            guard let id = line.ingredientId, let ingredient = ingredients[id], !ingredient.deleted else {
                groups.unlinked.append(line)
                continue
            }
            if pantry[id]?.present ?? false { groups.have.append(line) } else { groups.missing.append(line) }
        }
        return groups
    }

    static func of(_ recipe: Recipe, ingredients: [String: Ingredient],
                   pantry: [String: PantryEntry]) -> RecipeReadiness {
        var seen = Set<String>()
        var dots: [TraceDot] = []
        var missing: [Ingredient] = []
        for line in recipe.lines {
            guard let id = line.ingredientId, !seen.contains(id),
                  let ingredient = ingredients[id], !ingredient.deleted else { continue }
            seen.insert(id)
            let present = pantry[id]?.present ?? false
            dots.append(TraceDot(ingredientId: id, present: present))
            if !present { missing.append(ingredient) }
        }
        return RecipeReadiness(recipeId: recipe.id, dots: dots, missing: missing)
    }

    static func sections(_ recipes: [Recipe], ingredients: [String: Ingredient],
                         pantry: [String: PantryEntry],
                         type: RecipeType?) -> [(ReadinessSection, [Recipe])] {
        sections(recipes.map { ($0, Readiness.of($0, ingredients: ingredients, pantry: pantry)) }, type: type)
    }

    /// Same as `sections(_:ingredients:pantry:type:)` for readiness that is already computed (`AppModel.readiness(of:)`).
    static func sections(_ allScored: [(Recipe, RecipeReadiness)],
                         type: RecipeType?) -> [(ReadinessSection, [Recipe])] {
        let scored = allScored.filter { type == nil || $0.0.type == type }
        return ReadinessSection.allCases.compactMap { section in
            let members = scored
                .filter { $0.1.section == section }
                .sorted { l, r in
                    if l.1.missing.count != r.1.missing.count {
                        return l.1.missing.count < r.1.missing.count
                    }
                    return TurkishText.compare(l.0.name, r.0.name) == .orderedAscending
                }
                .map(\.0)
            return members.isEmpty ? nil : (section, members)
        }
    }

    static func usage(of ingredientId: String, in recipes: [Recipe]) -> [Recipe] {
        recipes.filter { r in r.lines.contains { $0.ingredientId == ingredientId } }
    }

    /// Ingredient id -> the recipes that link it, each recipe once, by name (`TurkishText.compare`). One pass over
    /// the recipes; `usage(of:in:)` scans them for every ingredient.
    static func usageIndex(_ recipes: some Collection<Recipe>) -> [String: [Recipe]] {
        var index: [String: [Recipe]] = [:]
        for recipe in recipes {
            var seen = Set<String>()
            for case let id? in recipe.lines.map(\.ingredientId) where seen.insert(id).inserted {
                index[id, default: []].append(recipe)
            }
        }
        return index.mapValues { $0.sorted { TurkishText.compare($0.name, $1.name) == .orderedAscending } }
    }
}
