import Foundation

nonisolated struct ShoppingItem: Codable, Sendable, Identifiable, Equatable {
    var id: String
    var ingredientId: String?
    var text: String?
    var recipeIds: [String]
    var changed: Date
    var removed: Bool
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case id, ingredientId, text, recipeIds, changed, removed }
    private static let known: Set<String> = ["id", "ingredientId", "text", "recipeIds", "changed", "removed"]

    init(id: String, ingredientId: String? = nil, text: String? = nil, recipeIds: [String] = [],
         changed: Date, removed: Bool = false, extra: JSONObject = [:]) {
        self.id = id; self.ingredientId = ingredientId; self.text = text; self.recipeIds = recipeIds
        self.changed = changed; self.removed = removed; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        ingredientId = try c.decodeIfPresent(String.self, forKey: .ingredientId)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        recipeIds = try c.decodeIfPresent([String].self, forKey: .recipeIds) ?? []
        changed = try c.decode(Date.self, forKey: .changed)
        removed = try c.decodeIfPresent(Bool.self, forKey: .removed) ?? false
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(ingredientId, forKey: .ingredientId)
        try c.encodeIfPresent(text, forKey: .text)
        try c.encode(recipeIds, forKey: .recipeIds)
        try c.encode(changed, forKey: .changed)
        if removed { try c.encode(true, forKey: .removed) }
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated struct ShoppingFile: Codable, Sendable, Equatable {
    var version: Int
    var items: [ShoppingItem]
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case version, items }
    private static let known: Set<String> = ["version", "items"]

    init(version: Int = 1, items: [ShoppingItem] = [], extra: JSONObject = [:]) {
        self.version = version; self.items = items; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        items = try c.decodeIfPresent([ShoppingItem].self, forKey: .items) ?? []
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(items, forKey: .items)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}
