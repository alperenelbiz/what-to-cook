import Foundation

nonisolated enum RecipeType: String, CaseIterable, Codable, Sendable {
    case soup, main, starter, salad, dessert, breakfast, other

    var title: String {
        switch self {
        case .soup: "Çorba"
        case .main: "Ana yemek"
        case .starter: "Ara sıcak"
        case .salad: "Salata"
        case .dessert: "Tatlı"
        case .breakfast: "Kahvaltı"
        case .other: "Diğer"
        }
    }
}

nonisolated struct Nutrition: Codable, Sendable, Equatable {
    var kcal: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case kcal, protein, carbs, fat }
    private static let known: Set<String> = ["kcal", "protein", "carbs", "fat"]

    init(kcal: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil,
         extra: JSONObject = [:]) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kcal = try c.decodeIfPresent(Double.self, forKey: .kcal)
        protein = try c.decodeIfPresent(Double.self, forKey: .protein)
        carbs = try c.decodeIfPresent(Double.self, forKey: .carbs)
        fat = try c.decodeIfPresent(Double.self, forKey: .fat)
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(kcal, forKey: .kcal)
        try c.encodeIfPresent(protein, forKey: .protein)
        try c.encodeIfPresent(carbs, forKey: .carbs)
        try c.encodeIfPresent(fat, forKey: .fat)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated struct RecipeSource: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable { case book, url }
    var kind: Kind
    var text: String
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case kind, text }
    private static let known: Set<String> = ["kind", "text"]

    init(kind: Kind, text: String, extra: JSONObject = [:]) {
        self.kind = kind; self.text = text; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        text = try c.decode(String.self, forKey: .text)
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(text, forKey: .text)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated struct IngredientLine: Codable, Sendable, Equatable {
    var text: String
    var ingredientId: String?
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case text, ingredientId }
    private static let known: Set<String> = ["text", "ingredientId"]

    init(text: String, ingredientId: String? = nil, extra: JSONObject = [:]) {
        self.text = text; self.ingredientId = ingredientId; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        ingredientId = try c.decodeIfPresent(String.self, forKey: .ingredientId)
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(ingredientId, forKey: .ingredientId)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated struct Recipe: Codable, Sendable, Identifiable, Equatable {
    var id: String
    var name: String
    var type: RecipeType
    var servings: Int?
    var minutes: Int?
    var nutrition: Nutrition?
    var image: String?
    var lines: [IngredientLine]
    var steps: [String]
    var source: RecipeSource?
    var note: String?
    var created: Date
    var updated: Date
    var extra: JSONObject

    /// Written on every save; the file layer checks the version of the file it read.
    static let fileVersion = 1

    private enum CodingKeys: String, CodingKey {
        case version, id, name, type, servings, minutes, nutrition, image
        case lines, steps, source, note, created, updated
    }
    private static let known: Set<String> = [
        "version", "id", "name", "type", "servings", "minutes", "nutrition", "image",
        "lines", "steps", "source", "note", "created", "updated",
    ]

    init(id: String, name: String, type: RecipeType, servings: Int? = nil, minutes: Int? = nil,
         nutrition: Nutrition? = nil, image: String? = nil, lines: [IngredientLine] = [],
         steps: [String] = [], source: RecipeSource? = nil, note: String? = nil,
         created: Date, updated: Date, extra: JSONObject = [:]) {
        self.id = id; self.name = name; self.type = type; self.servings = servings
        self.minutes = minutes; self.nutrition = nutrition; self.image = image
        self.lines = lines; self.steps = steps; self.source = source; self.note = note
        self.created = created; self.updated = updated; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        type = try c.decode(RecipeType.self, forKey: .type)
        servings = try c.decodeIfPresent(Int.self, forKey: .servings)
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
        nutrition = try c.decodeIfPresent(Nutrition.self, forKey: .nutrition)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        lines = try c.decodeIfPresent([IngredientLine].self, forKey: .lines) ?? []
        steps = try c.decodeIfPresent([String].self, forKey: .steps) ?? []
        source = try c.decodeIfPresent(RecipeSource.self, forKey: .source)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        created = try c.decode(Date.self, forKey: .created)
        updated = try c.decode(Date.self, forKey: .updated)
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.fileVersion, forKey: .version)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(servings, forKey: .servings)
        try c.encodeIfPresent(minutes, forKey: .minutes)
        try c.encodeIfPresent(nutrition, forKey: .nutrition)
        try c.encodeIfPresent(image, forKey: .image)
        try c.encode(lines, forKey: .lines)
        try c.encode(steps, forKey: .steps)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encode(created, forKey: .created)
        try c.encode(updated, forKey: .updated)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}
