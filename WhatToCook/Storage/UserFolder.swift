import Foundation

/// Where the recipe folder of this run is, and why.
nonisolated enum UserFolderChoice: Equatable, Sendable {
    /// `-store <root>`: `<root>/folder`.
    case testRoot(URL)
    /// A Debug build without `-store`: `Application Support/WhatToCook-Debug`.
    case debugLocal(URL)
    /// A chosen folder inside iCloud Drive.
    case iCloud(URL)
    /// A chosen folder anywhere else.
    case picked(URL)
    /// Nothing chosen yet: the first-run sheet decides.
    case none

    var url: URL? {
        switch self {
        case .testRoot(let url), .debugLocal(let url), .iCloud(let url), .picked(let url): url
        case .none: nil
        }
    }
}

/// Why the folder of the stored bookmark is not used. The first-run sheet says it; the bookmark is kept until a choice.
nonisolated enum LostUserFolder: Equatable, Sendable {
    /// The bookmark does not resolve; `path` is read from the bookmark itself.
    case gone(path: String)
    /// The bookmark resolves into a Trash.
    case inTrash(path: String)

    var sentence: String {
        switch self {
        case .gone(let path): "Tarif klasörün \(path) konumundaydı, artık yok. Yeniden seç ya da başka bir klasör seç."
        case .inTrash(let path): "Tarif klasörün Çöp Sepeti'nde (\(path)). Geri taşı ya da başka bir klasör seç."
        }
    }
}

/// What the folder sheet may do in this run. Made once at launch (`UserFolder.setup`).
nonisolated struct UserFolderSetup: Equatable, Sendable {
    /// The folder at launch; `.none` means the first-run sheet decides.
    var choice: UserFolderChoice
    /// The folder "iCloud Drive'ı kullan" puts `What to Cook` in; nil hides the button.
    var iCloudDrive: URL?
    /// True when the sheet may change the folder; the choice is then kept as a bookmark. False when the folder is fixed:
    /// a `-store` run without `-askFolder`, or a Debug build without `-store`.
    var canChoose: Bool
    /// A chosen folder must be inside this one (a Debug build with `-askFolder`: the store root). Nil: anywhere.
    var boundary: URL?
    /// The stored folder that is gone or in the Trash, when the sheet opens because of it.
    var lost: LostUserFolder? = nil
    /// False on the iPhone, which has no "iCloud Drive'ı kullan" button whatever drive is known (its folder in iCloud
    /// Drive is reached through "Klasör seç…"). `UserFolder.offersICloud` on this platform.
    var offersICloud = true

    /// The sheet shows "iCloud Drive'ı kullan": the folder can be chosen, the platform offers the button and a drive exists.
    var showsICloudButton: Bool { canChoose && offersICloud && iCloudDrive != nil }
}

nonisolated enum UserFolderError: LocalizedError, Equatable {
    /// This run's folder cannot be changed (`-store`, or a Debug build).
    case fixed
    /// A Debug build may keep its recipes only inside its store root.
    case outside(path: String)

    var errorDescription: String? {
        switch self {
        case .fixed: "Bu çalıştırma tarifleri sabit bir klasörde tutuyor."
        case .outside(let path): "Debug sürümü tarifleri yalnızca \(path) içinde tutar."
        }
    }
}

/// Where the recipe folder is. This is the safety boundary between a test or a Debug run and the owner's iCloud Drive:
/// - `-store <root>` (any build): `<root>/folder`, never anything else.
/// - A Debug build without `-store`: `Application Support/WhatToCook-Debug`, whatever bookmark is stored.
/// - A Release build without `-store`: the stored bookmark's folder when it resolves; else `.none`.
/// - `-askFolder` (Debug, with `-store`): as a Release build, but only a folder inside the store root counts, and
///   "iCloud Drive'ı kullan" uses `<root>/icloud` instead of iCloud Drive.
nonisolated enum UserFolder {
    #if os(macOS)
    private static let createOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
    private static let resolveOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private static let createOptions: URL.BookmarkCreationOptions = []
    private static let resolveOptions: URL.BookmarkResolutionOptions = []
    #endif

    /// The folder name that "iCloud Drive'ı kullan" makes in iCloud Drive.
    static let folderName = "What to Cook"

    /// The Debug build's folder name under Application Support.
    static let debugFolderName = "WhatToCook-Debug"

    /// The folder of a `-store <root>` run: `<root>/folder`. Such a run never keeps its files anywhere else.
    static func testFolder(_ root: URL) -> URL { root.appending(path: "folder") }

    static func resolve(storeRoot: URL?, isDebugBuild: Bool, bookmark: Data?, iCloudDrive: URL?,
                        askFolder: Bool = false, trash: URL? = userTrash) -> UserFolderChoice {
        if let storeRoot {
            guard isDebugBuild, askFolder else { return .testRoot(testFolder(storeRoot)) }
            guard let choice = chosen(bookmark, iCloudDrive: iCloudDrive, trash: trash), let url = choice.url,
                  isInside(url, storeRoot) else { return .none }
            return choice
        }
        if isDebugBuild { return .debugLocal(debugLocalFolder) }
        return chosen(bookmark, iCloudDrive: iCloudDrive, trash: trash) ?? .none
    }

    /// The Mac offers "iCloud Drive'ı kullan"; the iPhone does not.
    static var offersICloud: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// The setup of a run. `iCloudDrive` is called only in a Release build without `-store`; `-askFolder` gets
    /// `<root>/icloud` as its stand-in, so a test never reaches the real iCloud Drive. `offersICloud` is the platform's
    /// rule (a parameter so the Mac's unit tests pin the iPhone's case too).
    static func setup(storeRoot: URL?, isDebugBuild: Bool, askFolder: Bool, bookmark: Data?, trash: URL? = userTrash,
                      offersICloud: Bool = UserFolder.offersICloud, iCloudDrive: () -> URL?) -> UserFolderSetup {
        var setup = baseSetup(storeRoot: storeRoot, isDebugBuild: isDebugBuild, askFolder: askFolder,
                              bookmark: bookmark, trash: trash, iCloudDrive: iCloudDrive)
        setup.offersICloud = offersICloud
        return setup
    }

    private static func baseSetup(storeRoot: URL?, isDebugBuild: Bool, askFolder: Bool, bookmark: Data?, trash: URL?,
                                  iCloudDrive: () -> URL?) -> UserFolderSetup {
        if let storeRoot, isDebugBuild, askFolder {
            let drive = storeRoot.appending(path: "icloud")
            let choice = resolve(storeRoot: storeRoot, isDebugBuild: true, bookmark: bookmark, iCloudDrive: drive,
                                 askFolder: true, trash: trash)
            return UserFolderSetup(choice: choice, iCloudDrive: drive, canChoose: true, boundary: storeRoot,
                                   lost: choice == .none ? lostFolder(bookmark, trash: trash) : nil)
        }
        if storeRoot == nil, !isDebugBuild {
            let drive = iCloudDrive()
            let choice = resolve(storeRoot: nil, isDebugBuild: false, bookmark: bookmark, iCloudDrive: drive, trash: trash)
            return UserFolderSetup(choice: choice, iCloudDrive: drive, canChoose: true, boundary: nil,
                                   lost: choice == .none ? lostFolder(bookmark, trash: trash) : nil)
        }
        let choice = resolve(storeRoot: storeRoot, isDebugBuild: isDebugBuild, bookmark: nil, iCloudDrive: nil)
        return UserFolderSetup(choice: choice, iCloudDrive: nil, canChoose: false, boundary: nil)
    }

    /// The bookmark's folder, as `.iCloud` when it is inside `iCloudDrive`, else `.picked`. Nil when it does not resolve,
    /// and when it resolves into a Trash.
    private static func chosen(_ bookmark: Data?, iCloudDrive: URL?, trash: URL?) -> UserFolderChoice? {
        guard let bookmark, let url = url(fromBookmark: bookmark)?.url, !isInTrash(url, trash: trash) else { return nil }
        if let iCloudDrive, isInside(url, iCloudDrive) { return .iCloud(url) }
        return .picked(url)
    }

    /// Why a stored bookmark gives no folder: it resolves into a Trash, or it does not resolve (its path is read from the
    /// bookmark data). Nil without a bookmark, when it resolves elsewhere, or when its data cannot be read.
    static func lostFolder(_ bookmark: Data?, trash: URL?) -> LostUserFolder? {
        guard let bookmark else { return nil }
        if let url = url(fromBookmark: bookmark)?.url {
            return isInTrash(url, trash: trash) ? .inTrash(path: url.path) : nil
        }
        return path(ofBookmark: bookmark).map { .gone(path: $0) }
    }

    /// The path a bookmark was made for, read from the bookmark data without resolving it (so also for a folder that is gone).
    static func path(ofBookmark data: Data) -> String? {
        URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
    }

    /// The user's Trash folder (nil where there is none).
    static var userTrash: URL? {
        try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
    }

    /// True when `url` is inside `trash`, or inside any folder named `.Trash` (iCloud Drive's) or `.Trashes` (a volume's).
    static func isInTrash(_ url: URL, trash: URL?) -> Bool {
        if let trash, isInside(url, trash) { return true }
        return url.standardizedFileURL.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// A Debug build's folder without `-store`, also when this code runs in a Release build (it then never returns it).
    static var debugLocalFolder: URL {
        URL.applicationSupportDirectory.appending(path: debugFolderName, directoryHint: .isDirectory)
    }

    /// `~/Library/Mobile Documents/com~apple~CloudDocs` when that folder exists (the Mac build has no sandbox). Nil on
    /// the iPhone: there iCloud Drive is reached through "Klasör seç…". Only a Release build calls it.
    static func iCloudDriveRoot() -> URL? {
        #if os(macOS)
        let drive = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: drive.path, isDirectory: &isDirectory) && isDirectory.boolValue ? drive : nil
        #else
        return nil
        #endif
    }

    static func defaultICloudFolder(in drive: URL) -> URL {
        drive.appending(path: folderName)
    }

    /// A security-scoped bookmark on the Mac, a plain one on the iPhone. Make it while access to `url` is started.
    static func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// The folder of a bookmark; `stale` says it should be made again. Nil when it does not resolve (the folder is gone).
    static func url(fromBookmark data: Data) -> (url: URL, stale: Bool)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolveOptions, relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        return (url, stale)
    }

    /// The path components of `url` after `..` and links are resolved. `/private/var`, `/private/tmp` and `/private/etc`
    /// count as `/var`, `/tmp` and `/etc` (Foundation strips `/private` only from a path that exists).
    static func pathComponents(_ url: URL) -> [String] {
        var parts = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        if parts.count > 2, parts[0] == "/", parts[1] == "private", ["var", "tmp", "etc"].contains(parts[2]) {
            parts.remove(at: 1)
        }
        return parts
    }

    /// True when `url` is `folder` or inside it, by whole folder names, by the rule of `pathComponents`. A path that
    /// differs only in case counts as outside: the check fails closed.
    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let inner = pathComponents(url), outer = pathComponents(folder)
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }

    /// True when both name one folder, by the rule of `isInside`.
    static func isSameFolder(_ a: URL, _ b: URL) -> Bool { isInside(a, b) && isInside(b, a) }
}
