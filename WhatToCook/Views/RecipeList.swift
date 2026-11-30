import SwiftUI

/// The content column: recipes sectioned by readiness (spec 6.1), filtered by the sidebar type and the search text.
struct RecipeList: View {
    let model: AppModel?
    let type: RecipeType?
    let search: String
    @Binding var selection: String?
    let onNew: () -> Void

    private var visible: [Recipe] {
        guard let model else { return [] }
        let all = Array(model.recipes.values)
        let query = TurkishText.fold(search)
        guard !query.isEmpty else { return all }
        return all.filter { recipe in
            TurkishText.fold(recipe.name).contains(query)
                // The source keeps a book recipe's original title ("…, s. 84 — Marry Me Chicken"), so it is searchable.
                || TurkishText.fold(recipe.source?.text ?? "").contains(query)
                || recipe.lines.contains { line in
                    TurkishText.fold(line.text).contains(query)
                        || line.ingredientId.flatMap { model.ingredients[$0] }
                            .map { !$0.deleted && TurkishText.fold($0.name).contains(query) } == true
                }
        }
    }

    var body: some View {
        if let model {
            if model.recipes.isEmpty {
                ContentUnavailableView {
                    Label("Henüz tarif yok", systemImage: "book")
                } description: {
                    Text("Claude Code ile eklemek için: CLAUDE.md")
                } actions: {
                    Button("Yeni tarif", action: onNew).buttonStyle(.glassProminent).tint(Palette.pulbiberFill)
                }
            } else {
                list(model)
            }
        } else {
            Color.clear
        }
    }

    @ViewBuilder private func list(_ model: AppModel) -> some View {
        let sections = Readiness.sections(visible, ingredients: model.ingredients, pantry: model.pantry, type: type)
        if sections.isEmpty {
            if search.isEmpty {
                ContentUnavailableView("Bu türde tarif yok", systemImage: "book")
            } else {
                ContentUnavailableView.search(text: search)
            }
        } else {
            List(selection: $selection) {
                ForEach(Array(sections.enumerated()), id: \.offset) { index, entry in
                    Section {
                        ForEach(entry.1) { recipe in
                            RecipeRow(recipe: recipe,
                                      readiness: Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry),
                                      imageURL: recipe.image.map { model.imageURL($0) },
                                      imageVersion: model.imageVersion(recipe.id))
                                .tag(recipe.id)
                                .swipeActions(edge: .trailing) { addMissingAction(recipe, model) }
                                .contextMenu { addMissingAction(recipe, model) }
                        }
                    } header: {
                        // DESIGN.md: the lead header is Title 3 bold; the others are Footnote semibold, real secondary.
                        if index == 0 {
                            Text(entry.0.title).font(.title3.bold()).foregroundStyle(Color.primary).textCase(nil)
                        } else {
                            Text(entry.0.title).font(.footnote.weight(.semibold)).foregroundStyle(Color.secondary).textCase(nil)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    /// "Eksikleri listeye ekle" for a row whose recipe has missing ingredients not yet on the list for it.
    @ViewBuilder private func addMissingAction(_ recipe: Recipe, _ model: AppModel) -> some View {
        let missing = Readiness.of(recipe, ingredients: model.ingredients, pantry: model.pantry).missing
        if case .add = ShoppingRules.button(missing: missing, items: model.shopping, recipeId: recipe.id) {
            Button("Eksikleri listeye ekle", systemImage: "cart.badge.plus") {
                Task { await model.addMissing(of: recipe.id) }
            }
            .tint(Palette.pulbiberFill)
            .disabled(model.readOnly[FolderLayout.shoppingName] != nil)
        }
    }
}
