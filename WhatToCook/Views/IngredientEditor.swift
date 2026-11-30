import SwiftUI

/// A small sheet for an ingredient's name and category (new, rename, and the recipe form's "Yeni malzeme").
struct IngredientEditor: View {
    let title: String
    /// Returns a Turkish error to show in the sheet, or nil when the ingredient was saved (the sheet closes).
    let save: (String, IngredientCategory) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var category: IngredientCategory
    @State private var error: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    init(title: String, name: String = "", category: IngredientCategory = .other,
         save: @escaping (String, IngredientCategory) async -> String?) {
        self.title = title
        self.save = save
        _name = State(initialValue: name)
        _category = State(initialValue: category)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving
    }

    #if os(iOS)
    /// iPhone: a stock form sheet with the buttons in its navigation bar; it opens medium and can grow.
    var body: some View {
        NavigationStack {
            Form {
                TextField("Ad", text: $name)
                    .accessibilityIdentifier("ingredient-name")
                    .focused($focused)
                    .onSubmit(commit)
                Picker("Kategori", selection: $category) {
                    ForEach(IngredientCategory.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("ingredient-category")
                if let error {
                    Text(error).font(.callout).foregroundStyle(Palette.sumak)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: commit).disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }
    #else
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.bold())
            Form {
                TextField("Ad", text: $name)
                    .accessibilityIdentifier("ingredient-name")
                    .focused($focused)
                    .onSubmit(commit)
                Picker("Kategori", selection: $category) {
                    ForEach(IngredientCategory.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("ingredient-category")
            }
            .formStyle(.columns)
            if let error {
                Text(error).font(.callout).foregroundStyle(Palette.sumak)
            }
            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Kaydet", action: commit)
                    .buttonStyle(.glassProminent)
                    .tint(Palette.pulbiberFill)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(24)
        .frame(width: 380)
        .onAppear { focused = true }
    }
    #endif

    private func commit() {
        guard canSave else { return }
        saving = true
        Task {
            let result = await save(name, category)
            saving = false
            if let result { error = result } else { dismiss() }
        }
    }
}
