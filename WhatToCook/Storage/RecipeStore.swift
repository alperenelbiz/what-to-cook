import Foundation

/// Everything one load read from the store.
nonisolated struct StoreSnapshot: Sendable, Equatable {
    var ingredients: IngredientsFile
    var pantry: PantryFile
    var shopping: ShoppingFile
    /// Recipes by id.
    var recipes: [String: Recipe]
    /// The files this run must not write, by path relative to the folder (`pantry.json`, `shopping.json`, `recipes/<id>.json`), with the
    /// Turkish reason shown to the user (`ReadOnlyReason`). A read-only entry file loads as empty; a read-only recipe
    /// is left out of `recipes`.
    var readOnly: [String: String]
    /// The conflict backups this load wrote, by path relative to the folder (`recipes/<id>.conflict-….json`): two
    /// devices changed a recipe offline, the newest was kept and the others saved beside it. The app says so once.
    var conflictBackups: [String]

    init(ingredients: IngredientsFile = IngredientsFile(), pantry: PantryFile = PantryFile(),
         shopping: ShoppingFile = ShoppingFile(), recipes: [String: Recipe] = [:], readOnly: [String: String] = [:],
         conflictBackups: [String] = []) {
        self.ingredients = ingredients; self.pantry = pantry; self.shopping = shopping; self.recipes = recipes
        self.readOnly = readOnly
        self.conflictBackups = conflictBackups
    }
}

/// All file access of the app (spec 7.3). A CloudKit store would implement the same protocol.
nonisolated protocol RecipeStore: Sendable {
    func load() async throws -> StoreSnapshot
    /// Merges `file` with the file on disk, writes the result and returns it (spec 7.2, merge-before-write).
    func saveIngredients(_ file: IngredientsFile) async throws -> IngredientsFile
    /// Merges `file` with the file on disk, writes the result and returns it (spec 7.2, merge-before-write).
    func savePantry(_ file: PantryFile) async throws -> PantryFile
    /// Merges `file` with the file on disk, writes the result and returns it (spec 7.2, merge-before-write).
    func saveShopping(_ file: ShoppingFile) async throws -> ShoppingFile
    func saveRecipe(_ recipe: Recipe) async throws
    /// Removes the recipe's file and its photo.
    func deleteRecipe(id: String) async throws
    /// Writes already-scaled JPEG data as the recipe's photo; returns the file name for `Recipe.image`.
    func saveImage(_ jpeg: Data, recipeId: String) async throws -> String
    /// Where the photo of that file name is.
    func imageURL(_ name: String) -> URL
    /// The path, relative to the folder, of each data file that changed on disk (`pantry.json`, `recipes/<id>.json`).
    func changes() -> AsyncStream<String>
}

/// The Turkish reasons of `StoreSnapshot.readOnly`.
nonisolated enum ReadOnlyReason {
    static let unreadable = "Bu dosya okunamadı"
    static let newerVersion = "Bu dosya daha yeni bir sürümle yazılmış"
    static let notDownloaded = "iCloud'dan henüz inmedi"
}

/// The names of the folder (spec 7.2).
nonisolated enum FolderLayout {
    static let ingredientsName = "ingredients.json"
    static let pantryName = "pantry.json"
    static let shoppingName = "shopping.json"
    static let recipesFolder = "recipes"
    static let imagesFolder = "images"

    /// The highest file `version` this build reads and writes.
    static let fileVersion = 1

    /// The recipe whose file this is: `<id>.json` with a plain id. A conflict backup (`<id>.conflict-….json`), a hidden
    /// file and any other file are not recipe files.
    static func recipeID(ofFileNamed name: String) -> String? {
        guard name.hasSuffix(".json") else { return nil }
        let id = String(name.dropLast(".json".count))
        guard isPlainName(id), !id.contains(".conflict-") else { return nil }
        return id
    }

    /// One file name inside one folder: not empty, not hidden (no leading `.`), no `/`.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
    }

    static func recipePath(_ id: String) -> String { "\(recipesFolder)/\(id).json" }
}
