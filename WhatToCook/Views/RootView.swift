import SwiftUI

struct RootView: View {
    var body: some View {
        #if os(iOS)
        PhoneRootView()
        #else
        MacRootView()
        #endif
    }
}

#if os(macOS)
/// The sidebar's rows (spec 8, mockup Mac window 6).
enum SidebarItem: Hashable {
    case recipes, pantry, shopping
    case type(RecipeType)

    var title: String {
        switch self {
        case .recipes: "Tarifler"
        case .pantry: "Kiler"
        case .shopping: "Alışveriş"
        case .type(let type): type.title
        }
    }
}

/// The Mac window: sidebar, list and page. The iPhone shows `PhoneRootView` instead.
struct MacRootView: View {
    @Environment(AppSession.self) private var session
    @State private var selection: SidebarItem? = .recipes
    @State private var recipeID: String?
    @State private var search = ""
    @State private var form: RecipeFormTarget?
    @State private var showsNewIngredient = false
    @State private var pantryFilter = PantryFilter.all
    @State private var confirmsDelete = false
    @State private var showsShoppingInspector = false

    private var showsRecipes: Bool {
        switch selection {
        case .recipes, .type: true
        case .pantry, .shopping, nil: false
        }
    }

    private var typeFilter: RecipeType? {
        if case .type(let type) = selection { type } else { nil }
    }

    private var selectedRecipe: Recipe? {
        recipeID.flatMap { session.model?.recipes[$0] }
    }

    /// Recipes use three columns (list, page); the pantry is one wide grid next to the sidebar.
    @ViewBuilder private var layout: some View {
        if selection == .pantry || selection == .shopping {
            NavigationSplitView {
                Sidebar(model: session.model, selection: $selection)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 300)
            } detail: {
                Group {
                    if let model = session.model {
                        if selection == .shopping {
                            ShoppingPage(model: model, search: search)
                                .navigationTitle("Alışveriş")
                        } else {
                            PantryView(model: model, search: search, filter: pantryFilter, showsNewIngredient: $showsNewIngredient)
                                .navigationTitle("Kiler")
                                .inspector(isPresented: $showsShoppingInspector) {
                                    ShoppingList(model: model, compact: true)
                                        .inspectorColumnWidth(min: 300, ideal: 340, max: 380)
                                }
                        }
                    }
                }
                .bannered(session.model)
            }
        } else {
            NavigationSplitView {
                Sidebar(model: session.model, selection: $selection)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 300)
            } content: {
                RecipeList(model: session.model, type: typeFilter, search: search, selection: $recipeID) {
                    form = RecipeFormTarget(recipe: nil)
                }
                .navigationTitle(selection?.title ?? "")
                .navigationSplitViewColumnWidth(min: 320, ideal: 420, max: 520)
            } detail: {
                Group {
                    if let recipe = selectedRecipe, let model = session.model {
                        RecipeDetail(recipe: recipe, model: model)
                    } else if let model = session.model {
                        TodayView(model: model, type: typeFilter,
                                  openRecipe: { recipeID = $0 },
                                  openPantry: { selection = .pantry })
                    }
                }
                .bannered(session.model)
            }
        }
    }

    private var searchPrompt: String {
        switch selection {
        case .pantry: "Malzeme ara"
        case .shopping: "Listede ara"
        default: "Tarif veya malzeme ara"
        }
    }

    var body: some View {
        @Bindable var session = session
        layout
        .searchable(text: $search, prompt: searchPrompt)
        .toolbar {
            if showsRecipes {
                ToolbarItemGroup {
                    Button("Düzenle", systemImage: "pencil") { form = RecipeFormTarget(recipe: selectedRecipe) }
                        .disabled(selectedRecipe == nil)
                    Button("Sil", systemImage: "trash") { confirmsDelete = true }
                        .disabled(selectedRecipe == nil)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Yeni tarif", systemImage: "plus") { form = RecipeFormTarget(recipe: nil) }
                        .labelStyle(.titleAndIcon)
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                }
            } else if selection == .pantry {
                ToolbarItem {
                    Picker("Filtre", selection: $pantryFilter) {
                        ForEach(PantryFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pantry-filter")
                }
                ToolbarItem {
                    Toggle("Alışveriş listesi", systemImage: "cart", isOn: $showsShoppingInspector)
                        .accessibilityIdentifier("shopping-inspector-toggle")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Yeni malzeme", systemImage: "plus") { showsNewIngredient = true }
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                }
            }
        }
        .confirmationDialog("Tarifi sil?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                guard let id = recipeID, let model = session.model else { return }
                recipeID = nil
                Task { await model.deleteRecipe(id) }
            }
            Button("Vazgeç", role: .cancel) {}
        }
        .sheet(item: $form) { target in
            if let model = session.model {
                RecipeForm(model: model, recipe: target.recipe, demo: target.demo) { recipeID = $0 }
            }
        }
        .sheet(isPresented: $showsNewIngredient) {
            if let model = session.model {
                IngredientEditor(title: "Yeni malzeme") { name, category in
                    guard await model.addIngredient(name: name, category: category) != nil else {
                        let reason = model.message ?? "Malzeme eklenemedi"
                        model.message = nil
                        return reason
                    }
                    return nil
                }
            }
        }
        .onChange(of: selection) { recipeID = nil }
        #if DEBUG
        .task {
            let options = LaunchOptions(arguments: CommandLine.arguments)
            if options.showPantry { selection = .pantry }
            if options.showShopping { selection = .shopping }
            if options.shoppingInspector { selection = .pantry; showsShoppingInspector = true }
            if options.openForm && !options.formDemo { form = RecipeFormTarget(recipe: nil) }
        }
        .task(id: session.model?.ingredients.count) {
            // The demo form links a sample line, so it waits until the ingredients are loaded.
            let options = LaunchOptions(arguments: CommandLine.arguments)
            if options.openForm, options.formDemo, form == nil, session.model?.ingredients.isEmpty == false {
                form = RecipeFormTarget(recipe: nil, demo: true)
            }
        }
        .task(id: session.model?.shopping.count) {
            // `-checkFirst YES`: checks Maydanoz once the list is loaded (screenshots of the undo bar).
            guard LaunchOptions(arguments: CommandLine.arguments).checkFirst, let model = session.model,
                  let item = model.shopping.values.first(where: { !$0.removed && $0.ingredientId != nil }) else { return }
            await model.check(item.id)
        }
        .task(id: session.model?.recipes.count) {
            // `-selectRecipe <name>`: opens that recipe's page (screenshots).
            if recipeID == nil, let name = LaunchOptions(arguments: CommandLine.arguments).selectRecipe,
               let found = session.model?.recipes.values.first(where: { TurkishText.fold($0.name) == TurkishText.fold(name) }) {
                recipeID = found.id
            }
        }
        #endif
        .frame(minWidth: 1000, minHeight: 560)
        .sheet(isPresented: .constant(session.needsFolder)) {
            FolderSheet().environment(session)
        }
    }
}

private struct Sidebar: View {
    let model: AppModel?
    @Binding var selection: SidebarItem?

    var body: some View {
        let live = model?.ingredients.values.filter { !$0.deleted } ?? []
        let present = live.filter { model?.pantry[$0.id]?.present == true }.count
        let recipes = Array(model?.recipes.values ?? [:].values)
        List(selection: $selection) {
            Label("Tarifler", systemImage: "book")
                .badge(recipes.count)
                .tag(SidebarItem.recipes)
            Label("Kiler", systemImage: "basket")
                .badge(Text("\(present) / \(live.count)"))
                .tag(SidebarItem.pantry)
            Label("Alışveriş", systemImage: "cart")
                .badge(ShoppingRules.liveCount(model?.shopping ?? [:]))
                .tag(SidebarItem.shopping)
            Section("Tür") {
                ForEach(RecipeType.allCases, id: \.self) { type in
                    Label(type.title, systemImage: type.symbol)
                        .badge(recipes.filter { $0.type == type }.count)
                        .tag(SidebarItem.type(type))
                }
            }
        }
        .listStyle(.sidebar)
    }
}
#endif

extension View {
    /// The banners go on the main column, not across the whole window: a window-wide inset sits under the sidebar's
    /// transparent title bar and its text runs over the first sidebar rows.
    func bannered(_ model: AppModel?) -> some View {
        // Full size first: a short view (an empty state) would otherwise carry the banner down to its middle.
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
            if let model { Banners(model: model) }
        }
    }
}

/// Read-only reasons (one line per file) and the last message, under the toolbar.
struct Banners: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.readOnly.keys.sorted(), id: \.self) { path in
                banner("\(path): \(model.readOnly[path] ?? "")", tint: Palette.sumakWash, dismiss: nil)
            }
            if let message = model.message {
                banner(message, tint: Palette.pulbiberWash) { model.message = nil }
            }
        }
        #if os(iOS)
        // On iPhone the message goes by itself after a few seconds (read-only reasons stay).
        .task(id: model.message) {
            guard let shown = model.message else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, model.message == shown { model.message = nil }
        }
        #endif
    }

    private func banner(_ text: String, tint: Color, dismiss: (() -> Void)?) -> some View {
        HStack {
            Text(text).font(.callout)
            Spacer()
            if let dismiss {
                Button("Kapat", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        #if os(iOS)
        .background(tint, ignoresSafeAreaEdges: [])     // stays below the navigation bar, does not tint it
        #else
        .background(tint)
        #endif
        .accessibilityElement(children: .combine)
    }
}
