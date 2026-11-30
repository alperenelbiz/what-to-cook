import XCTest

final class TabsTests: PhoneUITestCase {
    private let maydanozID = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"

    func testTabsShowAndBadge() throws {
        let app = launch { folder in
            let json = """
            {"version":1,"items":[{"id":"\(self.maydanozID)","ingredientId":"\(self.maydanozID)","text":"Maydanoz",
            "recipeIds":[],"changed":"2026-11-20T10:00:00Z"}]}
            """
            try Data(json.utf8).write(to: folder.appending(path: "shopping.json"))
        }
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.buttons["Tarifler"].exists)
        XCTAssertTrue(bar.buttons["Kiler"].exists)
        XCTAssertTrue(bar.buttons["Alışveriş"].exists)
        XCTAssertTrue(bar.buttons["Ara"].exists)
        let shopping = bar.buttons["Alışveriş"]
        expectation(for: NSPredicate(format: "value MATCHES '1( .*)?'"), evaluatedWith: shopping)
        waitForExpectations(timeout: 10)
        XCTAssertFalse((bar.buttons["Kiler"].value as? String ?? "").contains("1"))
        XCTAssertFalse((bar.buttons["Tarifler"].value as? String ?? "").contains("1"))
        shot("tabs")
    }

    func testSearchFindsByIngredient() throws {
        let app = launch(["-tab", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        // Both fixture recipes use bulgur; only the köfte uses maydanoz.
        field.typeText("maydanoz")
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Mercimek çorbası"].exists)
        // The text stays in Ara: Tarifler still lists both recipes.
        // The search key puts the keyboard away and keeps the text; then the tab bar is back.
        app.keyboards.buttons["search"].tap()
        app.buttons["Tarifler"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].exists)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        shot("search")
    }

    func testTypeMenuFilters() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.buttons["type-menu"].tap()
        app.buttons["Çorba"].tap()
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Mercimek köftesi"].exists)
        shot("type-menu")
    }

    func testSettingsShowsFolder() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.staticTexts["Klasör"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Klasör seç…"].exists)
        XCTAssertTrue(app.staticTexts["Sürüm"].exists)
        shot("settings")
    }

    func testRecipeOpenInTariflerDoesNotLeakIntoAra() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.staticTexts["Mercimek köftesi"].tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 10))
        app.tabBars.firstMatch.buttons["Ara"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Ara"].exists)
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].exists)
        shot("ara-not-recipe")
    }

    func testDeletingARecipeLeavesItsPageInEveryTab() throws {
        let app = launch()
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.staticTexts["Mercimek köftesi"].tap()
        XCTAssertTrue(app.buttons["recipe-menu"].waitForExistence(timeout: 10))
        // The same recipe open in Ara.
        bar.buttons["Ara"].tap()
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.staticTexts["Mercimek köftesi"].tap()
        XCTAssertTrue(app.buttons["recipe-menu"].waitForExistence(timeout: 10))
        // Delete it from the Tarifler page.
        bar.buttons["Tarifler"].tap()
        let menu = app.buttons["recipe-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        app.buttons["Sil"].tap()
        XCTAssertTrue(app.staticTexts["Tarifi sil?"].waitForExistence(timeout: 5))
        app.buttons.matching(identifier: "Sil").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Tarifler"].waitForExistence(timeout: 10))
        // Ara is on its list, not on a blank page.
        bar.buttons["Ara"].tap()
        XCTAssertTrue(app.navigationBars["Ara"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["recipe-menu"].exists)
    }
}
