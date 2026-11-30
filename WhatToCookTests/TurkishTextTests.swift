import Testing
import Foundation
@testable import WhatToCook

struct TurkishTextTests {
    @Test func foldHandlesDottedAndDotlessI() {
        #expect(TurkishText.fold("ISPANAK") == "ıspanak")
        #expect(TurkishText.fold("İzmir") == "izmir")
        #expect(TurkishText.fold("Ispanak") == TurkishText.fold("ISPANAK"))
    }

    @Test func foldUppercaseDottedI() {
        #expect(TurkishText.fold("İNCİR") == TurkishText.fold("İncir"))
        #expect(TurkishText.fold("İNCİR") == "incir")
    }

    @Test func foldKeepsDiacriticsAndCollapsesWhitespace() {
        #expect(TurkishText.fold("  Çorba \t  tarifi\n") == "çorba tarifi")
        #expect(TurkishText.fold("Çorba") != TurkishText.fold("Corba"))
    }

    @Test func wordsSplitsFoldedText() {
        #expect(TurkishText.words("  Kuru  FASULYE ") == ["kuru", "fasulye"])
        #expect(TurkishText.words("   ").isEmpty)
    }

    @Test func collationPutsCAfterCBeforeD() {
        let sorted = ["Dereotu", "Çorba", "Ceviz"].sorted {
            TurkishText.compare($0, $1) == .orderedAscending
        }
        #expect(sorted == ["Ceviz", "Çorba", "Dereotu"])
    }
}
