import UIKit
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
        // The sheet background is dark: the screen's centre pixel is not light.
        let shot = XCUIScreen.main.screenshot().image
        let luma = Self.luma(shot, x: 0.5, y: 0.5)
        XCTAssertLessThan(luma, 0.35, "the form is not dark (luma \(luma))")
    }

    /// Mean brightness (0...1) of a 20 x 20 px patch around the relative point.
    private static func luma(_ image: UIImage, x: CGFloat, y: CGFloat) -> CGFloat {
        guard let cg = image.cgImage else { return 1 }
        let size = 20
        let origin = CGPoint(x: CGFloat(cg.width) * x - 10, y: CGFloat(cg.height) * y - 10)
        guard let patch = cg.cropping(to: CGRect(origin: origin, size: CGSize(width: size, height: size))) else { return 1 }
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let context = CGContext(data: &pixels, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(patch, in: CGRect(x: 0, y: 0, width: size, height: size))
        var sum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            sum += (0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])) / 255
        }
        return CGFloat(sum / Double(size * size))
    }

    func testCancelAsksWhenChanged() throws {
        let app = launch(["-openForm", "YES"])
        let name = app.textFields["recipe-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        // Untouched form: ✕ closes at once.
        app.buttons["Vazgeç"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        app.buttons["Yeni tarif"].firstMatch.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Menemen")
        app.buttons["Vazgeç"].tap()
        XCTAssertTrue(app.staticTexts["Değişiklikler kaydedilmedi"].waitForExistence(timeout: 5))
        shot("form-discard-dialog")
        app.buttons["Düzenlemeye devam et"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Menemen")
        // A swipe down does not close a changed form.
        app.swipeDown()
        XCTAssertTrue(name.exists)
        app.buttons["Vazgeç"].tap()
        app.buttons["Vazgeç ve çık"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    }

    func testPhotoMenuOffersLibrary() throws {
        let app = launch(["-openForm", "YES"])
        let photo = app.buttons["recipe-photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()
        XCTAssertTrue(app.buttons["Fotoğraf seç"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Fotoğraf çek"].exists, "the simulator has no camera")
        XCTAssertFalse(app.buttons["Fotoğrafı kaldır"].exists, "a new recipe has no photo to remove")
    }

    func testAskFolderShowsFilesOnly() throws {
        let app = launch(["-askFolder", "YES"])
        XCTAssertTrue(app.buttons["Klasör seç…"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["iCloud Drive'ı kullan"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.buttons["Tarifler"].isHittable)
        XCTAssertFalse(app.tabBars.firstMatch.buttons["Kiler"].isHittable)
        shot("folder-sheet")
        // The sheet cannot be swiped away: drag from its top edge.
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
        top.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(app.buttons["Klasör seç…"].exists)
    }
}
