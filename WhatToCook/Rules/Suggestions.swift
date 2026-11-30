import Foundation

nonisolated struct Suggestion: Equatable, Sendable {
    let ingredient: Ingredient
    let inPantry: Bool
}

nonisolated enum Suggestions {
    private static let minLetters = 3

    /// Live ingredients whose name words match the words of a recipe line, best first.
    static func forLine(_ text: String, ingredients: [Ingredient], pantry: [String: PantryEntry],
                        limit: Int = 5) -> [Suggestion] {
        let textWords = TurkishText.words(text).filter { $0.count >= minLetters }
        guard !textWords.isEmpty, limit > 0 else { return [] }

        var scored: [(ingredient: Ingredient, words: Int, length: Int)] = []
        for ingredient in ingredients where !ingredient.deleted {
            var words = 0, length = 0
            for nameWord in TurkishText.words(ingredient.name) where nameWord.count >= minLetters {
                let best = textWords.compactMap { w -> Int? in
                    (nameWord.hasPrefix(w) || w.hasPrefix(nameWord)) ? min(w.count, nameWord.count) : nil
                }.max()
                if let best { words += 1; length += best }
            }
            if words > 0 { scored.append((ingredient, words, length)) }
        }
        scored.sort {
            if $0.words != $1.words { return $0.words > $1.words }
            if $0.length != $1.length { return $0.length > $1.length }
            return TurkishText.compare($0.ingredient.name, $1.ingredient.name) == .orderedAscending
        }
        return scored.prefix(limit).map {
            Suggestion(ingredient: $0.ingredient, inPantry: pantry[$0.ingredient.id]?.present ?? false)
        }
    }

    /// Prefill for a new ingredient: the last word with 3+ letters, capitalised with tr_TR.
    static func newName(from text: String) -> String {
        let words = TurkishText.words(text)
        let pick = words.last(where: { $0.count >= minLetters }) ?? TurkishText.fold(text)
        guard let first = pick.first else { return "" }
        return String(first).uppercased(with: TurkishText.locale) + pick.dropFirst()
    }
}
