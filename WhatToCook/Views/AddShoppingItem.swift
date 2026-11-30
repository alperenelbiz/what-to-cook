import SwiftUI

/// The ＋ sheet of the shopping list: type a name, pick a matching ingredient, or add the text as a free item.
struct AddShoppingItem: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failure: String?
    @FocusState private var focused: Bool

    private var suggestions: [Suggestion] {
        Suggestions.forLine(text, ingredients: Array(model.ingredients.values), pantry: model.pantry)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    #if os(iOS)
    /// iPhone: a navigation-bar form sheet. The field and the suggestions are list rows (44 pt) that scroll above the
    /// keyboard; Vazgeç and Ekle sit in the bar, so nothing hides behind the keyboard. Large only, for the same reason.
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Ad", text: $text, prompt: Text("Örn. peçete ya da maydanoz"))
                        .focused($focused)
                        .accessibilityIdentifier("shopping-add-field")
                        .onSubmit(addFree)
                        .onChange(of: text) { failure = nil }
                        .frame(minHeight: 44)
                }
                if !suggestions.isEmpty {
                    Section {
                        ForEach(suggestions, id: \.ingredient.id) { suggestion in
                            Button { pick(suggestion.ingredient) } label: {
                                HStack {
                                    Text(suggestion.ingredient.name)
                                    Spacer()
                                    Text(suggestion.ingredient.category.title)
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("shopping-suggestion-\(suggestion.ingredient.name)")
                        }
                    }
                }
                if let failure {
                    Text(failure).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Listeye ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ekle", action: addFree).disabled(trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { focused = true }
    }
    #else
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Listeye ekle").font(.headline)
            TextField("Ad", text: $text, prompt: Text("Örn. peçete ya da maydanoz"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .accessibilityIdentifier("shopping-add-field")
                .onSubmit(addFree)
                .onChange(of: text) { failure = nil }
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
            if let failure {
                Text(failure)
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

    #endif

    private func addFree() {
        guard !trimmed.isEmpty else { return }
        Task {
            model.message = nil
            if await model.addFree(trimmed) { dismiss() } else { fail() }
        }
    }

    private func pick(_ ingredient: Ingredient) {
        Task {
            model.message = nil
            if await model.addToList(ingredientId: ingredient.id) { dismiss() } else { fail() }
        }
    }

    /// The model's reason when this add gave one (read-only file; `message` is cleared before each add so an older
    /// banner is never taken for it), else the usual cause. The banner behind the sheet would repeat it, so it is
    /// cleared here.
    private func fail() {
        failure = model.message ?? "Eklenemedi. Zaten listede olabilir."
        model.message = nil
    }
}
