import SwiftUI

enum PantryFilter: String, CaseIterable, Identifiable {
    case all, have, missing
    var id: Self { self }
    var title: String {
        switch self {
        case .all: "Hepsi"
        case .have: "Evde var"
        case .missing: "Eksik"
        }
    }
}

/// The pantry (mockup Mac window 7, without the shopping panel): categories in a grid, a checkbox per ingredient.
struct PantryView: View {
    let model: AppModel
    let search: String
    let filter: PantryFilter
    @Binding var showsNewIngredient: Bool

    @State private var renaming: Ingredient?

    private var live: [Ingredient] { model.ingredients.values.filter { !$0.deleted } }

    private func isPresent(_ ingredient: Ingredient) -> Bool { model.pantry[ingredient.id]?.present == true }

    private typealias CategoryGroup = (category: IngredientCategory, items: [Ingredient], have: Int, all: Int)

    private func groups(live: [Ingredient]) -> [CategoryGroup] {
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
            return (category, shown.sorted { TurkishText.compare($0.name, $1.name) == .orderedAscending },
                    all.filter(isPresent).count, all.count)
        }
    }

    var body: some View {
        let live = live
        let groups = groups(live: live)
        SwiftUI.Group {
            if live.isEmpty {
                ContentUnavailableView {
                    Label("Kilerde malzeme yok", systemImage: "basket")
                } actions: {
                    Button("Yeni malzeme") { showsNewIngredient = true }
                        .buttonStyle(.glassProminent).tint(Palette.pulbiberFill)
                }
            } else if groups.isEmpty {
                if search.isEmpty {
                    ContentUnavailableView("Bu filtrede malzeme yok", systemImage: "basket")
                } else {
                    ContentUnavailableView.search(text: search)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 360), spacing: 20, alignment: .top)],
                              alignment: .leading, spacing: 24) {
                        ForEach(groups, id: \.category) { group in
                            categoryCard(group)
                        }
                    }
                    .padding(24)
                }
            }
        }
        .sheet(item: $renaming) { ingredient in
            IngredientEditor(title: "Malzemeyi düzenle", name: ingredient.name, category: ingredient.category) { name, category in
                await update(ingredient, name: name, category: category)
            }
        }
    }

    private func categoryCard(_ group: CategoryGroup) -> some View {
        let items = group.items
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group.category.title).font(.headline)
                Spacer()
                Text("\(group.have) / \(group.all)").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, ingredient in
                    if index > 0 { Divider().padding(.leading, 38) }
                    row(ingredient)
                }
            }
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func row(_ ingredient: Ingredient) -> some View {
        let present = isPresent(ingredient)
        let used = present ? [] : model.usage(of: ingredient.id)
        return VStack(alignment: .leading, spacing: 1) {
            Toggle(isOn: Binding(get: { present },
                                 set: { value in Task { await model.setPresent(ingredient.id, value) } })) {
                Text(ingredient.name)
                    .foregroundStyle(present ? .primary : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .pantryToggleStyle()
            .tint(Palette.zeytin)
            .accessibilityIdentifier("pantry-\(ingredient.name)")
            if let line = Self.usageLine(used) {
                Text(line).font(.footnote).foregroundStyle(.secondary).padding(.leading, 22)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contextMenu {
            Button("Yeniden adlandır…") { renaming = ingredient }
            Menu("Kategoriyi değiştir") {
                ForEach(IngredientCategory.allCases, id: \.self) { category in
                    Button(category.title) {
                        var changed = ingredient
                        changed.category = category
                        Task { await model.updateIngredient(changed) }
                    }
                    .disabled(category == ingredient.category)
                }
            }
            Divider()
            Button("Sil", role: .destructive) { Task { await delete(ingredient) } }
        }
    }

    /// "Kullanan tarif: <recipe>" for one recipe, "<n> tarifte kullanılıyor" for more.
    static func usageLine(_ recipes: [Recipe]) -> String? {
        switch recipes.count {
        case 0: nil
        case 1: "Kullanan tarif: \(recipes[0].name)"
        default: "\(recipes.count) tarifte kullanılıyor"
        }
    }

    private func delete(_ ingredient: Ingredient) async { await model.deleteReportingUse(ingredient) }

    private func update(_ ingredient: Ingredient, name: String, category: IngredientCategory) async -> String? {
        await model.saveEdit(of: ingredient, name: name, category: category)
    }
}

extension AppModel {
    /// Deletes an ingredient; when recipes link it the delete is refused and `message` names them (Mac and iPhone).
    func deleteReportingUse(_ ingredient: Ingredient) async {
        let used = await deleteIngredient(ingredient.id)
        if !used.isEmpty {
            let names = used.map(\.name).sorted { TurkishText.compare($0, $1) == .orderedAscending }
            message = "Bu malzeme şu tariflerde kullanılıyor: " + names.joined(separator: ", ")
        }
    }

    /// Renames / recategorises an ingredient. A Turkish reason for the editor sheet, or nil when it was saved.
    func saveEdit(of ingredient: Ingredient, name: String, category: IngredientCategory) async -> String? {
        var changed = ingredient
        changed.name = name
        changed.category = category
        if await updateIngredient(changed) { return nil }
        let reason = message ?? "Malzeme kaydedilemedi"
        message = nil
        return reason
    }
}

private extension View {
    /// A checkbox on the Mac; the iPhone layout (phase 3) uses the system switch.
    @ViewBuilder func pantryToggleStyle() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        self
        #endif
    }
}
