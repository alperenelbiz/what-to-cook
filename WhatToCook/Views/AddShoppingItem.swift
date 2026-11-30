import SwiftUI

/// The ＋ sheet of the shopping list: type a name, pick a matching ingredient, or add the text as a free item.
struct AddShoppingItem: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failed = false
    @FocusState private var focused: Bool

    private var suggestions: [Suggestion] {
        Suggestions.forLine(text, ingredients: Array(model.ingredients.values), pantry: model.pantry)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Listeye ekle").font(.headline)
            TextField("Ad", text: $text, prompt: Text("Örn. peçete ya da maydanoz"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .accessibilityIdentifier("shopping-add-field")
                .onSubmit(addFree)
                .onChange(of: text) { failed = false }
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions, id: \.ingredient.id) { suggestion in
                        Button { pick(suggestion.ingredient) } label: {
                            HStack {
                                Text(suggestion.ingredient.name)
                                Spacer()
                                Text(suggestion.ingredient.category.title)
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("shopping-suggestion-\(suggestion.ingredient.name)")
                    }
                }
            }
            if failed {
                Text("Eklenemedi. Zaten listede olabilir.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Ekle", action: addFree)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .tint(Palette.pulbiberFill)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 340)
        .onAppear { focused = true }
    }

    private func addFree() {
        guard !trimmed.isEmpty else { return }
        Task {
            if await model.addFree(trimmed) { dismiss() } else { failed = true }
        }
    }

    private func pick(_ ingredient: Ingredient) {
        Task {
            if await model.addToList(ingredientId: ingredient.id) { dismiss() } else { failed = true }
        }
    }
}
