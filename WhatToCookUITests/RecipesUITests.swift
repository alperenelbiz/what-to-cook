import XCTest

final class RecipesUITests: XCTestCase {
    /// Launches on a copy of the `folder-basic` fixture: "Mercimek çorbası" is ready, "Mercimek köftesi" misses two.
    private func launchWithFixture() throws -> XCUIApplication {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Fixtures", withExtension: nil))
        let fixture = fixtures.appendingPathComponent("folder-basic")
        try FileManager.default.copyItem(at: fixture, to: store.appendingPathComponent("folder"))
        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path]
        app.launch()
        return app
    }

    func testSectionsAndDetail() throws {
        let app = try launchWithFixture()
        XCTAssertTrue(app.staticTexts["Hemen yapabilirsin"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Biraz eksik"].exists)
        XCTAssertFalse(app.staticTexts["Alışveriş gerek"].exists)

        // With no recipe selected the right pane is the Today summary, its cards open a recipe.
        XCTAssertTrue(app.staticTexts["Bugün ne pişirsem?"].exists)
        XCTAssertTrue(app.staticTexts["En yakın tarifler"].exists)
        let card = app.buttons.matching(identifier: "today-card").firstMatch
        XCTAssertTrue(card.exists)
        card.click()
        // The closest recipe is the ready one: its page replaces the summary.
        XCTAssertTrue(app.staticTexts["Evde var · 2"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Bugün ne pişirsem?"].exists)

        // Rows: meta without kcal, trace label, and the "Eksik:" line.
        XCTAssertTrue(app.staticTexts["Çorba · 35 dk"].exists)
        XCTAssertTrue(app.staticTexts["Ara sıcak · 40 dk"].exists)
        XCTAssertTrue(app.staticTexts["Eksik: maydanoz, taze soğan"].exists)
        XCTAssertTrue(app.otherElements["4 malzemenin 2 tanesi evde"].exists)
        XCTAssertTrue(app.otherElements["2 malzemenin 2 tanesi evde"].exists)

        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        XCTAssertTrue(app.staticTexts["Eksik · 2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Yarım demet maydanoz"].exists)
        XCTAssertTrue(app.staticTexts["4 dal taze soğan"].exists)
        XCTAssertTrue(app.staticTexts["Bağlı değil · 1"].exists)
    }

    private func waitForBadge(_ app: XCUIApplication, _ value: String) {
        let badge = expectation(for: NSPredicate(format: "value == '\(value)'"),
                                evaluatedWith: app.outlines.staticTexts["Alışveriş"].firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [badge], timeout: 10), .completed)
    }

    func testRecipeButtonAddsMissingThenSaysListede() throws {
        let (app, _) = try FixtureLaunch.start(self)
        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()
        let add = app.buttons["2 eksiği listeye ekle"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.click()
        XCTAssertTrue(app.buttons["Listede"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Listede"].isEnabled)
        XCTAssertFalse(app.buttons["2 eksiği listeye ekle"].exists)
        waitForBadge(app, "2")
    }

    func testContextMenuAddsMissing() throws {
        let (app, _) = try FixtureLaunch.start(self)
        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.rightClick()
        let item = app.menuItems["Eksikleri listeye ekle"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
        waitForBadge(app, "2")
    }

    /// A click on the recipe page's photo opens the whole picture in Quick Look.
    func testPhotoOpensInQuickLook() throws {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("wtc-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Fixtures", withExtension: nil))
        let folder = store.appendingPathComponent("folder")
        try FileManager.default.copyItem(at: fixtures.appendingPathComponent("folder-basic"), to: folder)

        // Give "Mercimek köftesi" a photo: a small JPEG and the recipe's `image` key.
        let id = "7a6f0c2e-5d1b-4e8a-b3c4-2a1b0c9d8e02"
        let recipeURL = folder.appendingPathComponent("recipes/\(id).json")
        var recipe = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: recipeURL)) as? [String: Any])
        XCTAssertEqual(recipe["name"] as? String, "Mercimek köftesi")
        recipe["image"] = "\(id).jpg"
        try JSONSerialization.data(withJSONObject: recipe, options: [.prettyPrinted, .sortedKeys]).write(to: recipeURL)
        let images = folder.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try Self.jpeg(width: 400, height: 600).write(to: images.appendingPathComponent("\(id).jpg"))

        let app = XCUIApplication()
        app.launchArguments = ["-store", store.path]
        app.launch()
        let row = app.staticTexts["Mercimek köftesi"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()
        let photo = app.buttons["recipe-photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        let windowsBefore = app.windows.count
        photo.click()
        let opened = NSPredicate { _, _ in app.windows.count > windowsBefore }
        wait(for: [XCTNSPredicateExpectation(predicate: opened, object: nil)], timeout: 10)
        app.typeKey(.escape, modifierFlags: [])
    }

    private static func jpeg(width: Int, height: Int) throws -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.orange.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        image.unlockFocus()
        let rep = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try XCTUnwrap(rep.representation(using: .jpeg, properties: [:]))
    }
}
