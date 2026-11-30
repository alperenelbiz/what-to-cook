import SwiftUI

@main
struct WhatToCookApp: App {
    @State private var session: AppSession?
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    #endif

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
                        #if os(macOS)
                        appDelegate.session = session
                        #endif
                        await session.start()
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

#if os(macOS)
/// Quitting waits until every queued write is done (at most 10 s), so the last change reaches the file.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var session: AppSession?
    /// True from the first answer to a `.terminateLater` until the app quits: it is answered once.
    private var answered = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        switch LaunchOptions(arguments: CommandLine.arguments).appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        if let size = LaunchOptions(arguments: CommandLine.arguments).windowSize {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
            }
        }
        #endif
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = session?.model, model.hasPendingWork else { return .terminateNow }
        answered = false
        Task {
            await model.flush()
            answer(sender)
        }
        // A write that hangs (a coordinated write waiting for iCloud) must not keep the app from quitting.
        Task {
            try? await Task.sleep(for: .seconds(10))
            answer(sender)
        }
        return .terminateLater
    }

    private func answer(_ sender: NSApplication) {
        guard !answered else { return }
        answered = true
        sender.reply(toApplicationShouldTerminate: true)
    }
}
#endif
