import Foundation

nonisolated struct PantryEntry: Codable, Sendable, Equatable {
    var present: Bool
    var changed: Date
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case present, changed }
    private static let known: Set<String> = ["present", "changed"]

    init(present: Bool, changed: Date, extra: JSONObject = [:]) {
        self.present = present; self.changed = changed; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        present = try c.decode(Bool.self, forKey: .present)
        changed = try c.decode(Date.self, forKey: .changed)
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(present, forKey: .present)
        try c.encode(changed, forKey: .changed)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}

nonisolated struct PantryFile: Codable, Sendable, Equatable {
    var version: Int
    var items: [String: PantryEntry]
    var extra: JSONObject

    private enum CodingKeys: String, CodingKey { case version, items }
    private static let known: Set<String> = ["version", "items"]

    init(version: Int = 1, items: [String: PantryEntry] = [:], extra: JSONObject = [:]) {
        self.version = version; self.items = items; self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        items = try c.decodeIfPresent([String: PantryEntry].self, forKey: .items) ?? [:]
        extra = try decoder.decodeExtra(excluding: Self.known)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(items, forKey: .items)
        try encoder.encodeExtra(extra, excluding: Self.known)
    }
}
