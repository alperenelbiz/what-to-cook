import Testing
import Foundation

struct SmokeTests {
    @Test func appModuleLoads() {
        #expect(Bundle.main.bundleIdentifier != nil)
    }
}
