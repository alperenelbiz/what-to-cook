import SwiftUI

/// The right pane when no recipe is selected: "what should I cook today?" at a glance (2026-11-30).
/// Three counts, a nudge to fill the pantry while it is empty, and the recipes closest to cookable as photo cards.
struct TodayView: View {
    let model: AppModel
    let type: RecipeType?
    let openRecipe: (String) -> Void
    let openPantry: () -> Void

    /// How many recipes the "closest" row shows.
    static let closestCount = 3

    private var recipes: [Recipe] {
        model.recipes.values.filter { type == nil || $0.type == type }
    }

    private var readiness: [(recipe: Recipe, readiness: RecipeReadiness)] {
        recipes
            .map { ($0, Readiness.of($0, ingredients: model.ingredients, pantry: model.pantry)) }
            .sorted {
                if $0.1.missing.count != $1.1.missing.count { return $0.1.missing.count < $1.1.missing.count }
                return TurkishText.compare($0.0.name, $1.0.name) == .orderedAscending
            }
    }

    private var liveIngredients: [Ingredient] { model.ingredients.values.filter { !$0.deleted } }
    private var presentCount: Int { liveIngredients.filter { model.pantry[$0.id]?.present == true }.count }

    var body: some View {
        let all = readiness
        let ready = all.filter { $0.readiness.section == .ready }.count
        let few = all.filter { $0.readiness.section == .fewMissing }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Bugün ne pişirsem?").font(.largeTitle.bold())

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                    CountTile(value: "\(ready)", label: "Hemen yapabilirsin", tint: Palette.zeytin)
                    CountTile(value: "\(few)", label: "Biraz eksik", tint: Palette.pulbiber)
                    CountTile(value: "\(presentCount)/\(liveIngredients.count)", label: "Kilerde var", tint: .secondary)
                }

                if presentCount == 0 && !liveIngredients.isEmpty {
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: "basket").font(.system(size: 22)).foregroundStyle(Palette.pulbiber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kiler boş").font(.system(size: 15, weight: .semibold))
                            Text("Evde olanları işaretle, hangi tarifi hemen yapabileceğini gör.")
                                .font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Button("Kileri doldur", action: openPantry)
                            .buttonStyle(.glassProminent)
                            .accessibilityIdentifier("today-fill-pantry")
                    }
                    .padding(16)
                    .background(Palette.pulbiberWash, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if all.isEmpty {
                    Text("Henüz tarif yok. Sağ üstteki \"Yeni tarif\" ile ekle ya da Claude Code'a bir tarif ver.")
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("En yakın tarifler").font(.title3.bold())
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 16)],
                                  alignment: .leading, spacing: 16) {
                            ForEach(all.prefix(Self.closestCount), id: \.recipe.id) { item in
                                Button { openRecipe(item.recipe.id) } label: {
                                    RecipeCard(recipe: item.recipe, readiness: item.readiness, model: model)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("today-card")
                            }
                        }
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One count of the Today pane: a large number and its label.
private struct CountTile: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 28, weight: .bold)).monospacedDigit().foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 13)).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A recipe as a photo card: photo, name, meta and how far from cookable it is.
private struct RecipeCard: View {
    let recipe: Recipe
    let readiness: RecipeReadiness
    let model: AppModel

    private var status: (String, Color) {
        let count = readiness.missing.count
        return count == 0 ? ("Hemen yapabilirsin", Palette.zeytin) : ("\(count) eksik", Palette.sumak)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .aspectRatio(16 / 11, contentMode: .fit)
                .overlay {
                    RecipePhoto(url: recipe.image.map { model.imageURL($0) }, placeholder: recipe.type.symbol,
                                maxPixels: 640, version: model.imageVersion(recipe.id))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(recipe.type.title)
                    if let kcal = recipe.nutrition?.kcal, let text = NumberText.whole(kcal) { Text("· \(text) kcal") }
                }
                .font(.system(size: 13)).foregroundStyle(.secondary)
                Text(status.0).font(.system(size: 13, weight: .medium)).foregroundStyle(status.1)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
