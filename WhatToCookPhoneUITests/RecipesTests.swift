import XCTest

final class RecipesTests: PhoneUITestCase {
    private func badgeValue(_ app: XCUIApplication) -> String {
        app.tabBars.firstMatch.buttons["Alışveriş"].value as? String ?? ""
    }

    private func openKofte(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.staticTexts["Mercimek köftesi"].tap()
    }

    func testOpenRecipeAndAddMissing() throws {
        let app = launch()
        openKofte(app)
        XCTAssertTrue(app.staticTexts["Eksik"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Evde var"].exists)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Yapılışı"].waitForExistence(timeout: 5))
        let add = app.buttons["2 eksiği listeye ekle"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["Listede"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Listede"].isEnabled)
        expectation(for: NSPredicate(format: "value MATCHES '2( .*)?'"),
                    evaluatedWith: app.tabBars.firstMatch.buttons["Alışveriş"])
        waitForExpectations(timeout: 10)
        shot("recipe-page-listede")
    }

    func testFloatingButtonAboveTabBar() throws {
        let app = launch()
        openKofte(app)
        let add = app.buttons["2 eksiği listeye ekle"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(add.isHittable)
        XCTAssertLessThanOrEqual(add.frame.maxY, bar.frame.minY)
        XCTAssertGreaterThanOrEqual(add.frame.height, 52)
        shot("recipe-page-light")
        app.swipeUp()
        XCTAssertTrue(add.isHittable)
        shot("recipe-page-scrolled")
    }

    func testRecipePageDark() throws {
        let app = launch(["-appearance", "dark"])
        openKofte(app)
        XCTAssertTrue(app.buttons["2 eksiği listeye ekle"].waitForExistence(timeout: 10))
        shot("recipe-page-dark")
    }

    func testSwipeAddsMissing() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.staticTexts["Mercimek köftesi"].swipeLeft()
        let action = app.buttons["Eksikleri listeye ekle"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        action.tap()
        expectation(for: NSPredicate(format: "value MATCHES '2( .*)?'"),
                    evaluatedWith: app.tabBars.firstMatch.buttons["Alışveriş"])
        waitForExpectations(timeout: 10)
    }

    func testSectionHeaderHierarchy() throws {
        let app = launch()
        let lead = app.staticTexts["Hemen yapabilirsin"]
        XCTAssertTrue(lead.waitForExistence(timeout: 10))
        let later = app.staticTexts["Biraz eksik"]
        XCTAssertTrue(later.exists)
        // DESIGN.md: the lead header is Title 3 (taller text), the later ones Footnote.
        XCTAssertGreaterThan(lead.frame.height, later.frame.height + 4)
        shot("list-headers")
    }

    func testDeleteFromMenu() throws {
        let app = launch()
        openKofte(app)
        let menu = app.buttons["recipe-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        XCTAssertTrue(app.buttons["Düzenle"].waitForExistence(timeout: 5))
        app.buttons["Sil"].tap()
        // The dialog is up: its title shows and the menu is gone, so exactly one "Sil" button is left.
        XCTAssertTrue(app.staticTexts["Tarifi sil?"].waitForExistence(timeout: 5))
        let confirm = app.buttons.matching(identifier: "Sil")
        XCTAssertEqual(confirm.count, 1)
        confirm.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Tarifler"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Mercimek çorbası"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Mercimek köftesi"].exists)
    }

    func testEditFromMenuOpensForm() throws {
        let app = launch()
        openKofte(app)
        app.buttons["recipe-menu"].tap()
        app.buttons["Düzenle"].tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
    }

    func testRecipePageLargeText() throws {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        shot("list-large-text")
        app.staticTexts["Mercimek köftesi"].tap()
        let add = app.buttons["2 eksiği listeye ekle"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertTrue(add.isHittable)
        shot("recipe-page-large-text")
    }
}
