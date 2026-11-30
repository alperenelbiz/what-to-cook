import SwiftUI

@main
struct WhatToCookApp: App {
    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    @State private var gate = ScenePhaseGate()
    #endif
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
                    #if DEBUG && os(iOS)
                    .preferredColorScheme(Self.debugColorScheme)
                    #endif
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
        #if os(iOS)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                gate.wentToBackground()
                guard let model = session?.model else { return }
                model.sceneWentToBackground()
                // The task begins here, in this turn, before any hop; it ends when the queued writes end, or when the
                // time runs out first (a change may then be lost; the next launch reads the files).
                let saving = Self.beginBackgroundSave()
                Task {
                    await model.flush()
                    saving.finish()
                }
            case .active:
                // Only the return from the background reads again (not the launch, not an inactive blip).
                if gate.becameActive(), let model = session?.model {
                    Task { await model.sceneBecameActive() }
                }
            default:
                break
            }
        }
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

#if os(iOS)
extension WhatToCookApp {
    #if DEBUG
    /// `-appearance light|dark` forces one appearance, so both can be checked whatever the simulator uses.
    fileprivate static var debugColorScheme: ColorScheme? {
        switch LaunchOptions(arguments: CommandLine.arguments).appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
    #endif

    /// A background task named "Tarifleri kaydet" around the model's flush, begun synchronously. Both closures run on the
    /// main actor: `begin` runs `start` at once on its caller's, and iOS calls the expiration handler on the main thread.
    fileprivate static func beginBackgroundSave() -> BackgroundSave.Session {
        let began = ContinuousClock.now
        return BackgroundSave.begin(
            start: { expiration in
                MainActor.assumeIsolated {
                    StepLog.note(.backgroundSaveStart)
                    return UIApplication.shared.beginBackgroundTask(withName: "Tarifleri kaydet", expirationHandler: {
                        StepLog.note(.backgroundSaveExpired)
                        expiration()
                    })
                }
            },
            end: { task in
                MainActor.assumeIsolated {
                    UIApplication.shared.endBackgroundTask(task)
                    StepLog.note(.backgroundSaveEnd(ms: StepLog.milliseconds(ContinuousClock.now - began)))
                }
            })
    }
}
#endif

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
