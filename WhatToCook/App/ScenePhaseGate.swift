import Foundation

/// Decides when the app reads its folder again: only on the return from the background, never at launch and never
/// after a short inactive phase (Control Center, a call banner). Pure, so the unit tests run it on the Mac.
nonisolated struct ScenePhaseGate: Sendable {
    private var inBackground = false

    /// The scene went to the background.
    mutating func wentToBackground() { inBackground = true }

    /// The scene became active: true once per background (read again), false for the launch and for inactive -> active.
    mutating func becameActive() -> Bool {
        defer { inBackground = false }
        return inBackground
    }
}
