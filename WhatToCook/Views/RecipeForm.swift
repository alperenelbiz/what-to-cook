import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// What the form edits: a new recipe, or an existing one.
struct RecipeFormTarget: Identifiable {
    let id = UUID()
    let recipe: Recipe?
}

/// The recipe form, shown as a sheet (iPhone screen 5 gives its structure). Kaydet waits for a name.
struct RecipeForm: View {
    let model: AppModel
    let recipe: Recipe?
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var type: RecipeType
    @State private var servings: Int?
    @State private var minutes: String
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var lines: [LineDraft]
    @State private var steps: [StepDraft]
    @State private var sourceKind: RecipeSource.Kind?
    @State private var sourceText: String
    @State private var note: String
    @State private var photo: Data?
    @State private var importsPhoto = false
    @State private var saving = false
    @State private var activeLine: UUID?
    @FocusState private var focusedLine: UUID?
    @FocusState private var focusedStep: UUID?

    struct StepDraft: Identifiable, Equatable {
        let id = UUID()
        var text: String
    }

    init(model: AppModel, recipe: Recipe?, onSaved: @escaping (String) -> Void) {
        self.model = model
        self.recipe = recipe
        self.onSaved = onSaved
        _name = State(initialValue: recipe?.name ?? "")
        _type = State(initialValue: recipe?.type ?? .main)
        _servings = State(initialValue: recipe == nil ? 4 : recipe?.servings)
        _minutes = State(initialValue: recipe?.minutes.map(String.init) ?? "")
        _kcal = State(initialValue: Self.text(recipe?.nutrition?.kcal))
        _protein = State(initialValue: Self.text(recipe?.nutrition?.protein))
        _carbs = State(initialValue: Self.text(recipe?.nutrition?.carbs))
        _fat = State(initialValue: Self.text(recipe?.nutrition?.fat))
        _lines = State(initialValue: recipe?.lines.map(LineDraft.init) ?? [])
        _steps = State(initialValue: recipe?.steps.map { StepDraft(text: $0) } ?? [])
        _sourceKind = State(initialValue: recipe?.source?.kind)
        _sourceText = State(initialValue: recipe?.source?.text ?? "")
        _note = State(initialValue: recipe?.note ?? "")
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving
    }

    var body: some View {
        NavigationStack {
            Form {
                photoSection
                Section("Tarif") {
                    TextField("Tarif adı", text: $name)
                        .accessibilityIdentifier("recipe-name")
                    Picker("Tür", selection: $type) {
                        ForEach(RecipeType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("recipe-type")
                    Stepper(value: Binding(get: { servings ?? 1 }, set: { servings = $0 }), in: 1...20) {
                        HStack {
                            Text("Porsiyon")
                            Spacer()
                            Text(servings.map { "\($0) kişilik" } ?? "Belirtilmedi").foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("recipe-servings")
                    TextField("Süre (dk)", text: $minutes)
                        .accessibilityIdentifier("recipe-minutes")
                }
                Section("Besin değeri (porsiyon başına, isteğe bağlı)") {
                    TextField("Kalori (kcal)", text: $kcal)
                    TextField("Protein (g)", text: $protein)
                    TextField("Karbonhidrat (g)", text: $carbs)
                    TextField("Yağ (g)", text: $fat)
                }
                linesSection
                stepsSection
                Section("Kaynak") {
                    Picker("Kaynak", selection: $sourceKind) {
                        Text("Yok").tag(RecipeSource.Kind?.none)
                        Text("Kitap").tag(RecipeSource.Kind?.some(.book))
                        Text("Bağlantı").tag(RecipeSource.Kind?.some(.url))
                    }
                    if sourceKind != nil {
                        TextField(sourceKind == .url ? "Adres" : "Kitap ve sayfa", text: $sourceText)
                    }
                }
                Section("Not") {
                    TextField("Not", text: $note, axis: .vertical).lineLimit(1...6)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(recipe == nil ? "Yeni tarif" : "Tarifi düzenle")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: save)
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                        .disabled(!canSave)
                }
            }
        }
        .frame(minWidth: 560, minHeight: 640)
        .fileImporter(isPresented: $importsPhoto, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                photo = try PhotoScaler.jpeg(from: Data(contentsOf: url))
            } catch {
                model.message = "Fotoğraf okunamadı"
            }
        }
        .onChange(of: focusedLine) { _, new in if let new { activeLine = new } }
    }

    // MARK: Sections

    private var photoSection: some View {
        Section {
            Button { importsPhoto = true } label: {
                ZStack {
                    if let photo, let image = Self.image(photo) {
                        image.resizable().scaledToFill()
                    } else if let file = recipe?.image {
                        RecipePhoto(url: model.imageURL(file), maxPixels: 1200)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "camera").font(.title2)
                            Text("Fotoğraf ekle").font(.subheadline.weight(.medium))
                            Text("İsteğe bağlı").font(.footnote).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(Palette.pulbiber)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(photo != nil || recipe?.image != nil ? "Fotoğrafı değiştir" : "Fotoğraf ekle")
            .accessibilityIdentifier("recipe-photo")
        }
    }

    private var linesSection: some View {
        Section("Malzemeler") {
            ForEach($lines) { $line in
                let index = lines.firstIndex(where: { $0.id == line.id }) ?? 0
                LineEditor(line: $line, index: index, model: model, isActive: activeLine == line.id,
                           focus: $focusedLine) {
                    lines.removeAll { $0.id == line.id }
                }
            }
            Button("Malzeme ekle", systemImage: "plus") {
                let line = LineDraft()
                lines.append(line)
                activeLine = line.id
                focusedLine = line.id
            }
            .foregroundStyle(Palette.pulbiber)
        }
    }

    private var stepsSection: some View {
        Section("Yapılışı") {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(index + 1)")
                        .font(.footnote.weight(.semibold)).monospacedDigit()
                        .frame(width: 24, height: 24)
                        .background(.fill.tertiary, in: Circle())
                    TextField("Adım", text: $steps[index].text, axis: .vertical)
                        .accessibilityIdentifier("step-\(index)")
                        .focused($focusedStep, equals: step.id)
                    Button("Yukarı taşı", systemImage: "chevron.up") { steps.swapAt(index, index - 1) }
                        .disabled(index == 0)
                    Button("Aşağı taşı", systemImage: "chevron.down") { steps.swapAt(index, index + 1) }
                        .disabled(index == steps.count - 1)
                    Button("Adımı sil", systemImage: "minus.circle") { steps.remove(at: index) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            Button("Adım ekle", systemImage: "plus") {
                let step = StepDraft(text: "")
                steps.append(step)
                focusedStep = step.id
            }
            .foregroundStyle(Palette.pulbiber)
        }
    }

    // MARK: Saving

    private func save() {
        guard canSave else { return }
        saving = true
        let now = Date()
        var result = recipe ?? Recipe(id: UUID().uuidString.lowercased(), name: "", type: type, created: now, updated: now)
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.type = type
        result.servings = servings
        result.minutes = Int(minutes.trimmingCharacters(in: .whitespaces))
        result.nutrition = nutrition()
        result.lines = lines.compactMap { draft in
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : IngredientLine(text: text, ingredientId: draft.ingredientId, extra: draft.extra)
        }
        result.steps = steps.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let source = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let kind = sourceKind, !source.isEmpty {
            result.source = RecipeSource(kind: kind, text: source, extra: recipe?.source?.extra ?? [:])
        } else {
            result.source = nil
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        result.note = trimmedNote.isEmpty ? nil : trimmedNote
        let saved = result
        let photo = photo
        Task {
            await model.save(saved, photo: photo)
            onSaved(saved.id)
            dismiss()
        }
    }

    private func nutrition() -> Nutrition? {
        var n = recipe?.nutrition ?? Nutrition()
        n.kcal = Self.number(kcal)
        n.protein = Self.number(protein)
        n.carbs = Self.number(carbs)
        n.fat = Self.number(fat)
        let empty = n.kcal == nil && n.protein == nil && n.carbs == nil && n.fat == nil && n.extra.isEmpty
        return empty ? nil : n
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private static func text(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(value).replacingOccurrences(of: ".", with: ",")
    }

    private static func image(_ data: Data) -> Image? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return Image(decorative: cg, scale: 1)
    }
}
