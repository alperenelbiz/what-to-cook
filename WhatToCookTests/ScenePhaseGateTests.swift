import Testing
@testable import WhatToCook

struct ScenePhaseGateTests {
    @Test func launchAndInactiveBlipsDoNotReadAgain() {
        var gate = ScenePhaseGate()
        let launch = gate.becameActive()
        let blip = gate.becameActive()         // inactive -> active (Control Center)
        #expect(!launch)
        #expect(!blip)
    }

    @Test func returnFromBackgroundReadsOnce() {
        var gate = ScenePhaseGate()
        _ = gate.becameActive()
        gate.wentToBackground()
        let back = gate.becameActive()
        let again = gate.becameActive()
        #expect(back)
        #expect(!again)
    }

    @Test func backgroundBeforeAnyActiveStillCounts() {
        var gate = ScenePhaseGate()            // e.g. first run with no folder: no model at the launch activation
        gate.wentToBackground()
        let back = gate.becameActive()
        #expect(back)
    }
}
