import Testing
@testable import WhatToCook

struct MissingLineTests {
    @Test func nothingMissingGivesNoLine() {
        #expect(MissingLine.text([]) == nil)
    }

    @Test func upToFourNamesAreAllShown() {
        #expect(MissingLine.text(["Maydanoz", "Taze soğan"]) == "Eksik: maydanoz, taze soğan")
        #expect(MissingLine.text(["A", "B", "C", "D"]) == "Eksik: a, b, c, d")
    }

    @Test func moreThanFourShowsTheRestAsACount() {
        let names = ["Tavuk göğsü", "Yumurta", "Pirinç", "Ispanak", "Domates", "Limon"]
        #expect(MissingLine.text(names) == "Eksik: tavuk göğsü, yumurta, pirinç, ıspanak +2 daha")
    }
}
