import XCTest

final class PantryUITests: XCTestCase {
    func testToggleMovesRecipeToReady() throws {
        let (app, _) = try FixtureLaunch.start(self)
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 20))
        // Before: the second recipe is under "Biraz eksik", not ready.
        XCTAssertTrue(app.staticTexts["Biraz eksik"].waitForExistence(timeout: 10))

        app.outlines.staticTexts["Kiler"].firstMatch.click()
        let maydanoz = app.checkBoxes["pantry-Maydanoz"]
        XCTAssertTrue(maydanoz.waitForExistence(timeout: 10))
        // No usage line under a missing ingredient (2026-12-01).
        XCTAssertFalse(app.staticTexts["Kullanan tarif: Mercimek köftesi"].exists)
        maydanoz.click()
        app.checkBoxes["pantry-Taze soğan"].click()
        let checked = expectation(for: NSPredicate(format: "value == 1"),
                                  evaluatedWith: app.checkBoxes["pantry-Taze soğan"])
        XCTAssertEqual(XCTWaiter().wait(for: [checked], timeout: 10), .completed)

        app.outlines.staticTexts["Tarifler"].firstMatch.click()
        // Both recipes are ready now: the two sections below it are gone.
        XCTAssertTrue(app.staticTexts["Hemen yapabilirsin"].waitForExistence(timeout: 10))
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["Biraz eksik"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed)
        XCTAssertFalse(app.staticTexts["Eksik: maydanoz, taze soğan"].exists)
    }

    func testAddIngredientFromPlus() throws {
        let (app, folder) = try FixtureLaunch.start(self)
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 20))
        app.outlines.staticTexts["Kiler"].firstMatch.click()
        app.buttons["Yeni malzeme"].click()
        let name = app.textFields["ingredient-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.click()
        name.typeText("Dereotu")
        app.buttons["Kaydet"].click()
        XCTAssertTrue(app.checkBoxes["pantry-Dereotu"].waitForExistence(timeout: 10))
        let data = try Data(contentsOf: folder.appendingPathComponent("ingredients.json"))
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("Dereotu"))
    }
}
