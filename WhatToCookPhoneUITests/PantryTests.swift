import XCTest

final class PantryTests: PhoneUITestCase {
    private func pantryRow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.cells.containing(.switch, identifier: "pantry-\(name)").firstMatch
    }

    func testToggleMarksPresent() throws {
        let app = launch(["-tab", "pantry"])
        let maydanoz = app.switches["pantry-Maydanoz"]
        XCTAssertTrue(maydanoz.waitForExistence(timeout: 10))
        XCTAssertEqual(maydanoz.value as? String, "0")
        shot("pantry-light")
        // The row's switch element spans the row; the system switch is the one inside it.
        let inner = maydanoz.switches.firstMatch
        (inner.exists ? inner : maydanoz).tap()
        expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: maydanoz)
        waitForExpectations(timeout: 10)
        let filter = app.segmentedControls.firstMatch
        XCTAssertTrue(filter.buttons["Hepsi"].exists)
        XCTAssertTrue(filter.buttons["Evde var"].exists)
        filter.buttons["Eksik"].tap()
        XCTAssertTrue(maydanoz.waitForNonExistence(timeout: 10))
    }

    /// 2026-12-01: a missing ingredient no longer names the recipes that use it.
    func testMissingShowsNoRecipes() throws {
        let app = launch(["-tab", "pantry"])
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 10))
        let row = pantryRow(app, "Maydanoz")
        let note = row.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Kullanan tarif'")).firstMatch
        XCTAssertFalse(note.exists)
    }

    func testDeleteLinkedIngredientRefused() throws {
        let app = launch(["-tab", "pantry"])
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 10))
        pantryRow(app, "Maydanoz").swipeLeft()
        let delete = app.buttons["Sil"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'tariflerde kullanılıyor'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertTrue(message.label.contains("Mercimek köftesi"))
        // The banner sits below the navigation bar: the toolbar ＋ stays tappable and does not overlap it.
        let plus = app.buttons["new-ingredient"]
        XCTAssertTrue(plus.isHittable)
        XCTAssertFalse(plus.frame.intersects(message.frame), "banner \(message.frame) covers ＋ \(plus.frame)")
        shot("pantry-delete-refused")
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 5))
    }

    func testEditFromLeadingSwipe() throws {
        let app = launch(["-tab", "pantry"])
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 10))
        pantryRow(app, "Maydanoz").swipeRight()
        let edit = app.buttons["Düzenle"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(app.textFields["ingredient-name"].waitForExistence(timeout: 10))
        shot("pantry-editor")
    }

    func testPantrySearchAndNewIngredient() throws {
        let app = launch(["-tab", "pantry"])
        let field = app.searchFields["Malzeme ara"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("maydanoz")
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.switches["pantry-İnce bulgur"].exists)
    }

    func testAddIngredient() throws {
        let app = launch(["-tab", "pantry"])
        let plus = app.buttons["new-ingredient"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10))
        plus.tap()
        let name = app.textFields["ingredient-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.typeText("Nane")
        app.buttons["Kaydet"].tap()
        XCTAssertTrue(app.switches["pantry-Nane"].waitForExistence(timeout: 10))
    }

    func testPantryDark() throws {
        let app = launch(["-tab", "pantry", "-appearance", "dark"])
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 10))
        shot("pantry-dark")
    }

    func testSearchFieldsAreIndependent() throws {
        let app = launch(["-tab", "pantry"])
        let field = app.searchFields["Malzeme ara"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("maydanoz")
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["pantry-Taze soğan"].exists)
        app.keyboards.buttons["search"].tap()
        // Alışveriş and Ara do not carry Kiler's text.
        app.tabBars.firstMatch.buttons["Alışveriş"].tap()
        let shopField = app.searchFields["Listede ara"]
        XCTAssertTrue(shopField.waitForExistence(timeout: 5))
        XCTAssertNotEqual(shopField.value as? String, "maydanoz")
        // Kiler keeps its own text.
        app.tabBars.firstMatch.buttons["Kiler"].tap()
        XCTAssertTrue(app.switches["pantry-Maydanoz"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["pantry-Taze soğan"].exists)
        // Ara does not carry it: both recipes are listed.
        app.tabBars.firstMatch.buttons["Ara"].tap()
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].exists)
    }
}
