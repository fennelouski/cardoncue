import XCTest

final class CardLibraryUITests: XCTestCase {
    @MainActor
    func testAddEditAndReopenCard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let name = "Offline " + UUID().uuidString.prefix(8)
        let renamed = String(name) + " edited"
        app.launch()
        let add = app.buttons["Add Card"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let title = app.textFields["Card name"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        title.tap()
        title.typeText(String(name))
        let code = app.textFields["Card code"].firstMatch
        code.tap()
        code.typeText("00012003")
        let account = app.textFields["Account number"].firstMatch
        account.tap()
        account.typeText("00009000")
        app.buttons["Save"].firstMatch.tap()
        let copy = app.buttons["Copy Account number"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 12))
        copy.tap()
        XCTAssertTrue(app.staticTexts["00009000"].firstMatch.exists)
        let edit = app.buttons["Edit"].firstMatch
        edit.tap()
        let editingTitle = app.textFields["Card name"].firstMatch
        XCTAssertTrue(editingTitle.waitForExistence(timeout: 12))
        editingTitle.tap()
        editingTitle.typeText(" edited")
        app.buttons["Save"].firstMatch.tap()
        app.terminate()
        app.launch()
        let saved = app.staticTexts[renamed].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        saved.tap()
        XCTAssertTrue(app.staticTexts["00009000"].firstMatch.waitForExistence(timeout: 10))
    }
}
