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
                ingredientColumns
                // Steps, note and source read as text: a comfortable line length, not the whole pane.
                VStack(alignment: .leading, spacing: 20) { stepsAndMore }
                    .frame(maxWidth: 760, alignment: .leading)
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

    /// Nutrition per serving as pills: kcal leads (pul biber wash), the three macros follow.
    @ViewBuilder private var nutrition: some View {
        if let n = recipe.nutrition, n.kcal != nil || n.protein != nil || n.carbs != nil || n.fat != nil {
            let pills: [NutritionPill] = [
                n.kcal.flatMap(NumberText.whole).map { NutritionPill(value: $0, unit: "kcal", label: nil, lead: true) },
                n.protein.flatMap(NumberText.whole).map { NutritionPill(value: $0, unit: "g", label: "protein", lead: false) },
                n.carbs.flatMap(NumberText.whole).map { NutritionPill(value: $0, unit: "g", label: "karbonhidrat", lead: false) },
                n.fat.flatMap(NumberText.whole).map { NutritionPill(value: $0, unit: "g", label: "yağ", lead: false) },
            ].compactMap { $0 }
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 10) { ForEach(pills) { $0 } }
                Text("Porsiyon başına").font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Ingredients

    /// Eksik and Evde var side by side (2026-11-30); one under the other when the pane is narrow.
    /// Lines with no linked ingredient follow below, quieter.
    @ViewBuilder private var ingredientColumns: some View {
        let g = groups
        let have = Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry)
            .dots.filter(\.present).count
        let missing = group("Eksik · \(missingCount)", symbol: "circle.dashed", tint: Palette.sumak,
                            lines: g.missing, empty: "Eksik yok, hepsi evde.")
        let home = group("Evde var · \(have)", symbol: "checkmark.circle", tint: Palette.zeytin,
                         lines: g.have, empty: "Henüz hiçbiri evde yok.")
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                missing.frame(minWidth: 260, maxWidth: .infinity, alignment: .topLeading)
                home.frame(minWidth: 260, maxWidth: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 20) { missing; home }
        }
        if !g.unlinked.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Bağlı değil · \(g.unlinked.count)", systemImage: "link")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(g.unlinked.map(\.text).joined(separator: " · "))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func group(_ title: String, symbol: String, tint: Color, lines: [IngredientLine],
                       empty: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Text(empty).foregroundStyle(.secondary).padding(14)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if index > 0 { Divider().padding(.leading, 40) }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol).foregroundStyle(tint)
                        Text(line.text).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 1))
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

/// One nutrition value as a capsule: the number large, its unit and name small. The kcal pill leads in pul biber.
private struct NutritionPill: View, Identifiable {
    let value: String
    let unit: String
    let label: String?
    let lead: Bool
    var id: String { label ?? unit }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(.system(size: lead ? 22 : 17, weight: .bold)).monospacedDigit()
                .foregroundStyle(lead ? Palette.pulbiber : Color.primary)
            Text(unit).font(.system(size: 13, weight: .semibold)).foregroundStyle(lead ? Palette.pulbiber : Color.secondary)
            if let label {
                Text(label).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 16)
        .padding(.vertical, lead ? 10 : 9)
        .background(lead ? AnyShapeStyle(Palette.pulbiberWash) : AnyShapeStyle(.fill.tertiary), in: Capsule())
        .overlay(Capsule().strokeBorder(lead ? Palette.pulbiber.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1))
    }
}
