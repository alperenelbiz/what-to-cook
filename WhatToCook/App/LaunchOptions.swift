import Foundation

/// Launch flags for development and checks. Every flag takes a value, because macOS opens a
/// lone trailing argument as a file and shows no window. A flag without a value is ignored.
nonisolated struct LaunchOptions: Sendable {
    /// `-store <root>`: the app's folder is `<root>/folder` instead of the default one.
    var storeRoot: URL?
    /// `-askFolder YES` (DEBUG, with `-store`): the first-run folder sheet is shown although the run has a test root.
    var askFolder = false
    /// `-selectRecipe <name>` (DEBUG): opens that recipe's page at launch, for screenshots.
    var selectRecipe: String?
    /// `-showPantry YES` (DEBUG): starts on Kiler, for screenshots.
    var showPantry = false
    /// `-showShopping YES` (DEBUG): starts on Alışveriş, for screenshots.
    var showShopping = false
    /// `-shoppingInspector YES` (DEBUG): starts on Kiler with the shopping inspector open, for screenshots.
    var shoppingInspector = false
    /// `-undoSeconds 60` (DEBUG): how long the "Geri al" bar stays, so it can be captured.
    var undoSeconds: Double?
    /// `-checkFirst YES` (DEBUG, with `-showShopping`): checks the first row at launch, for screenshots of the bar.
    var checkFirst = false
    /// `-openForm YES` (DEBUG): opens the new-recipe form at launch, for screenshots.
    var openForm = false
    /// `-formDemo YES` (DEBUG, with `-openForm`): the form opens with sample lines and steps.
    var formDemo = false
    /// `-appearance light|dark` (DEBUG): forces one appearance, so both can be checked whatever the system uses.
    var appearance: String?
    /// `-tab recipes|pantry|shopping|search` (DEBUG, iPhone): the tab to start on, for screenshots.
    var tab: String?
    /// `-windowSize 1600x1000` (DEBUG): the main window's size, for screenshots at a given width.
    var windowSize: CGSize?

    init(arguments: [String]) {
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        storeRoot = value("-store").map { URL(fileURLWithPath: $0) }
        askFolder = value("-askFolder") == "YES"
        selectRecipe = value("-selectRecipe")
        showPantry = value("-showPantry") == "YES"
        showShopping = value("-showShopping") == "YES"
        shoppingInspector = value("-shoppingInspector") == "YES"
        undoSeconds = value("-undoSeconds").flatMap(Double.init)
        checkFirst = value("-checkFirst") == "YES"
        openForm = value("-openForm") == "YES"
        formDemo = value("-formDemo") == "YES"
        appearance = value("-appearance")
        tab = value("-tab")
        windowSize = value("-windowSize").flatMap { text in
            let parts = text.split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
        }
    }
}
