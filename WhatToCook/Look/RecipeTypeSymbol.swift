import Foundation

extension RecipeType {
    /// The SF Symbol of the type: one distinct symbol per type, used in the sidebar, on the recipe page and as the
    /// placeholder of a recipe without a photo.
    nonisolated var symbol: String {
        switch self {
        case .soup: "cup.and.heat.waves"
        case .main: "frying.pan"
        case .starter: "flame"
        case .salad: "leaf"
        case .dessert: "birthday.cake"
        case .breakfast: "sunrise"
        case .other: "fork.knife"
        }
    }
}
