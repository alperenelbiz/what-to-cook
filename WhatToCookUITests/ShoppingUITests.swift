import XCTest

final class ShoppingUITests: XCTestCase {
    private let maydanozId = "0d4c5e1a-7b2f-4c3e-9a10-1f2e3d4c5b03"
    private let recipeId = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e02"

    /// Maydanoz (linked to a recipe) and a free "Deterjan".
    private func launch() throws -> (app: XCUIApplication, folder: URL) {
        try FixtureLaunch.start(self) { folder in
            let json = """
            {"version": 1, "items": [
              {"id": "\(maydanozId)", "ingredientId": "\(maydanozId)", "text": "Maydanoz",
               "recipeIds": ["\(recipeId)"], "changed": "2026-11-20T10:00:00Z"},
              {"id": "free-1", "text": "Deterjan", "recipeIds": [], "changed": "2026-11-20T10:00:00Z"}
            ]}
            """
            try json.write(to: folder.appendingPathComponent("shopping.json"), atomically: true, encoding: .utf8)
        }
    }

    private func openShopping(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 20))
        app.outlines.staticTexts["Alışveriş"].firstMatch.click()
    }

    /// A `shopping.json` of a newer version loads as empty and read-only: the page says so, ＋ is off.
    func testReadOnlyListShowsReasonAndDisablesAdd() throws {
        let (app, _) = try FixtureLaunch.start(self) { folder in
            try #"{"version": 2, "items": []}"#.write(to: folder.appendingPathComponent("shopping.json"),
                                                     atomically: true, encoding: .utf8)
        }
        openShopping(app)
        XCTAssertTrue(app.staticTexts["Liste okunamadı"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Liste boş"].exists)
        let add = app.buttons["Listeye ekle"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled)
    }

    func testListShowsGroupsAndBadge() throws {
        let (app, _) = try launch()
        openShopping(app)
        let badge = expectation(for: NSPredicate(format: "value == '2'"),
                                evaluatedWith: app.outlines.staticTexts["Alışveriş"].firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [badge], timeout: 10), .completed)
        XCTAssertTrue(app.staticTexts["Sebze"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Kilerde olmayanlar"].exists)
        XCTAssertTrue(app.staticTexts["Deterjan"].exists)
        XCTAssertTrue(app.staticTexts["Maydanoz"].exists)
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].exists)
    }

    func testCheckMovesToPantryAndUndoRestores() throws {
        let (app, _) = try launch()
        openShopping(app)
        let check = app.buttons["check-Maydanoz"]
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.click()
        XCTAssertTrue(app.staticTexts["Maydanoz artık kilerde"].waitForExistence(timeout: 5))
        app.buttons["Geri al"].click()
        // Undo: the toast is gone, the row is open again (not "kilerde") and the pantry has Maydanoz missing.
        let toastGone = expectation(for: NSPredicate(format: "exists == false"),
                                    evaluatedWith: app.staticTexts["Maydanoz artık kilerde"])
        XCTAssertEqual(XCTWaiter().wait(for: [toastGone], timeout: 5), .completed)
        let open = expectation(for: NSPredicate(format: "label == 'Maydanoz işaretle'"),
                               evaluatedWith: app.buttons["check-Maydanoz"])
        XCTAssertEqual(XCTWaiter().wait(for: [open], timeout: 5), .completed)
        app.outlines.staticTexts["Kiler"].firstMatch.click()
        let missing = app.checkBoxes["pantry-Maydanoz"]
        XCTAssertTrue(missing.waitForExistence(timeout: 10))
        XCTAssertEqual(missing.value as? Int, 0)
        app.outlines.staticTexts["Alışveriş"].firstMatch.click()

        XCTAssertTrue(app.buttons["check-Maydanoz"].waitForExistence(timeout: 5))
        app.buttons["check-Maydanoz"].click()
        XCTAssertTrue(app.staticTexts["Maydanoz artık kilerde"].waitForExistence(timeout: 5))
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["Geri al"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed)
        let rowGone = expectation(for: NSPredicate(format: "exists == false"),
                                  evaluatedWith: app.buttons["check-Maydanoz"])
        XCTAssertEqual(XCTWaiter().wait(for: [rowGone], timeout: 5), .completed)

        app.outlines.staticTexts["Kiler"].firstMatch.click()
        let box = app.checkBoxes["pantry-Maydanoz"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        XCTAssertEqual(box.value as? Int, 1)
    }

    func testAddFreeItem() throws {
        let (app, _) = try launch()
        openShopping(app)
        app.buttons["Listeye ekle"].click()
        let field = app.textFields["shopping-add-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.click()
        field.typeText("Peçete")
        app.buttons["Ekle"].click()
        XCTAssertTrue(app.buttons["check-Peçete"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Peçete"].exists)
    }
}
