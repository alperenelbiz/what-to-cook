import SwiftUI

@main
struct WhatToCookApp: App {
    @State private var session: AppSession?

    init() {
        // The unit tests run inside the app: there it opens no folder.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        _session = State(initialValue: AppSession(options: LaunchOptions(arguments: CommandLine.arguments)))
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                RootView()
                    .environment(session)
                    .task {
                        await session.start()
                        #if DEBUG && os(macOS)
                        await DebugSnapshot.runIfAsked(LaunchOptions(arguments: CommandLine.arguments))
                        #endif
                    }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 800)
        #endif
        #if os(macOS)
        Settings {
            if let session {
                SettingsView().environment(session)
            }
        }
        .windowResizability(.contentSize)
        #endif
    }
}
