import XCTest

final class FormTests: PhoneUITestCase {
    func testAddRecipeOnPhone() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Mercimek köftesi"].waitForExistence(timeout: 10))
        app.buttons["Yeni tarif"].firstMatch.tap()
        let name = app.textFields["recipe-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Menemen")
        // The type picker: a menu on the phone.
        let type = app.buttons["recipe-type"].firstMatch
        XCTAssertTrue(type.exists)
        type.tap()
        let breakfast = app.buttons["Kahvaltı"].firstMatch
        XCTAssertTrue(breakfast.waitForExistence(timeout: 5))
        breakfast.tap()
        let addLine = app.buttons["Malzeme ekle"].firstMatch
        for _ in 0..<4 where !addLine.isHittable { app.swipeUp() }
        addLine.tap()
        let line = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'line-'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.typeText("2 domates")
        shot("form-light")
        let save = app.buttons["Kaydet"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts["Menemen"].waitForExistence(timeout: 10))
    }

    func testFormDark() throws {
        let app = launch(["-appearance", "dark", "-openForm", "YES", "-formDemo", "YES"])
        XCTAssertTrue(app.buttons["Kaydet"].waitForExistence(timeout: 10))
        shot("form-dark")
        XCTAssertTrue(app.staticTexts["Yapılışı"].exists)
    }

    func testPhotoMenuOffersLibrary() throws {
        let app = launch(["-openForm", "YES"])
        let photo = app.buttons["recipe-photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()
        XCTAssertTrue(app.buttons["Fotoğraf seç"].waitForExistence(timeout: 5))
        shot("form-photo-menu")
        XCTAssertFalse(app.buttons["Fotoğraf çek"].exists, "the simulator has no camera")
        shot("form-photo-menu")
    }

    func testAskFolderShowsFilesOnly() throws {
        let app = launch(["-askFolder", "YES"])
        XCTAssertTrue(app.buttons["Klasör seç…"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["iCloud Drive'ı kullan"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.buttons["Tarifler"].isHittable)
        XCTAssertFalse(app.tabBars.firstMatch.buttons["Kiler"].isHittable)
        shot("folder-sheet")
        // The sheet cannot be swiped away.
        app.swipeDown()
        XCTAssertTrue(app.buttons["Klasör seç…"].exists)
    }
}
