#if os(iOS)
import SwiftUI

/// The pantry on iPhone (mockup iPhone screen 3): an inset grouped list, a section per category with its count, a stock
/// switch per ingredient tinted olive. A missing ingredient is in secondary and names the recipes that use it. Swipe
/// right edits (rename, category), swipe left deletes (refused while a recipe links the ingredient).
struct PhonePantryList: View {
    let model: AppModel
    let search: String
    @Binding var filter: PantryFilter
    @Binding var showsNewIngredient: Bool

    @State private var editing: Ingredient?

    private var live: [Ingredient] { model.ingredients.values.filter { !$0.deleted } }

    private func isPresent(_ ingredient: Ingredient) -> Bool { model.pantry[ingredient.id]?.present == true }

    private func groups(live: [Ingredient]) -> [(category: IngredientCategory, items: [Ingredient], have: Int, all: Int)] {
        let query = TurkishText.fold(search)
        let byCategory = Dictionary(grouping: live, by: \.category)
        return IngredientCategory.allCases.compactMap { category in
            let all = byCategory[category] ?? []
            let shown = all.filter { ingredient in
                switch filter {
                case .all: true
                case .have: isPresent(ingredient)
                case .missing: !isPresent(ingredient)
                }
            }.filter { query.isEmpty || TurkishText.fold($0.name).contains(query) }
            guard !shown.isEmpty else { return nil }
            let sorted = shown.sorted { TurkishText.compare($0.name, $1.name) == .orderedAscending }
            return (category, sorted, all.filter(isPresent).count, all.count)
        }
    }

    var body: some View {
        let live = live
        let groups = groups(live: live)
        Group {
            if live.isEmpty {
                ContentUnavailableView {
                    Label("Kilerde malzeme yok", systemImage: "basket")
                } actions: {
                    Button("Yeni malzeme") { showsNewIngredient = true }
                        .buttonStyle(.glassProminent).tint(Palette.pulbiberFill)
                }
            } else {
                List {
                    Section {
                        Picker("Filtre", selection: $filter) {
                            ForEach(PantryFilter.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                    ForEach(groups, id: \.category) { group in
                        Section {
                            ForEach(group.items) { ingredient in row(ingredient) }
                        } header: {
                            HStack {
                                Text(group.category.title)
                                Spacer()
                                Text("\(group.have) / \(group.all)").monospacedDigit()
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .overlay {
                    if groups.isEmpty {
                        if search.isEmpty {
                            ContentUnavailableView("Bu filtrede malzeme yok", systemImage: "basket")
                        } else {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { ingredient in
            IngredientEditor(title: "Malzemeyi düzenle", name: ingredient.name, category: ingredient.category) { name, category in
                await model.saveEdit(of: ingredient, name: name, category: category)
            }
        }
    }

    private func row(_ ingredient: Ingredient) -> some View {
        let present = isPresent(ingredient)
        let used = present ? [] : model.usage(of: ingredient.id)
        let line = PantryView.usageLine(used)
        return Toggle(isOn: Binding(get: { present },
                                    set: { value in Task { await model.setPresent(ingredient.id, value) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ingredient.name).foregroundStyle(present ? .primary : .secondary)
                if let line {
                    Text(line).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .tint(Palette.zeytin)
        .frame(minHeight: 44)
        .accessibilityIdentifier("pantry-\(ingredient.name)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Red but not `role: .destructive`: that role takes the row off the screen at once, and a refused delete
            // (a recipe links the ingredient) would leave the list without a row the model still has.
            Button("Sil", systemImage: "trash") { Task { await model.deleteReportingUse(ingredient) } }
                .tint(Palette.sumak)
        }
        .swipeActions(edge: .leading) {
            Button("Düzenle", systemImage: "pencil") { editing = ingredient }
                .tint(Palette.pulbiber)
        }
    }
}
#endif
