#if os(iOS)
import SwiftUI

/// The iPhone's root: a floating tab bar (Tarifler, Kiler, Alışveriş and the separate search button), a
/// `NavigationStack` per tab. Kiler and Alışveriş each have their own search field that filters only that tab.
struct PhoneRootView: View {
    @Environment(AppSession.self) private var session
    @State private var tab: PhoneTab
    /// The search tab's text: only Ara uses it.
    @State private var search = ""
    @State private var recipeType: RecipeType?
    /// The recipe open in each tab's own stack.
    @State private var recipeID: String?
    @State private var foundID: String?
    @State private var form: RecipeFormTarget?
    @State private var showsSettings = false
    @State private var showsNewIngredient = false
    @State private var pantryFilter = PantryFilter.all
    /// Kiler's and Alışveriş's own search texts (the Ara tab's `search` is separate).
    @State private var pantrySearch = ""
    @State private var shoppingSearch = ""

    init() {
        var start = PhoneTab.recipes
        #if DEBUG
        let options = LaunchOptions(arguments: CommandLine.arguments)
        if let named = options.tab.flatMap(PhoneTabs.tab(named:)) { start = named }
        if options.showPantry { start = .pantry }
        if options.showShopping { start = .shopping }
        #endif
        _tab = State(initialValue: start)
    }

    var body: some View {
        let model = session.model
        TabView(selection: $tab) {
            Tab("Tarifler", systemImage: "book", value: PhoneTab.recipes) {
                NavigationStack { recipes(model).bannered(model) }
            }
            Tab("Kiler", systemImage: "basket", value: PhoneTab.pantry) {
                NavigationStack { pantry(model).bannered(model) }
            }
            Tab("Alışveriş", systemImage: "cart", value: PhoneTab.shopping) {
                NavigationStack { shopping(model).bannered(model) }
            }
            .badge(PhoneTabs.badge(.shopping, shopping: model?.shopping ?? [:]))
            // The system draws it as the separate search button; its field lives in this tab's own content.
            Tab("Ara", systemImage: "magnifyingglass", value: PhoneTab.search, role: .search) {
                NavigationStack { found(model).bannered(model) }
                    .searchable(text: $search, prompt: "Tarif veya malzeme ara")
                    .searchPresentationToolbarBehavior(.avoidHidingContent)
            }
        }
        .tint(Palette.pulbiber)
        // Selecting the search tab opens its field (the field itself lives in that tab's stack).
        .tabViewSearchActivation(.searchTabSelection)
        // A page whose recipe is gone (deleted here, on another device, or the folder changed) goes back to its list.
        .onChange(of: session.model?.recipes.keys.sorted()) {
            if let id = recipeID, session.model?.recipes[id] == nil { recipeID = nil }
            if let id = foundID, session.model?.recipes[id] == nil { foundID = nil }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView().environment(session)
        }
        .sheet(item: $form) { target in
            if let model {
                RecipeForm(model: model, recipe: target.recipe, demo: target.demo) {
                    // The form covers the tab it was opened from: show the saved recipe on that tab's stack.
                    if tab == .search { foundID = $0 } else { recipeID = $0 }
                }
            }
        }
        .sheet(isPresented: $showsNewIngredient) {
            if let model {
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
        .sheet(isPresented: .constant(session.needsFolder)) {
            FolderSheet().environment(session)
        }
        #if DEBUG
        .task {
            let options = LaunchOptions(arguments: CommandLine.arguments)
            if options.openForm && !options.formDemo { form = RecipeFormTarget(recipe: nil) }
        }
        .task(id: session.model?.ingredients.count) {
            // The demo form links a sample line, so it waits until the ingredients are loaded.
            let options = LaunchOptions(arguments: CommandLine.arguments)
            if options.openForm, options.formDemo, form == nil, session.model?.ingredients.isEmpty == false {
                form = RecipeFormTarget(recipe: nil, demo: true)
            }
        }
        #endif
    }

    // MARK: Tabs

    private func recipes(_ model: AppModel?) -> some View {
        RecipeList(model: model, type: recipeType, search: "", selection: $recipeID) {
            form = RecipeFormTarget(recipe: nil)
        }
        .navigationTitle(recipeType?.title ?? "Tarifler")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Ayarlar", systemImage: "gearshape") { showsSettings = true }
                    .accessibilityIdentifier("settings")
            }
            ToolbarItem(placement: .topBarTrailing) { typeMenu }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Yeni tarif", systemImage: "plus") { form = RecipeFormTarget(recipe: nil) }
                    .accessibilityIdentifier("new-recipe")
            }
        }
        .recipePage(model, id: $recipeID) { form = RecipeFormTarget(recipe: $0) }
    }

    /// "Tümü" and every recipe type, each with its symbol; the filled icon says a filter is on.
    private var typeMenu: some View {
        Menu {
            Picker("Tür", selection: $recipeType) {
                Label("Tümü", systemImage: "square.grid.2x2").tag(RecipeType?.none)
                ForEach(RecipeType.allCases, id: \.self) { type in
                    Label(type.title, systemImage: type.symbol).tag(RecipeType?.some(type))
                }
            }
        } label: {
            Label("Tür", systemImage: recipeType == nil
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityIdentifier("type-menu")
    }

    @ViewBuilder private func pantry(_ model: AppModel?) -> some View {
        if let model {
            PhonePantryList(model: model, search: pantrySearch, filter: $pantryFilter,
                            showsNewIngredient: $showsNewIngredient)
                .navigationTitle("Kiler")
                .searchable(text: $pantrySearch, prompt: "Malzeme ara")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Yeni malzeme", systemImage: "plus") { showsNewIngredient = true }
                            .accessibilityIdentifier("new-ingredient")
                    }
                }
        }
    }

    @ViewBuilder private func shopping(_ model: AppModel?) -> some View {
        if let model {
            ShoppingPage(model: model, search: shoppingSearch)
                .navigationTitle("Alışveriş")
                .searchable(text: $shoppingSearch, prompt: "Listede ara")
        }
    }

    private func found(_ model: AppModel?) -> some View {
        RecipeList(model: model, type: nil, search: search, selection: $foundID) {
            form = RecipeFormTarget(recipe: nil)
        }
        .navigationTitle("Ara")
        .recipePage(model, id: $foundID) { form = RecipeFormTarget(recipe: $0) }
    }
}

private extension View {
    /// A tap on a recipe row opens its page: the stacked page with the floating button, and a menu to edit or delete.
    func recipePage(_ model: AppModel?, id: Binding<String?>, edit: @escaping (Recipe) -> Void) -> some View {
        navigationDestination(item: id) { rid in
            if let recipe = model?.recipes[rid], let model {
                PhoneRecipePage(recipe: recipe, model: model, edit: edit) { id.wrappedValue = nil }
            }
        }
    }
}

/// `RecipeDetail` with the iPhone toolbar: a menu with "Düzenle" and "Sil" (confirmation, then back to the list).
private struct PhoneRecipePage: View {
    let recipe: Recipe
    let model: AppModel
    let edit: (Recipe) -> Void
    let close: () -> Void
    @State private var confirmsDelete = false

    var body: some View {
        RecipeDetail(recipe: recipe, model: model)
            .bannered(model)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Düzenle", systemImage: "pencil") { edit(recipe) }
                        Button("Sil", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    } label: {
                        Label("Tarif menüsü", systemImage: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("recipe-menu")
                }
            }
            .confirmationDialog("Tarifi sil?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    let id = recipe.id
                    close()
                    Task { await model.deleteRecipe(id) }
                }
                Button("Vazgeç", role: .cancel) {}
            }
    }
}
#endif
