import SwiftUI

/// The shopping list (mockup Mac window 7, iPhone screen 4): grouped like the pantry, a round check per row, the
/// recipe names under the name, an undo capsule at the bottom. Used as the "Alışveriş" page and as the Kiler inspector.
struct ShoppingList: View {
    let model: AppModel
    var search = ""
    /// The inspector variant: a header with the count and a ＋ button, tighter rows.
    var compact = false

    @State private var adding = false

    /// The list as shown: the item just checked stays (checked) until its undo bar goes away.
    private var groups: [(ShoppingGroup, [ShoppingRow])] {
        var items = model.shopping
        if let undo = model.pendingUndo { items[undo.itemId] = undo.previousItem }
        let query = TurkishText.fold(search)
        return ShoppingRules.groups(items, ingredients: model.ingredients, recipes: model.recipes).compactMap { group, rows in
            let shown = rows.filter { query.isEmpty || TurkishText.fold($0.name).contains(query) }
            return shown.isEmpty ? nil : (group, shown)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if compact { header }
            content
        }
        .overlay(alignment: .bottom) {
            if let text = model.undoText {
                UndoBar(text: text) { Task { await model.undoCheck() } }
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.pendingUndo)
        .sheet(isPresented: $adding) { AddShoppingItem(model: model) }
    }

    private var header: some View {
        HStack {
            Label("Alışveriş · \(ShoppingRules.liveCount(model.shopping))", systemImage: "cart")
                .font(.headline)
            Spacer()
            addButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// The ＋ of the inspector header; the page has its own in the toolbar (`ShoppingPage`).
    private var addButton: some View {
        Button("Listeye ekle", systemImage: "plus") { adding = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
    }

    @ViewBuilder private var content: some View {
        let groups = groups
        if groups.isEmpty {
            if search.isEmpty {
                ContentUnavailableView {
                    Label("Liste boş", systemImage: "cart")
                } description: {
                    Text("Bir tarifte ‘Eksikleri listeye ekle’ ile ya da ＋ ile ekle.")
                }
            } else {
                ContentUnavailableView.search(text: search)
            }
        } else {
            List {
                ForEach(groups, id: \.0) { group, rows in
                    Section(group.title) {
                        ForEach(rows) { row in self.row(row) }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private func row(_ row: ShoppingRow) -> some View {
        let checked = model.pendingUndo?.itemId == row.id
        return HStack(alignment: .center, spacing: 12) {
            Button { Task { await model.check(row.id) } } label: {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: compact ? 20 : 24, weight: .regular))
                    .foregroundStyle(checked ? Palette.zeytin : Color.secondary)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(checked)
            .accessibilityLabel(checked ? "\(row.name), kilerde" : "\(row.name) işaretle")
            .accessibilityIdentifier("check-\(row.name)")
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: 15))
                if !row.recipeNames.isEmpty {
                    Text(row.recipeNames.joined(separator: ", "))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, compact ? 1 : 3)
        .opacity(checked ? 0.6 : 1)
        .contextMenu {
            Button("Listeden çıkar", role: .destructive) { Task { await model.removeFromList(row.id) } }
        }
        .swipeActions {
            Button("Listeden çıkar", role: .destructive) { Task { await model.removeFromList(row.id) } }
        }
    }
}

/// The Alışveriş page: the list with the ＋ in the toolbar.
struct ShoppingPage: View {
    let model: AppModel
    let search: String
    @State private var adding = false

    var body: some View {
        ShoppingList(model: model, search: search)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Listeye ekle", systemImage: "plus") { adding = true }
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                }
            }
            .sheet(isPresented: $adding) { AddShoppingItem(model: model) }
    }
}
