import SwiftUI

/// One row of the recipe list: thumbnail, name, meta line, trace and the "Eksik: …" line.
struct RecipeRow: View {
    let recipe: Recipe
    let readiness: RecipeReadiness
    let imageURL: URL?

    private var meta: String {
        var parts = [recipe.type.title]
        if let minutes = recipe.minutes { parts.append("\(minutes) dk") }
        if let kcal = recipe.nutrition?.kcal { parts.append("\(Int(kcal.rounded())) kcal") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            RecipePhoto(url: imageURL, maxPixels: 132)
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
