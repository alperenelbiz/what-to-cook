import SwiftUI

/// One row of the recipe list: thumbnail, name, meta line, trace and the "Eksik: …" line.
struct RecipeRow: View {
    let recipe: Recipe
    let readiness: RecipeReadiness
    let imageURL: URL?
    var imageVersion = 0
    @ScaledMetric(relativeTo: .headline) private var nameSize: CGFloat = 15
    @ScaledMetric(relativeTo: .subheadline) private var metaSize: CGFloat = 13
    @ScaledMetric(relativeTo: .footnote) private var missingSize: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var thumb: CGFloat = 64

    private var meta: String {
        var parts = [recipe.type.title]
        if let minutes = recipe.minutes { parts.append("\(minutes) dk") }
        if let kcal = recipe.nutrition?.kcal, let text = NumberText.whole(kcal) { parts.append("\(text) kcal") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            RecipePhoto(url: imageURL, placeholder: recipe.type.symbol, maxPixels: 192, version: imageVersion)
                .frame(width: thumb, height: thumb)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.name).font(.system(size: nameSize, weight: .semibold)).lineLimit(2)
                Text(meta).font(.system(size: metaSize)).foregroundStyle(.secondary)
                if !readiness.dots.isEmpty { IngredientTrace(dots: readiness.dots) }
                if let missing = MissingLine.text(readiness.missing.map(\.name)) {
                    Text(missing)
                        .font(.system(size: missingSize))
                        .foregroundStyle(Palette.sumak)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// The row's short "Eksik: …" line: the first names, then how many more.
nonisolated enum MissingLine {
    static let shown = 4

    static func text(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let first = names.prefix(shown).map { TurkishText.fold($0) }.joined(separator: ", ")
        let rest = names.count - shown
        return rest > 0 ? "Eksik: \(first) +\(rest) daha" : "Eksik: \(first)"
    }
}
