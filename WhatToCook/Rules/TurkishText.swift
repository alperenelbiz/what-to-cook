import Foundation

nonisolated enum TurkishText {
    static let locale = Locale(identifier: "tr_TR")

    /// Lowercased with Turkish rules (I -> ı, İ -> i), diacritics kept, whitespace collapsed and trimmed.
    static func fold(_ s: String) -> String {
        words(s).joined(separator: " ")
    }

    static func words(_ s: String) -> [String] {
        s.lowercased(with: locale)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [.caseInsensitive], range: a.startIndex..<a.endIndex, locale: locale)
    }
}
