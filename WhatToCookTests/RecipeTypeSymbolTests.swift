import Testing
@testable import WhatToCook
#if os(macOS)
import AppKit
#endif

struct RecipeTypeSymbolTests {
    @Test func everyTypeHasItsOwnSymbol() {
        let symbols = RecipeType.allCases.map(\.symbol)
        #expect(Set(symbols).count == RecipeType.allCases.count)
    }

    #if os(macOS)
    @Test func everySymbolExists() {
        for type in RecipeType.allCases {
            #expect(NSImage(systemSymbolName: type.symbol, accessibilityDescription: nil) != nil, "\(type.symbol)")
        }
    }
    #endif
}
