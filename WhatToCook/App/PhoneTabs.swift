import Foundation

/// The iPhone's tabs. `search` is the system's separate search button (`Tab(role: .search)`).
nonisolated enum PhoneTab: Hashable, Sendable {
    case recipes, pantry, shopping, search
}

/// The pure side of the tab bar: what each tab shows besides its title.
nonisolated enum PhoneTabs {
    /// The tab's count badge: the live shopping items on Alışveriş, nothing elsewhere.
    static func badge(_ tab: PhoneTab, shopping: [String: ShoppingItem]) -> Int {
        tab == .shopping ? ShoppingRules.liveCount(shopping) : 0
    }

    /// The tab a DEBUG `-tab` flag names (`recipes`, `pantry`, `shopping`, `search`), for screenshots.
    static func tab(named name: String) -> PhoneTab? {
        switch name {
        case "recipes": .recipes
        case "pantry": .pantry
        case "shopping": .shopping
        case "search": .search
        default: nil
        }
    }
}
