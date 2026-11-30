import SwiftUI
import QuickLook

/// The recipe page: photo, facts, nutrition, ingredient groups and steps (DESIGN.md, Mac detail).
struct RecipeDetail: View {
    let recipe: Recipe
    let model: AppModel
    @Environment(\.openURL) private var openURL
    /// The photo shown whole in Quick Look (zoom, full screen) after a click on the cropped one.
    @State private var fullPhoto: URL?

    private var groups: LineGroups {
        Readiness.lineGroups(recipe, ingredients: model.ingredients, pantry: model.pantry)
    }
    /// Distinct missing ingredients: the same count and names as the row's "Eksik:" line.
    private var missingCount: Int {
        Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry).missing.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let image = recipe.image {
                    let url = model.imageURL(image)
                    Button {
                        if FileManager.default.fileExists(atPath: url.path) { fullPhoto = url }
                    } label: {
                        RecipePhoto(url: url, maxPixels: 1600, version: model.imageVersion(recipe.id))
                            .frame(maxWidth: .infinity)
                            .frame(height: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Fotoğrafın tamamını göster")
                    .accessibilityLabel("Fotoğrafın tamamını göster")
                    .accessibilityIdentifier("recipe-photo")
                }
                Text(recipe.name).font(.largeTitle.bold())
                facts
                nutrition
                // Two equal columns when the pane is wide enough, one under the other when it is not.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        VStack(alignment: .leading, spacing: 20) { ingredientGroups }
                            .frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 20) { stepsAndMore }
                            .frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 20) { ingredientGroups }
                        VStack(alignment: .leading, spacing: 20) { stepsAndMore }
                    }
                }
            }
            .padding(32)
        }
        .quickLookPreview($fullPhoto)
    }

    // MARK: Facts

    @ViewBuilder private var facts: some View {
        let items: [(String, String)] = [
            (recipe.type.symbol, recipe.type.title),
            recipe.servings.map { ("person.2", "\($0) kişilik") },
            recipe.minutes.map { ("clock", "\($0) dk") },
        ].compactMap { $0 }
        HStack(spacing: 18) {
            ForEach(items, id: \.0) { symbol, text in
                Label(text, systemImage: symbol).monospacedDigit().lineLimit(1).fixedSize()
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var nutrition: some View {
        if let n = recipe.nutrition, let kcal = n.kcal {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(NumberText.whole(kcal) ?? "–").font(.title2.bold()).monospacedDigit()
                Text("kcal").font(.subheadline).foregroundStyle(.secondary)
                Text("porsiyon başına").font(.subheadline).foregroundStyle(.secondary)
                let macros = [("protein", n.protein), ("karbonhidrat", n.carbs), ("yağ", n.fat)]
                    .compactMap { name, value in value.flatMap(NumberText.whole).map { "\(name) \($0) g" } }
                if !macros.isEmpty {
                    Text("· " + macros.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Ingredients

    @ViewBuilder private var ingredientGroups: some View {
        let g = groups
        let have = Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry)
            .dots.filter(\.present).count
        if !g.missing.isEmpty {
            group("Eksik · \(missingCount)", symbol: "circle.dashed", tint: Palette.sumak, lines: g.missing)
        }
        if !g.have.isEmpty {
            group("Evde var · \(have)", symbol: "checkmark.circle", tint: Palette.zeytin, lines: g.have)
        }
        if !g.unlinked.isEmpty {
            group("Bağlı değil · \(g.unlinked.count)", symbol: "link", tint: .secondary, lines: g.unlinked)
        }
    }

    private func group(_ title: String, symbol: String, tint: some ShapeStyle, lines: [IngredientLine]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { Divider() }
                    Label { Text(line.text) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: Steps, note, source

    @ViewBuilder private var stepsAndMore: some View {
        if !recipe.steps.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Yapılışı").font(.headline)
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.footnote.weight(.semibold)).monospacedDigit()
                            .frame(width: 24, height: 24)
                            .background(.fill.tertiary, in: Circle())
                        Text(step)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        if let note = recipe.note, !note.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Not").font(.headline)
                Text(note).foregroundStyle(.secondary)
            }
        }
        if let source = recipe.source, !source.text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Kaynak").font(.headline)
                if source.kind == .url, let url = URL(string: source.text), url.scheme?.hasPrefix("http") == true {
                    Button(source.text) { openURL(url) }.buttonStyle(.plain).foregroundStyle(Palette.pulbiber)
                } else {
                    Text(source.text).foregroundStyle(.secondary)
                }
            }
        }
    }
}
