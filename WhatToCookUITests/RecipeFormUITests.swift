import XCTest

final class RecipeFormUITests: XCTestCase {
    func testAddRecipeByHand() throws {
        let (app, folder) = try FixtureLaunch.start(self)
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 20))
        let recipes = folder.appendingPathComponent("recipes")
        let before = Set(try FileManager.default.contentsOfDirectory(atPath: recipes.path))

        app.buttons["Yeni tarif"].firstMatch.click()
        let name = app.textFields["recipe-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        // Kaydet waits for a name.
        XCTAssertFalse(app.buttons["Kaydet"].isEnabled)
        name.click()
        name.typeText("Test çorbası")
        XCTAssertTrue(app.buttons["Kaydet"].isEnabled)

        app.popUpButtons["recipe-type"].click()
        app.menuItems["Çorba"].click()

        app.buttons["Malzeme ekle"].click()
        let first = app.textFields["line-0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.click()
        first.typeText("yarım demet maydan")
        let suggestion = app.buttons["suggestion-Maydanoz"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        suggestion.click()
        XCTAssertTrue(app.staticTexts["linked-Maydanoz"].waitForExistence(timeout: 10))

        app.buttons["Malzeme ekle"].click()
        let second = app.textFields["line-1"]
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        second.click()
        second.typeText("su")

        app.buttons["Adım ekle"].click()
        let step = app.textFields["step-0"]
        XCTAssertTrue(step.waitForExistence(timeout: 10))
        step.click()
        step.typeText("Hepsini kaynat.")

        app.buttons["Kaydet"].click()
        XCTAssertTrue(app.staticTexts["Test çorbası"].firstMatch.waitForExistence(timeout: 10))

        let deadline = Date().addingTimeInterval(10)
        var created: [String] = []
        while Date() < deadline {
            created = Set(try FileManager.default.contentsOfDirectory(atPath: recipes.path)).subtracting(before).sorted()
            if !created.isEmpty { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertEqual(created.count, 1)
        let data = try Data(contentsOf: recipes.appendingPathComponent(try XCTUnwrap(created.first)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["name"] as? String, "Test çorbası")
        XCTAssertEqual(json["type"] as? String, "soup")
        let lines = try XCTUnwrap(json["lines"] as? [[String: Any]])
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.filter { $0["ingredientId"] != nil }.count, 1)
        XCTAssertEqual(lines.first { $0["ingredientId"] == nil }?["text"] as? String, "su")
        XCTAssertEqual(json["steps"] as? [String], ["Hepsini kaynat."])
    }

    func testInvalidMinutesKeepsKaydetDisabled() throws {
        let (app, _) = try FixtureLaunch.start(self)
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 20))
        app.buttons["Yeni tarif"].firstMatch.click()
        let name = app.textFields["recipe-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.click()
        name.typeText("Deneme")
        XCTAssertTrue(app.buttons["Kaydet"].isEnabled)
        let minutes = app.textFields["recipe-minutes"]
        minutes.click()
        minutes.typeText("abc")
        XCTAssertTrue(app.staticTexts["Süre tam sayı olmalı"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Kaydet"].isEnabled)
    }
}
