import ImageIO
#if os(iOS)
import PhotosUI
#endif
import SwiftUI
import UniformTypeIdentifiers

/// What the form edits: a new recipe, or an existing one.
struct RecipeFormTarget: Identifiable {
    let id = UUID()
    let recipe: Recipe?
    /// DEBUG screenshots: a form filled with sample lines and steps.
    var demo = false
}

/// The recipe form, shown as a sheet (iPhone screen 5 gives its structure). Kaydet waits for a name.
struct RecipeForm: View {
    let model: AppModel
    let recipe: Recipe?
    let onSaved: (String) -> Void
    private let recipeId: String
    private let demo: Bool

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
    @State private var photoPreview: Image?
    /// "Fotoğrafı kaldır" on a recipe that has a stored photo: the save drops the reference.
    @State private var photoRemoved = false
    @State private var photoToken = UUID()
    @State private var baseline: String?
    @State private var error: String?
    @State private var importsPhoto = false
    #if os(iOS)
    @State private var picksLibraryPhoto = false
    @State private var takesPhoto = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var confirmsDiscard = false
    #endif
    @State private var saving = false
    @State private var activeLine: UUID?
    @FocusState private var focusedLine: UUID?
    @FocusState private var focusedStep: UUID?

    struct StepDraft: Identifiable, Equatable {
        let id = UUID()
        var text: String
    }

    init(model: AppModel, recipe: Recipe?, demo: Bool = false, onSaved: @escaping (String) -> Void) {
        self.model = model
        self.recipe = recipe
        self.onSaved = onSaved
        recipeId = recipe?.id ?? UUID().uuidString.lowercased()
        self.demo = demo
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
        #if DEBUG
        if demo {
            let lentil = model.ingredients.values.first { $0.name == "Kırmızı mercimek" }
            let typing = LineDraft(text: "yarım demet maydan")
            _name = State(initialValue: "Mercimek çorbası")
            _lines = State(initialValue: [LineDraft(text: "1 su bardağı kırmızı mercimek", ingredientId: lentil?.id), typing])
            _activeLine = State(initialValue: typing.id)
            _steps = State(initialValue: [StepDraft(text: "Mercimeği yıka ve haşla."), StepDraft(text: "Maydanozu ekle.")])
            _minutes = State(initialValue: "30")
        }
        #endif
    }

    // MARK: Validation

    private var minutesInvalid: Bool {
        let trimmed = minutes.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && Int(trimmed) == nil
    }
    private func numberInvalid(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && Self.number(text) == nil
    }
    private var sourceInvalid: Bool {
        sourceKind != nil && sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var inputInvalid: Bool {
        minutesInvalid || [kcal, protein, carbs, fat].contains(where: numberInvalid) || sourceInvalid
    }
    /// Everything the form edits, as one string: the form is dirty when it differs from how it opened.
    private var fingerprint: String {
        let parts: [String] = [name, "\(type)", "\(servings ?? -1)", minutes, kcal, protein, carbs, fat,
                               lines.map { "\($0.text)|\($0.ingredientId ?? "")" }.joined(separator: "\n"),
                               steps.map(\.text).joined(separator: "\n"),
                               "\(sourceKind.map { "\($0)" } ?? "")", sourceText, note,
                               "\(photo?.count ?? -1)", "\(photoRemoved)"]
        return parts.joined(separator: "\u{1F}")
    }
    private var dirty: Bool { baseline.map { $0 != fingerprint } ?? false }
    private var readOnlyReason: String? { model.readOnly[FolderLayout.recipePath(recipeId)] }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving && !inputInvalid && readOnlyReason == nil
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                if let message = error ?? readOnlyReason.map({ "Bu tarif değiştirilemez: \($0)" }) {
                    Section {
                        Text(message).foregroundStyle(Palette.sumak)
                            .accessibilityIdentifier("form-error")
                    }
                }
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
                    fieldError(minutesInvalid, "Süre tam sayı olmalı")
                }
                Section("Besin değeri (porsiyon başına, isteğe bağlı)") {
                    TextField("Kalori (kcal)", text: $kcal)
                    fieldError(numberInvalid(kcal), "Kalori sayı olmalı")
                    TextField("Protein (g)", text: $protein)
                    fieldError(numberInvalid(protein), "Protein sayı olmalı")
                    TextField("Karbonhidrat (g)", text: $carbs)
                    fieldError(numberInvalid(carbs), "Karbonhidrat sayı olmalı")
                    TextField("Yağ (g)", text: $fat)
                    fieldError(numberInvalid(fat), "Yağ sayı olmalı")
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
                        fieldError(sourceInvalid, "Kaynak metni boş; kaldırmak için \"Yok\" seç")
                    }
                }
                Section("Not") {
                    TextField("Not", text: $note, prompt: Text("Not"), axis: .vertical)
                        .labelsHidden().multilineTextAlignment(.leading).lineLimit(1...6)
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            #endif
            .onAppear {
                baseline = fingerprint
                #if DEBUG
                if demo { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { proxy.scrollTo("lines-section", anchor: .top) } }
                #endif
            }
            }
            .navigationTitle(recipe == nil ? "Yeni tarif" : "Tarifi düzenle")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    #if os(iOS)
                    Button("Vazgeç", systemImage: "xmark") {
                        if dirty { confirmsDiscard = true } else { dismiss() }
                    }
                    .labelStyle(.iconOnly)
                    #else
                    Button("Vazgeç") { dismiss() }
                    #endif
                }
                ToolbarItem(placement: .confirmationAction) {
                    #if os(iOS)
                    Button("Kaydet", systemImage: "checkmark", action: save)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                        .disabled(!canSave)
                    #else
                    Button("Kaydet", action: save)
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                        .disabled(!canSave)
                    #endif
                }
            }
        }
        #if os(macOS)
        // Smaller than the window's minimum (1000 x 560), so the sheet never overflows it.
        .frame(minWidth: 560, idealWidth: 600, minHeight: 420, idealHeight: 520)
        .fileImporter(isPresented: $importsPhoto, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            Task {
                let loaded = await Self.scaledPhoto(at: url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                use(loaded)
            }
        }
        #else
        .interactiveDismissDisabled(dirty)
        .confirmationDialog("Değişiklikler kaydedilmedi", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Vazgeç ve çık", role: .destructive) { dismiss() }
            Button("Düzenlemeye devam et") {}   // no cancel role: the phone popover drops cancel buttons
        }
        .photosPicker(isPresented: $picksLibraryPhoto, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            startPhoto {
                // A failed read is said to the user ("Fotoğraf okunamadı"), not swallowed.
                let data = try? await item.loadTransferable(type: Data.self)
                return await Self.scaledPhoto(data: data)
            }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraPicker { data in
                startPhoto { await Self.scaledPhoto(data: data) }
            }
            .ignoresSafeArea()
        }
        #endif
        .onChange(of: focusedLine) { _, new in if let new { activeLine = new } }
    }

    // MARK: Sections

    private var photoSection: some View {
        Section {
            photoControl {
                ZStack {
                    if let photoPreview {
                        photoPreview.resizable().scaledToFill()
                    } else if let file = recipe?.image, !photoRemoved {
                        RecipePhoto(url: model.imageURL(file), maxPixels: 1200, version: model.imageVersion(recipeId))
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
        }
    }

    /// The photo area. Mac: a button that opens the file importer. iPhone: a menu with the camera (only when the
    /// device has one), the library, and removing the photo.
    @ViewBuilder private func photoControl<Content: View>(@ViewBuilder _ label: () -> Content) -> some View {
        let hasPhoto = photo != nil || (recipe?.image != nil && !photoRemoved)
        let title = hasPhoto ? "Fotoğrafı değiştir" : "Fotoğraf ekle"
        #if os(macOS)
        Button { importsPhoto = true } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("recipe-photo")
        #else
        Menu {
            if CameraPicker.isAvailable {
                Button("Fotoğraf çek", systemImage: "camera") { takesPhoto = true }
            }
            Button("Fotoğraf seç", systemImage: "photo.on.rectangle") { picksLibraryPhoto = true }
            if hasPhoto {
                Button("Fotoğrafı kaldır", systemImage: "trash", role: .destructive) {
                    photoToken = UUID()          // a read still running must not bring the photo back
                    photo = nil
                    photoPreview = nil
                    photoRemoved = recipe?.image != nil
                }
            }
        } label: { label() }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("recipe-photo")
        #endif
    }

    /// Starts reading a photo; a result that arrives after a newer pick started is ignored.
    private func startPhoto(_ load: @escaping @Sendable () async -> (jpeg: Data, preview: Image)?) {
        let token = UUID()
        photoToken = token
        Task {
            let loaded = await load()
            guard photoToken == token else { return }
            use(loaded)
        }
    }

    /// Takes over a scaled photo, or says it could not be read.
    private func use(_ loaded: (jpeg: Data, preview: Image)?) {
        if let loaded {
            photo = loaded.jpeg
            photoPreview = loaded.preview
            photoRemoved = false
        } else {
            error = "Fotoğraf okunamadı"
        }
    }

    private var linesSection: some View {
        Section {
            #if os(macOS)
            Color.clear.frame(height: 0).id("lines-section")
            #endif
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
        } header: {
            Text("Malzemeler")
                #if os(iOS)
                .id("lines-section")   // the phone has no spacer row: a row would show as a gap
                #endif
        }
    }

    private var stepsSection: some View {
        Section("Yapılışı") {
            ForEach($steps) { $step in
                let index = steps.firstIndex(where: { $0.id == step.id }) ?? 0
                HStack(alignment: .firstTextBaseline) {
                    Text("\(index + 1)")
                        .font(.footnote.weight(.semibold)).monospacedDigit()
                        .frame(width: 24, height: 24)
                        .background(.fill.tertiary, in: Circle())
                    TextField("Adım", text: $step.text, prompt: Text("Adım"), axis: .vertical)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .accessibilityIdentifier("step-\(index)")
                        .focused($focusedStep, equals: step.id)
                    #if os(iOS)
                    // Three icon buttons do not fit beside the text on a phone: one menu holds them.
                    Menu("Adım işlemleri", systemImage: "ellipsis.circle") {
                        Button("Yukarı taşı", systemImage: "chevron.up") { move(step.id, by: -1) }
                            .disabled(index == 0)
                        Button("Aşağı taşı", systemImage: "chevron.down") { move(step.id, by: 1) }
                            .disabled(index == steps.count - 1)
                        Button("Adımı sil", systemImage: "trash", role: .destructive) { steps.removeAll { $0.id == step.id } }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    #else
                    Button("Yukarı taşı", systemImage: "chevron.up") { move(step.id, by: -1) }
                        .disabled(index == 0)
                    Button("Aşağı taşı", systemImage: "chevron.down") { move(step.id, by: 1) }
                        .disabled(index == steps.count - 1)
                    Button("Adımı sil", systemImage: "minus.circle") { steps.removeAll { $0.id == step.id } }
                    #endif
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

    private func move(_ id: UUID, by offset: Int) {
        guard let from = steps.firstIndex(where: { $0.id == id }),
              steps.indices.contains(from + offset) else { return }
        steps.swapAt(from, from + offset)
    }

    @ViewBuilder private func fieldError(_ invalid: Bool, _ text: String) -> some View {
        if invalid {
            Text(text).font(.footnote).foregroundStyle(Palette.sumak)
        }
    }

    // MARK: Saving

    private func save() {
        guard canSave else { return }
        saving = true
        error = nil
        let now = Date()
        var result = recipe ?? Recipe(id: recipeId, name: "", type: type, created: now, updated: now)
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
        // "Yok" removes the source on purpose; a kind with text keeps what the file had besides kind and text.
        if let kind = sourceKind {
            result.source = RecipeSource(kind: kind, text: sourceText.trimmingCharacters(in: .whitespacesAndNewlines),
                                         extra: recipe?.source?.extra ?? [:])
        } else {
            result.source = nil
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        result.note = trimmedNote.isEmpty ? nil : trimmedNote
        let saved = result
        let photo = photo
        let dropsPhoto = photoRemoved
        Task {
            let ok = await model.save(saved, photo: photo, removePhoto: dropsPhoto)
            saving = false
            if ok {
                onSaved(saved.id)
                dismiss()
            } else {
                // The sheet stays open with the input; the reason shows in the sheet, not only behind it.
                error = model.message ?? "Tarif kaydedilemedi"
                model.message = nil
            }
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
        guard let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")),
              value.isFinite else { return nil }
        return value
    }

    private static func text(_ value: Double?) -> String {
        NumberText.field(value)
    }

    /// Reads and scales the picked photo off the main actor; the preview is decoded once, from the scaled JPEG.
    private nonisolated static func scaledPhoto(at url: URL) async -> (jpeg: Data, preview: Image)? {
        await scaledPhoto(data: try? Data(contentsOf: url))
    }

    private nonisolated static func scaledPhoto(data: Data?) async -> (jpeg: Data, preview: Image)? {
        await Task.detached(priority: .userInitiated) { () -> (Data, Image)? in
            guard let data, let jpeg = try? PhotoScaler.jpeg(from: data),
                  let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 600,
                  ] as CFDictionary) else { return nil }
            return (jpeg, Image(decorative: cg, scale: 1))
        }.value
    }
}
