#if os(iOS)
import SwiftUI

/// The iPhone's root: a floating tab bar (Tarifler, Kiler, Alışveriş and the separate search button), a
/// `NavigationStack` per tab. Kiler and Alışveriş show the pages they have on the Mac until their own iPhone pages land.
struct PhoneRootView: View {
    @Environment(AppSession.self) private var session
    @State private var tab: PhoneTab
    @State private var search = ""
    @State private var recipeType: RecipeType?
    @State private var recipeID: String?
    @State private var form: RecipeFormTarget?
    @State private var showsSettings = false
    @State private var showsNewIngredient = false
    @State private var pantryFilter = PantryFilter.all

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
                NavigationStack { recipes(model) }
            }
            Tab("Kiler", systemImage: "basket", value: PhoneTab.pantry) {
                NavigationStack { pantry(model) }
            }
            Tab("Alışveriş", systemImage: "cart", value: PhoneTab.shopping) {
                NavigationStack { shopping(model) }
            }
            .badge(PhoneTabs.badge(.shopping, shopping: model?.shopping ?? [:]))
            // The system draws it as the separate search button; its field is the TabView's `.searchable`.
            Tab("Ara", systemImage: "magnifyingglass", value: PhoneTab.search, role: .search) {
                NavigationStack { found(model) }
            }
        }
        .tint(Palette.pulbiber)
        // One field for every tab, as on the Mac: it filters the tab on show (the search tab's own field is this one).
        .searchable(text: $search, prompt: searchPrompt)
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .bannered(model)
        .sheet(isPresented: $showsSettings) {
            SettingsView().environment(session)
        }
        .sheet(item: $form) { target in
            if let model {
                RecipeForm(model: model, recipe: target.recipe, demo: target.demo) { recipeID = $0 }
            }
        }
        .sheet(isPresented: .constant(session.needsFolder)) {
            FolderSheet().environment(session)
        }
        #if DEBUG
        .task {
            if LaunchOptions(arguments: CommandLine.arguments).openForm { form = RecipeFormTarget(recipe: nil) }
        }
        #endif
    }

    private var searchPrompt: String {
        switch tab {
        case .pantry: "Malzeme ara"
        case .shopping: "Listede ara"
        case .recipes, .search: "Tarif veya malzeme ara"
        }
    }

    // MARK: Tabs

    private func recipes(_ model: AppModel?) -> some View {
        RecipeList(model: model, type: recipeType, search: search, selection: $recipeID) {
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
        .recipePage(model, id: $recipeID)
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
            PantryView(model: model, search: search, filter: pantryFilter, showsNewIngredient: $showsNewIngredient)
                .navigationTitle("Kiler")
        }
    }

    @ViewBuilder private func shopping(_ model: AppModel?) -> some View {
        if let model {
            ShoppingPage(model: model, search: search)
                .navigationTitle("Alışveriş")
        }
    }

    private func found(_ model: AppModel?) -> some View {
        RecipeList(model: model, type: nil, search: search, selection: $recipeID) {
            form = RecipeFormTarget(recipe: nil)
        }
        .navigationTitle("Ara")
        .recipePage(model, id: $recipeID)
    }
}

private extension View {
    /// A tap on a recipe row opens its page (the iPhone's own page layout arrives with its task).
    func recipePage(_ model: AppModel?, id: Binding<String?>) -> some View {
        navigationDestination(item: id) { id in
            if let recipe = model?.recipes[id], let model {
                RecipeDetail(recipe: recipe, model: model)
            }
        }
    }
}
#endif
