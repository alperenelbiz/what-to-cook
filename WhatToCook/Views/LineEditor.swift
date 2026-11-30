import SwiftUI

/// One ingredient line being edited in the recipe form. `extra` keeps keys this build does not know.
struct LineDraft: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var ingredientId: String?
    var extra: JSONObject = [:]

    init(text: String = "", ingredientId: String? = nil, extra: JSONObject = [:]) {
        self.text = text; self.ingredientId = ingredientId; self.extra = extra
    }

    init(_ line: IngredientLine) { self.init(text: line.text, ingredientId: line.ingredientId, extra: line.extra) }
}

/// A recipe line: the text, the linked-ingredient chip with an unlink action, and suggestions while it is active.
struct LineEditor: View {
    @Binding var line: LineDraft
    let index: Int
    let model: AppModel
    let isActive: Bool
    var focus: FocusState<UUID?>.Binding
    let onRemove: () -> Void

    @State private var creating: String?

    private var linked: Ingredient? { line.ingredientId.flatMap { model.ingredients[$0] } }

    private var suggestions: [Suggestion] {
        Suggestions.forLine(line.text, ingredients: Array(model.ingredients.values), pantry: model.pantry)
    }

    private var newName: String? {
        guard TurkishText.words(line.text).contains(where: { $0.count >= 3 }) else { return nil }
        let name = Suggestions.newName(from: line.text)
        return name.isEmpty ? nil : name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Malzeme", text: $line.text, prompt: Text("Malzeme, örn. 2 su bardağı un"))
                    .labelsHidden()
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier("line-\(index)")
                    .focused(focus, equals: line.id)
                Button("Satırı sil", systemImage: "minus.circle", action: onRemove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            if line.ingredientId != nil {
                chip
            } else if isActive {
                suggestionRows
            }
        }
        .sheet(item: Binding(get: { creating.map(NewName.init) }, set: { creating = $0?.value })) { prefill in
            IngredientEditor(title: "Yeni malzeme", name: prefill.value) { name, category in
                guard let added = await model.addIngredient(name: name, category: category) else {
                    let reason = model.message ?? "Malzeme eklenemedi"
                    model.message = nil
                    return reason
                }
                line.ingredientId = added.id
                return nil
            }
        }
    }

    private struct NewName: Identifiable {
        let value: String
        var id: String { value }
    }

    private var chip: some View {
        HStack(spacing: 6) {
            Label {
                Text(linked.flatMap { $0.deleted ? nil : $0.name } ?? "Silinmiş malzeme")
                    .accessibilityIdentifier("linked-\(linked?.name ?? "")")
            } icon: {
                Image(systemName: "link")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Palette.pulbiber)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Palette.pulbiberWash, in: Capsule())
            Button("Bağlantıyı kaldır", systemImage: "link.badge.minus") { line.ingredientId = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                #if os(macOS)
                .help("Bağlantıyı kaldır")
                #endif
        }
    }

    @ViewBuilder private var suggestionRows: some View {
        let found = suggestions
        VStack(alignment: .leading, spacing: 2) {
            ForEach(found, id: \.ingredient.id) { suggestion in
                Button {
                    line.ingredientId = suggestion.ingredient.id
                } label: {
                    HStack {
                        Image(systemName: "link").foregroundStyle(.secondary)
                        Text(suggestion.ingredient.name)
                        Spacer()
                        Text("\(suggestion.ingredient.category.title) · \(suggestion.inPantry ? "kilerde var" : "kilerde yok")")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("suggestion-\(suggestion.ingredient.name)")
            }
            if let newName {
                Button { creating = newName } label: {
                    Label("Yeni malzeme: “\(newName)”", systemImage: "plus")
                        .foregroundStyle(Palette.pulbiber)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("new-ingredient")
            }
        }
        .padding(.leading, 4)
    }
}
