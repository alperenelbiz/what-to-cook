import XCTest

final class ShoppingTests: PhoneUITestCase {
    private let maydanozID = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"
    private let kofteID = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e02"

    /// Each test writes its own list: Maydanoz (linked to Mercimek köftesi) and the free item "Bulaşık deterjanı".
    private func launchWithList(_ extra: [String] = []) -> XCUIApplication {
        launch(["-tab", "shopping"] + extra) { folder in
            let json = """
            {"version":1,"items":[
            {"id":"\(self.maydanozID)","ingredientId":"\(self.maydanozID)","text":"Maydanoz",
             "recipeIds":["\(self.kofteID)"],"changed":"2026-11-20T10:00:00Z"},
            {"id":"free-1","text":"Bulaşık deterjanı","recipeIds":[],"changed":"2026-11-20T10:00:00Z"}]}
            """
            try Data(json.utf8).write(to: folder.appending(path: "shopping.json"))
        }
    }

    func testCheckAndUndoOnPhone() throws {
        let app = launchWithList()
        let check = app.buttons["check-Maydanoz"]
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        shot("shopping-light")
        check.tap()
        XCTAssertTrue(app.staticTexts["Maydanoz artık kilerde"].waitForExistence(timeout: 5))
        let undo = app.buttons["Geri al"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(undo.isHittable)
        let bar = app.tabBars.firstMatch
        XCTAssertLessThanOrEqual(undo.frame.maxY, bar.frame.minY)
        shot("shopping-undo-bar")
        undo.tap()
        XCTAssertTrue(app.buttons["Maydanoz işaretle"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Geri al"].exists)
    }

    func testSwipeRemovesItem() throws {
        let app = launchWithList()
        let row = app.staticTexts["Bulaşık deterjanı"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeLeft()
        let remove = app.buttons["Listeden çıkar"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 10))
    }

    func testAddFreeItemOnPhone() throws {
        let app = launchWithList()
        let plus = app.buttons["Listeye ekle"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10))
        plus.tap()
        let field = app.textFields["shopping-add-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText("Peçete")
        shot("shopping-add")
        app.buttons["Ekle"].tap()
        let row = app.staticTexts["Peçete"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let header = app.staticTexts["Kilerde olmayanlar"]
        XCTAssertTrue(header.exists)
        XCTAssertGreaterThan(row.frame.minY, header.frame.maxY - 1)
    }

    func testShoppingSearch() throws {
        let app = launchWithList()
        let field = app.searchFields["Listede ara"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("deterjan")
        XCTAssertTrue(app.staticTexts["Bulaşık deterjanı"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["check-Maydanoz"].exists)
    }

    func testShoppingDark() throws {
        let app = launchWithList(["-appearance", "dark"])
        XCTAssertTrue(app.buttons["check-Maydanoz"].waitForExistence(timeout: 10))
        shot("shopping-dark")
    }
}
