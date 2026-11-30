import Foundation

nonisolated enum IngredientCategory: String, CaseIterable, Codable, Sendable {
    case protein, carb, vegetable, fruit, spice, oilSauce, dairy, other

    var title: String {
        switch self {
        case .protein: "Protein"
        case .carb: "Karbonhidrat"
        case .vegetable: "Sebze"
        case .fruit: "Meyve"
        case .spice: "Baharat"
        case .oilSauce: "Yağ ve sos"
        case .dairy: "Süt ürünü"
        case .other: "Diğer"
        }
    }
}

nonisolated struct Ingredient: Codable, Sendable, Identifiable, Equatable {
    var id: String
    var name: String
    var category: IngredientCategory
    var changed: Date
    var deleted: Bool
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case id, name, category, changed, deleted }
    private static let known: Set<String> = ["id", "name", "category", "changed", "deleted"]

    init(id: String, name: String, category: IngredientCategory, changed: Date,
         deleted: Bool = false, extra: JSONObject = [:]) {
        self.id = id; self.name = name; self.category = category
        self.changed = changed; self.deleted = deleted; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decode(IngredientCategory.self, forKey: .category)
        changed = try c.decode(Date.self, forKey: .changed)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(category, forKey: .category)
        try c.encode(changed, forKey: .changed)
        if deleted { try c.encode(true, forKey: .deleted) }
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated extension Array where Element == Ingredient {
    /// The order of the file: category in the app's fixed order, then the folded name, then the id. The same set always
    /// gives the same bytes, so a save does not rewrite the file in another order.
    func inFileOrder() -> [Ingredient] {
        let rank = Dictionary(uniqueKeysWithValues: IngredientCategory.allCases.enumerated().map { ($1, $0) })
        return sorted { a, b in
            let (ra, rb) = (rank[a.category] ?? 0, rank[b.category] ?? 0)
            if ra != rb { return ra < rb }
            let (na, nb) = (TurkishText.fold(a.name), TurkishText.fold(b.name))
            if na != nb { return na < nb }
            return a.id < b.id
        }
    }
}

nonisolated struct IngredientsFile: Codable, Sendable, Equatable {
    var version: Int
    var ingredients: [Ingredient]
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case version, ingredients }
    private static let known: Set<String> = ["version", "ingredients"]

    init(version: Int = 1, ingredients: [Ingredient] = [], extra: JSONObject = [:]) {
        self.version = version; self.ingredients = ingredients; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        ingredients = try c.decodeIfPresent([Ingredient].self, forKey: .ingredients) ?? []
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(ingredients, forKey: .ingredients)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}
