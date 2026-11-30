import Foundation

/// Launch flags for development and checks. Every flag takes a value, because macOS opens a
/// lone trailing argument as a file and shows no window. A flag without a value is ignored.
nonisolated struct LaunchOptions: Sendable {
    /// `-store <root>`: the app's folder is `<root>/folder` instead of the default one.
    var storeRoot: URL?
    /// `-askFolder YES` (DEBUG, with `-store`): the first-run folder sheet is shown although the run has a test root.
    var askFolder = false
    /// `-snapshot <file.png>` (DEBUG, Mac): writes a picture of the window a few seconds after launch and quits.
    var snapshot: URL?
    /// `-appearance light|dark` (DEBUG, Mac): forces the appearance, for screenshots.
    var appearance: String?
    /// `-selectRecipe <name>` (DEBUG): opens that recipe's page at launch, for screenshots.
    var selectRecipe: String?

    init(arguments: [String]) {
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        storeRoot = value("-store").map { URL(fileURLWithPath: $0) }
        askFolder = value("-askFolder") == "YES"
        snapshot = value("-snapshot").map { URL(fileURLWithPath: $0) }
        appearance = value("-appearance")
        selectRecipe = value("-selectRecipe")
    }
}
