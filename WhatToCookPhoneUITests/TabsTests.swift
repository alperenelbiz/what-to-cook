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
        let badged = NSPredicate(format: "label CONTAINS '1' OR value CONTAINS '1'")
        expectation(for: badged, evaluatedWith: shopping)
        waitForExpectations(timeout: 10)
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
        shot("settings")
    }
}
