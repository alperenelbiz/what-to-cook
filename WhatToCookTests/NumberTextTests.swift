import Testing
@testable import WhatToCook

struct NumberTextTests {
    @Test func hugeAndOddNumbersNeverTrap() {
        #expect(NumberText.whole(310.4) == "310")
        #expect(NumberText.whole(310.5) == "311")
        #expect(NumberText.whole(1e300) == String(Int.max))
        #expect(NumberText.whole(-1e300) == String(Int.min))
        #expect(NumberText.whole(.nan) == nil)
        #expect(NumberText.whole(.infinity) == nil)
    }

    @Test func fieldText() {
        #expect(NumberText.field(nil) == "")
        #expect(NumberText.field(12) == "12")
        #expect(NumberText.field(12.5) == "12,5")
        #expect(NumberText.field(.nan) == "")
        #expect(NumberText.field(1e300) != "")
        #expect(NumberText.field(1e19).isEmpty == false)
    }
}
