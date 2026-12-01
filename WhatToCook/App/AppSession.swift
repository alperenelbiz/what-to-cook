import Foundation
import Observation

/// Which folder the app uses and the model on it. Made once at launch; the folder sheet changes the folder.
@MainActor @Observable
final class AppSession {
    let setup: UserFolderSetup
    /// True until a folder is chosen: the folder sheet is open and cannot be closed.
    private(set) var needsFolder: Bool
    /// The sheet opened from Settings ("Klasörü değiştir…").
    var showsFolderSheet = false
    private(set) var folder: URL?
    private(set) var model: AppModel?

    @ObservationIgnored private let bookmarkFile: URL?
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var accessed: URL?

    nonisolated static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private nonisolated static let bookmarkKey = "userFolderBookmark"

    init(options: LaunchOptions) {
        StepLog.note(.launch)
        // A `-store` run keeps its bookmark in its own root, never in the app's preferences.
        let file = options.storeRoot?.appending(path: "folder-bookmark")
        bookmarkFile = file
        let bookmark = file.map { try? Data(contentsOf: $0) } ?? UserDefaults.standard.data(forKey: Self.bookmarkKey)
        setup = UserFolder.setup(storeRoot: options.storeRoot, isDebugBuild: Self.isDebugBuild,
                                 askFolder: options.askFolder, bookmark: bookmark,
                                 iCloudDrive: { Self.isDebugBuild ? nil : UserFolder.iCloudDriveRoot() })
        needsFolder = setup.choice == .none
        folder = setup.choice.url
        let started = Self.prepare(setup, bookmark: bookmark, save: { [weak self] data in try? self?.store(data) })
        accessed = started
    }

    private func readBookmark() -> Data? {
        bookmarkFile.map { try? Data(contentsOf: $0) } ?? UserDefaults.standard.data(forKey: Self.bookmarkKey)
    }

    private func store(_ data: Data) throws {
        if let bookmarkFile {
            try data.write(to: bookmarkFile)
        } else {
            UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        }
    }

    /// Only the Debug folder and the `-store` folder are made here; a folder the user picked is never made.
    /// Returns the folder whose security-scoped access it started (the session stops it when the folder changes).
    private nonisolated static func prepare(_ setup: UserFolderSetup, bookmark: Data?, save: (Data) -> Void) -> URL? {
        switch setup.choice {
        case .testRoot(let folder), .debugLocal(let folder):
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        case .iCloud(let folder), .picked(let folder):
            let started = folder.startAccessingSecurityScopedResource()
            if let bookmark, UserFolder.url(fromBookmark: bookmark)?.stale == true,
               let fresh = try? UserFolder.bookmark(for: folder) {
                save(fresh)
            }
            return started ? folder : nil
        case .none:
            break
        }
        return nil
    }

    /// Loads the folder of the launch, if there is one.
    func start() async {
        guard model == nil, let folder else { return }
        await activate(folder)
    }

    private func activate(_ folder: URL) async {
        watching?.cancel()
        // Image versions start at 0 again for the new model: no thumbnail of the old one may be shown for them.
        ThumbnailCache.shared.removeAll()
        #if DEBUG
        let undoSeconds = LaunchOptions(arguments: CommandLine.arguments).undoSeconds
        let next = undoSeconds.map { AppModel(store: FolderStore(folder: folder), undoWindow: .seconds($0)) }
            ?? AppModel(store: FolderStore(folder: folder))
        #else
        let next = AppModel(store: FolderStore(folder: folder))
        #endif
        self.folder = folder
        model = next
        await next.load()
        watching = Task { await next.watch() }
    }

    // MARK: Choosing

    /// "iCloud Drive'ı kullan": makes `What to Cook` in iCloud Drive (with `-askFolder`, in the stand-in) when it is not there.
    func useICloudDrive() async throws {
        guard setup.showsICloudButton, let drive = setup.iCloudDrive else { throw UserFolderError.fixed }
        try await use(UserFolder.defaultICloudFolder(in: drive), making: true)
    }

    /// "Klasör seç…": the folder exists; nothing is copied or moved into it.
    func useFolder(_ folder: URL) async throws {
        try await use(folder, making: false)
    }

    private func use(_ folder: URL, making: Bool) async throws {
        guard setup.canChoose else { throw UserFolderError.fixed }
        if let boundary = setup.boundary, !UserFolder.isInside(folder, boundary) {
            throw UserFolderError.outside(path: boundary.path)
        }
        let accessing = folder.startAccessingSecurityScopedResource()
        do {
            if making { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            try store(UserFolder.bookmark(for: folder))
        } catch {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            throw error
        }
        if let accessed { accessed.stopAccessingSecurityScopedResource() }
        accessed = accessing ? folder : nil
        needsFolder = false
        showsFolderSheet = false
        await activate(folder)
    }
}
