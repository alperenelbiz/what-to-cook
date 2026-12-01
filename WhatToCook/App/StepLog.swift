import Foundation

/// The file a step line names: its kind only, never its path.
nonisolated enum StepLogFile: Sendable, Equatable {
    case ingredients, pantry, shopping, recipe, image

    /// The kind of the folder file at `path` (relative to the folder), else nil.
    init?(path: String) {
        switch path {
        case FolderLayout.ingredientsName: self = .ingredients
        case FolderLayout.pantryName: self = .pantry
        case FolderLayout.shoppingName: self = .shopping
        default:
            if path.hasPrefix("\(FolderLayout.recipesFolder)/") { self = .recipe }
            else if path.hasPrefix("\(FolderLayout.imagesFolder)/") { self = .image }
            else { return nil }
        }
    }
}

/// One event of the app's steps, for the device run (Claude reads the lines over the cable). Values are counts,
/// durations and file kinds only: no recipe name, file content or folder path.
nonisolated enum StepLogEvent: Sendable, Equatable {
    /// The app's launch began.
    case launch
    /// A folder read ended: the data files and the recipes it found.
    case folderRead(files: Int, recipes: Int, ms: Int)
    /// The folder is gone or cannot be read.
    case folderMissing
    /// A known file of the folder is only an iCloud placeholder.
    case fileNotDownloaded(StepLogFile)
    /// A file that was only in iCloud is on the device now.
    case fileArrived(StepLogFile)
    /// The iPhone's background task around the model's flush began.
    case backgroundSaveStart
    /// Its time ran out before the flush ended.
    case backgroundSaveExpired
    /// The flush ended.
    case backgroundSaveEnd(ms: Int)
    /// The app went to the background.
    case background
    /// The app is active again after the background.
    case resume
}

/// The step log: one line per event, `wtc: <step>[ key=value]…`, to standard output on the iPhone only.
nonisolated enum StepLog {
    /// The line of `event`. Pure.
    static func line(_ event: StepLogEvent) -> String {
        let (step, pairs) = parts(event)
        return (["wtc: " + step] + pairs.map { "\($0.0)=\($0.1)" }).joined(separator: " ")
    }

    /// The lines are written on the iPhone only; the Mac's stdout stays as it was. `line(_:)` is shared and tested on the Mac.
    #if os(iOS)
    static let prints = true
    #else
    static let prints = false
    #endif

    /// Prints the line of `event` on the iPhone with one unbuffered write (a buffered `print` holds lines back on a
    /// pipe such as `devicectl --console`), from any thread.
    static func note(_ event: StepLogEvent) {
        guard prints else { return }
        write(line(event), to: .standardOutput)
    }

    /// One line to `handle`, never fatal: the throwing `write(contentsOf:)`, its error dropped; SIGPIPE is ignored first,
    /// so a console that went away gives EPIPE instead of killing the app.
    static func write(_ line: String, to handle: FileHandle) {
        _ = brokenPipeIgnored
        try? handle.write(contentsOf: Data((line + "\n").utf8))
    }

    private static let brokenPipeIgnored: Void = { _ = signal(SIGPIPE, SIG_IGN) }()

    private static func parts(_ event: StepLogEvent) -> (String, [(String, String)]) {
        switch event {
        case .launch: ("launch", [])
        case .folderRead(let files, let recipes, let ms):
            ("folder-read", [("files", count(files)), ("recipes", count(recipes)), ("ms", count(ms))])
        case .folderMissing: ("folder-missing", [])
        case .fileNotDownloaded(let file): ("file-not-downloaded", [("file", name(file))])
        case .fileArrived(let file): ("file-arrived", [("file", name(file))])
        case .backgroundSaveStart: ("background-save-start", [])
        case .backgroundSaveExpired: ("background-save-expired", [])
        case .backgroundSaveEnd(let ms): ("background-save-end", [("ms", count(ms))])
        case .background: ("background", [])
        case .resume: ("resume", [])
        }
    }

    private static func name(_ file: StepLogFile) -> String {
        switch file {
        case .ingredients: "ingredients"
        case .pantry: "pantry"
        case .shopping: "shopping"
        case .recipe: "recipe"
        case .image: "image"
        }
    }

    private static func count(_ n: Int) -> String { String(max(0, n)) }

    /// A `Duration` in whole milliseconds, for the call sites.
    static func milliseconds(_ duration: Duration) -> Int {
        let (s, attoseconds) = duration.components
        return Int(s) * 1000 + Int(attoseconds / 1_000_000_000_000_000)
    }
}
