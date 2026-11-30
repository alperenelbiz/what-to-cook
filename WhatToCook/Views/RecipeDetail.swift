import SwiftUI
import QuickLook

/// The recipe page, layout A (2026-11-30): a side column with the photo, title, nutrition label and
/// the ingredient checklist; the steps are the main read beside it, in the cookbook serif (New York).
/// The one bold element is the nutrition label, drawn like the one on food packaging.
struct RecipeDetail: View {
    let recipe: Recipe
    let model: AppModel
    @Environment(\.openURL) private var openURL
    /// The photo shown whole in Quick Look (zoom, full screen) after a click on the cropped one.
    @State private var fullPhoto: URL?
    // Fixed sizes scale with Dynamic Type on iPhone; on the Mac they stay at these base values.
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 26
    @ScaledMetric(relativeTo: .subheadline) private var factsSize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .footnote) private var groupSize: CGFloat = 13
    @ScaledMetric(relativeTo: .footnote) private var lineSize: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 9
    @ScaledMetric(relativeTo: .title2) private var stepsTitleSize: CGFloat = 22
    @ScaledMetric(relativeTo: .headline) private var noteTitleSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var noteSize: CGFloat = 15
    @ScaledMetric(relativeTo: .caption) private var sourceSize: CGFloat = 12
    #if os(iOS)
    private let buttonHeight: CGFloat = 52
    #else
    private let buttonHeight: CGFloat = 0
    #endif

    private var groups: LineGroups {
        Readiness.lineGroups(recipe, ingredients: model.ingredients, pantry: model.pantry)
    }
    private var readiness: RecipeReadiness {
        Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry)
    }

    static let sideWidth: CGFloat = 340
    /// Below this pane width the side column goes on top of the steps.
    static let twoColumnWidth: CGFloat = 820

    var body: some View {
        page
            .quickLookPreview($fullPhoto)
    }

    #if os(iOS)
    /// iPhone: always the stacked column with 16 pt side margins; the shopping button floats above the tab bar.
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                side
                main
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { floatingButton }
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The primary button: full width, 52 pt, above the tab bar (it stays out of the scrolled content).
    @ViewBuilder private var floatingButton: some View {
        let state = ShoppingRules.button(missing: readiness.missing, items: model.shopping, recipeId: recipe.id)
        let reason = model.readOnly[FolderLayout.shoppingName]
        if state != .hidden {
            VStack(spacing: 6) {
                missingButton(state, reason: reason)
                if let reason {
                    Text("Değişiklik yapılamadı: \(reason)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
    }
    #else
    private var page: some View {
        GeometryReader { proxy in
            ScrollView {
                if proxy.size.width >= Self.twoColumnWidth {
                    HStack(alignment: .top, spacing: 0) {
                        side
                            .frame(width: Self.sideWidth)
                            .padding(20)
                            .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .padding(.leading, 20)
                            .padding(.vertical, 20)
                        main
                            .frame(maxWidth: 760, alignment: .leading)
                            .padding(.horizontal, 40)
                            .padding(.vertical, 32)
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 28) {
                        side.frame(maxWidth: 560, alignment: .leading)
                        main
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
    #endif

    // MARK: Side column

    private var side: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let image = recipe.image { photo(model.imageURL(image)) }
            VStack(alignment: .leading, spacing: 8) {
                Text(recipe.name)
                    .font(.system(size: titleSize, weight: .bold, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                facts
            }
            if let label = NutritionLabel(recipe.nutrition) { label }
            ingredients
            #if os(macOS)
            missingButton
            #endif
        }
    }

    #if os(macOS)
    @ScaledMetric(relativeTo: .caption) private var reasonSize: CGFloat = 12

    /// Under the checklist: adds the recipe's unlisted missing ingredients to the shopping list.
    @ViewBuilder private var missingButton: some View {
        let state = ShoppingRules.button(missing: readiness.missing, items: model.shopping, recipeId: recipe.id)
        let reason = model.readOnly[FolderLayout.shoppingName]
        if state != .hidden {
            VStack(alignment: .leading, spacing: 6) {
                missingButton(state, reason: reason)
                if let reason {
                    Text("Değişiklik yapılamadı: \(reason)").font(.system(size: reasonSize)).foregroundStyle(.secondary)
                }
            }
        }
    }
    #endif

    @ViewBuilder private func missingButton(_ state: MissingButton, reason: String?) -> some View {
        switch state {
        case .hidden:
            EmptyView()
        case .add(let n):
            Button {
                Task { await model.addMissing(of: recipe.id) }
            } label: {
                Label("\(n) eksiği listeye ekle", systemImage: "cart.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: buttonHeight)
            }
            .buttonStyle(.glassProminent)
            .tint(Palette.pulbiberFill)
            .controlSize(.large)
            .disabled(reason != nil)
        case .onList:
            Button {} label: {
                Label("Listede", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: buttonHeight)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(true)
        }
    }

    private func photo(_ url: URL) -> some View {
        Button {
            if FileManager.default.fileExists(atPath: url.path) { fullPhoto = url }
        } label: {
            Color.clear
                .frame(maxWidth: .infinity)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay { RecipePhoto(url: url, maxPixels: 1200, version: model.imageVersion(recipe.id)) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Fotoğrafın tamamını göster")
        .accessibilityLabel("Fotoğrafın tamamını göster")
        .accessibilityIdentifier("recipe-photo")
    }

    private var facts: some View {
        let items: [(String, String)] = [
            (recipe.type.symbol, recipe.type.title),
            recipe.servings.map { ("person.2", "\($0) kişilik") },
            recipe.minutes.map { ("clock", "\($0) dk") },
        ].compactMap { $0 }
        let row = HStack(spacing: 14) {
            ForEach(items, id: \.0) { symbol, text in
                Label(text, systemImage: symbol).lineLimit(1).fixedSize()
            }
        }
        #if os(iOS)
        // At large text or with a long type the row does not fit: stack the facts instead of cutting them.
        return ViewThatFits(in: .horizontal) {
            row
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items, id: \.0) { symbol, text in Label(text, systemImage: symbol) }
            }
        }
        .font(.system(size: factsSize))
        .foregroundStyle(.secondary)
        #else
        return row
            .font(.system(size: factsSize))
            .foregroundStyle(.secondary)
        #endif
    }

    /// A tight checklist: missing first (sumak ring), then at home (zeytin dot, quieter), then unlinked lines.
    @ViewBuilder private var ingredients: some View {
        let g = groups
        let have = readiness.dots.filter(\.present).count
        VStack(alignment: .leading, spacing: 14) {
            if !g.missing.isEmpty {
                checklist("Eksik", count: readiness.missing.count, tint: Palette.sumak, mark: .ring, lines: g.missing)
            }
            if !g.have.isEmpty {
                checklist("Evde var", count: have, tint: Palette.zeytin, mark: .dot, lines: g.have)
            }
            if !g.unlinked.isEmpty {
                checklist("Bağlı değil", count: g.unlinked.count, tint: .secondary, mark: .link, lines: g.unlinked)
            }
        }
    }

    private enum Mark { case ring, dot, link }

    private func checklist(_ title: String, count: Int, tint: Color, mark: Mark, lines: [IngredientLine]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: groupSize, weight: .semibold)).foregroundStyle(tint)
                Spacer()
                Text("\(count)").font(.system(size: groupSize, weight: .medium)).monospacedDigit().foregroundStyle(.tertiary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title) · \(count)")
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    markView(mark, tint: tint)
                    Text(line.text)
                        .font(.system(size: lineSize))
                        .foregroundStyle(mark == .ring ? Color.primary : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder private func markView(_ mark: Mark, tint: Color) -> some View {
        switch mark {
        case .ring: Circle().strokeBorder(tint, lineWidth: 1.6).frame(width: markSize, height: markSize)
        case .dot: Circle().fill(tint).frame(width: markSize, height: markSize)
        case .link: Image(systemName: "link").font(.system(size: markSize * 10 / 9)).foregroundStyle(.secondary).frame(width: markSize)
        }
    }

    // MARK: Main column: steps, note, source

    private var main: some View {
        VStack(alignment: .leading, spacing: 26) {
            if !recipe.steps.isEmpty {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Yapılışı").font(.system(size: stepsTitleSize, weight: .bold, design: .serif))
                    ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                        StepView(number: index + 1, text: step)
                    }
                }
            }
            if let note = recipe.note, !note.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Divider().padding(.bottom, 8)
                    Text("Not").font(.system(size: noteTitleSize, weight: .bold, design: .serif))
                    Text(note)
                        .font(.system(size: noteSize, design: .serif).italic())
                        .lineSpacing(4)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let source = recipe.source, !source.text.isEmpty {
                HStack(spacing: 4) {
                    Text("Kaynak:")
                    if source.kind == .url, let url = URL(string: source.text), url.scheme?.hasPrefix("http") == true {
                        Button(source.text) { openURL(url) }.buttonStyle(.plain).foregroundStyle(Palette.pulbiber)
                    } else {
                        Text(source.text)
                    }
                }
                .font(.system(size: sourceSize))
                .foregroundStyle(.tertiary)
            }
        }
    }
}

/// One step: a large serif number, a bold lead (the text before the first ":" when it is short), the rest.
private struct StepView: View {
    let number: Int
    let text: String
    @ScaledMetric(relativeTo: .title) private var numberSize: CGFloat = 28
    @ScaledMetric(relativeTo: .title) private var numberWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .headline) private var leadSize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 16

    private var parts: (lead: String?, body: String) {
        if let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 40 {
            let lead = String(text[..<colon]).trimmingCharacters(in: .whitespaces)
            let body = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !lead.isEmpty, !body.isEmpty { return (lead, body) }
        }
        return (nil, text)
    }

    var body: some View {
        let p = parts
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)")
                .font(.system(size: numberSize, weight: .bold, design: .serif))
                .monospacedDigit()
                .foregroundStyle(Palette.pulbiber)
                .frame(width: numberWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                if let lead = p.lead {
                    Text(lead).font(.system(size: leadSize, weight: .bold, design: .serif))
                }
                Text(p.body)
                    .font(.system(size: bodySize, design: .serif))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Nutrition per serving as a calm card (2026-11-30, "Sade kart"): no outline, a light fill, four cells
/// in a fixed order separated by thin lines; kcal larger and in pul biber, the unit beside each number.
/// Nil when the recipe has no nutrition.
struct NutritionLabel: View {
    struct Cell { let value: String; let unit: String?; let name: String }
    let cells: [Cell]
    @ScaledMetric(relativeTo: .caption) private var captionSize: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var kcalSize: CGFloat = 24
    @ScaledMetric(relativeTo: .title3) private var valueSize: CGFloat = 21
    @ScaledMetric(relativeTo: .caption) private var cellNameSize: CGFloat = 11.5

    init?(_ nutrition: Nutrition?) {
        guard let n = nutrition else { return nil }
        guard [n.kcal, n.protein, n.carbs, n.fat].contains(where: { $0 != nil }) else { return nil }
        let text = { (value: Double?) in value.flatMap(NumberText.whole) ?? "–" }
        cells = [
            Cell(value: text(n.kcal), unit: nil, name: "kcal"),
            Cell(value: text(n.protein), unit: "g", name: "protein"),
            Cell(value: text(n.carbs), unit: "g", name: "karb."),
            Cell(value: text(n.fat), unit: "g", name: "yağ"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Besin değeri")
                Spacer()
                Text("1 porsiyon")
            }
            .font(.system(size: captionSize))
            .foregroundStyle(.secondary)
            HStack(spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                    if index > 0 {
                        Rectangle().fill(.separator).frame(width: 1).padding(.trailing, 12)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(cell.value)
                                .font(.system(size: index == 0 ? kcalSize : valueSize, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(index == 0 ? Palette.pulbiber : Color.primary)
                            if let unit = cell.unit {
                                Text(unit).font(.system(size: captionSize, weight: .semibold)).foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        Text(cell.name).font(.system(size: cellNameSize)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Besin değeri, 1 porsiyon: " + cells.map { "\($0.value) \($0.unit ?? "") \($0.name)" }.joined(separator: ", "))
    }
}
