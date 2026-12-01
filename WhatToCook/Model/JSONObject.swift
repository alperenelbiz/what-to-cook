import Foundation

/// One JSON value of any kind. Used to carry keys this build does not know.
nonisolated enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

/// Keys a type does not know, kept as they were read and written back unchanged.
typealias JSONObject = [String: JSONValue]

/// A coding key made from any string, for reading and writing unknown keys.
nonisolated struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Decoder {
    /// Every key of the current object that is not in `known`.
    nonisolated func decodeExtra(excluding known: Set<String>) throws -> JSONObject {
        let c = try container(keyedBy: AnyCodingKey.self)
        var extra = JSONObject()
        for key in c.allKeys where !known.contains(key.stringValue) {
            extra[key.stringValue] = try c.decode(JSONValue.self, forKey: key)
        }
        return extra
    }
}

extension Encoder {
    /// Writes `extra` into the current object; a key in `known` is never overwritten.
    nonisolated func encodeExtra(_ extra: JSONObject, excluding known: Set<String>) throws {
        var c = container(keyedBy: AnyCodingKey.self)
        for (key, value) in extra where !known.contains(key) {
            try c.encode(value, forKey: AnyCodingKey(key))
        }
    }
}

/// The one JSON configuration of the app: ISO 8601 UTC dates, stable key order.
nonisolated enum ModelCoding {
    /// One shared formatter per form: making one costs about as much as decoding a whole recipe, and
    /// `ISO8601DateFormatter` is thread-safe (Apple's documentation), though not marked `Sendable`. Neither is changed
    /// after it is made.
    private nonisolated(unsafe) static let fractionalFormatter = makeFormatter(fractional: true)
    private nonisolated(unsafe) static let plainFormatter = makeFormatter(fractional: false)

    private static func makeFormatter(fractional: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return f
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = fractionalFormatter.date(from: text) ?? plainFormatter.date(from: text) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "Not an ISO 8601 date: \(text)"))
        }
        return d
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .prettyPrinted]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(fractionalFormatter.string(from: date))
        }
        return e
    }
}
