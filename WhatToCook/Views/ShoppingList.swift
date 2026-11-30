import SwiftUI

/// The shopping list (mockup Mac window 7, iPhone screen 4): grouped like the pantry, a round check per row, the
/// recipe names under the name, an undo capsule at the bottom. Used as the "Alışveriş" page and as the Kiler inspector.
struct ShoppingList: View {
    let model: AppModel
    var search = ""
    /// The inspector variant: a header with the count and a ＋ button, tighter rows.
    var compact = false

    @State private var addingFromHeader = false
    // The iPhone rows scale with Dynamic Type (same base sizes, so the Mac does not change).
    @ScaledMetric(relativeTo: .body) private var nameSize: CGFloat = 15
    @ScaledMetric(relativeTo: .footnote) private var recipesSize: CGFloat = 13
    @ScaledMetric(relativeTo: .body) private var checkSize: CGFloat = 26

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
        .undoBar(model)
        .animation(.snappy, value: model.pendingUndo)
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
        Button("Listeye ekle", systemImage: "plus") { addingFromHeader = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(model.readOnly[FolderLayout.shoppingName] != nil)
            .sheet(isPresented: $addingFromHeader) { AddShoppingItem(model: model) }
    }

    @ViewBuilder private var content: some View {
        let groups = groups
        if groups.isEmpty {
            if let reason = model.readOnly[FolderLayout.shoppingName] {
                // A file the app cannot read loads as empty: say so instead of "Liste boş".
                ContentUnavailableView {
                    Label("Liste okunamadı", systemImage: "cart")
                } description: {
                    Text(reason)
                }
            } else if search.isEmpty {
                ContentUnavailableView {
                    Label("Liste boş", systemImage: "cart")
                } description: {
                    Text("Bir tarifte ‘Eksikleri listeye ekle’ ile ya da ＋ ile ekle.")
                }
            } else {
                ContentUnavailableView.search(text: search)
            }
        } else {
            #if os(iOS)
            phoneList(groups)
            #else
            macList(groups)
            #endif
        }
    }

    #if os(iOS)
    /// The iPhone list (mockup iPhone screen 4): inset grouped, a section per group, swipe left removes.
    private func phoneList(_ groups: [(ShoppingGroup, [ShoppingRow])]) -> some View {
        List {
            ForEach(groups, id: \.0) { group, rows in
                Section {
                    ForEach(rows) { item in
                        row(item, phone: true)
                            .swipeActions(edge: .trailing) {
                                // Not `role: .destructive`: that takes the row off the screen at once, even if the
                                // removal fails.
                                Button("Listeden çıkar", systemImage: "minus.circle") {
                                    Task { await model.removeFromList(item.id) }
                                }
                                .tint(Palette.sumak)
                            }
                    }
                } header: {
                    Text(group.title).textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
    }
    #endif

    #if os(macOS)
    private func macList(_ groups: [(ShoppingGroup, [ShoppingRow])]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(groups, id: \.0) { group, rows in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { Divider().padding(.leading, compact ? 42 : 50) }
                                row(item)
                            }
                        }
                        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(compact ? 12 : 24)
            .padding(.bottom, 56)
        }
    }
    #endif

    /// One row. `phone`: inside the iPhone's inset grouped list (the list draws the card, the padding and the
    /// separators; the check keeps a 44 pt tap target).
    private func row(_ row: ShoppingRow, phone: Bool = false) -> some View {
        let checked = model.pendingUndo?.itemId == row.id
        let size: CGFloat = compact ? 20 : (phone ? checkSize : 26)
        let nameFont: CGFloat = phone ? nameSize : 15
        let recipesFont: CGFloat = phone ? recipesSize : 13
        return HStack(alignment: .center, spacing: 12) {
            Button { Task { await model.check(row.id) } } label: {
                ZStack {
                    if checked {
                        Circle().fill(Palette.zeytin)
                        Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(.tertiary, lineWidth: 1.7)
                    }
                }
                .frame(width: size, height: size)
                #if os(iOS)
                .frame(minWidth: 44, minHeight: 44)
                #endif
                .contentShape(phone ? AnyShape(Rectangle()) : AnyShape(Circle()))
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!checked)
            .accessibilityLabel(checked ? "\(row.name), işaretlendi" : "\(row.name) işaretle")
            .accessibilityIdentifier("check-\(row.name)")
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).font(.system(size: nameFont))
                    .strikethrough(checked)
                    .foregroundStyle(checked ? .tertiary : .primary)
                if !row.recipeNames.isEmpty {
                    Text(row.recipeNames.joined(separator: ", "))
                        .font(.system(size: recipesFont))
                        .strikethrough(checked)
                        .foregroundStyle(checked ? .tertiary : .secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, phone ? 0 : 12)
        .padding(.vertical, phone ? 0 : (compact ? 6 : 8))
        .contextMenu {
            Button("Listeden çıkar", role: .destructive) { Task { await model.removeFromList(row.id) } }
        }
    }
}

private extension View {
    /// The "Geri al" capsule: floats at the bottom of the page; on iPhone it is a bottom inset, so it sits above the
    /// tab bar (and the keyboard) instead of under it.
    @ViewBuilder func undoBar(_ model: AppModel) -> some View {
        #if os(iOS)
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let text = model.undoText {
                UndoBar(text: text) { Task { await model.undoCheck() } }
                    .padding(.vertical, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        #else
        overlay(alignment: .bottom) {
            if let text = model.undoText {
                UndoBar(text: text) { Task { await model.undoCheck() } }
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        #endif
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
                        #if os(macOS)
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                        #endif
                        .disabled(model.readOnly[FolderLayout.shoppingName] != nil)
                }
            }
            .sheet(isPresented: $adding) { AddShoppingItem(model: model) }
    }
}
