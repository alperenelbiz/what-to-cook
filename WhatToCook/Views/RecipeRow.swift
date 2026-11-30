import SwiftUI

/// One row of the recipe list: thumbnail, name, meta line, trace and the "Eksik: …" line.
struct RecipeRow: View {
    let recipe: Recipe
    let readiness: RecipeReadiness
    let imageURL: URL?
    var imageVersion = 0

    private var meta: String {
        var parts = [recipe.type.title]
        if let minutes = recipe.minutes { parts.append("\(minutes) dk") }
        if let kcal = recipe.nutrition?.kcal, let text = NumberText.whole(kcal) { parts.append("\(text) kcal") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            RecipePhoto(url: imageURL, placeholder: recipe.type.symbol, maxPixels: 132, version: imageVersion)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator, lineWidth: 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name).font(.headline)
                Text(meta).font(.subheadline).foregroundStyle(.secondary)
                if !readiness.dots.isEmpty { IngredientTrace(dots: readiness.dots) }
                if !readiness.missing.isEmpty {
                    Text("Eksik: " + readiness.missing.map { TurkishText.fold($0.name) }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(Palette.sumak)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
