import SwiftUI

/// The recipe page: photo, facts, nutrition, ingredient groups and steps (DESIGN.md, Mac detail).
struct RecipeDetail: View {
    let recipe: Recipe
    let model: AppModel
    @Environment(\.openURL) private var openURL

    private var missingLines: [IngredientLine] { lines { !$0.present } }
    private var haveLines: [IngredientLine] { lines { $0.present } }
    private var unlinkedLines: [IngredientLine] {
        recipe.lines.filter { line in
            guard let id = line.ingredientId, let ingredient = model.ingredients[id] else { return true }
            return ingredient.deleted
        }
    }

    private func lines(_ keep: (PantryEntry) -> Bool) -> [IngredientLine] {
        recipe.lines.filter { line in
            guard let id = line.ingredientId, let ingredient = model.ingredients[id], !ingredient.deleted else { return false }
            return keep(model.pantry[id] ?? PantryEntry(present: false, changed: .distantPast))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let image = recipe.image {
                    RecipePhoto(url: model.imageURL(image), maxPixels: 1600)
                        .frame(maxWidth: .infinity)
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)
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
    }

    // MARK: Facts

    @ViewBuilder private var facts: some View {
        let items: [(String, String)] = [
            ("fork.knife", recipe.type.title),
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
                Text("\(Int(kcal.rounded()))").font(.title2.bold()).monospacedDigit()
                Text("kcal").font(.subheadline).foregroundStyle(.secondary)
                Text("porsiyon başına").font(.subheadline).foregroundStyle(.secondary)
                let macros = [("protein", n.protein), ("karbonhidrat", n.carbs), ("yağ", n.fat)]
                    .compactMap { name, value in value.map { "\(name) \(Int($0.rounded())) g" } }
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
        if !missingLines.isEmpty {
            group("Eksik · \(missingLines.count)", symbol: "circle.dashed", tint: Palette.sumak, lines: missingLines)
        }
        if !haveLines.isEmpty {
            group("Evde var · \(haveLines.count)", symbol: "checkmark.circle", tint: Palette.zeytin, lines: haveLines)
        }
        if !unlinkedLines.isEmpty {
            group("Bağlı değil · \(unlinkedLines.count)", symbol: "link", tint: .secondary, lines: unlinkedLines)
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
