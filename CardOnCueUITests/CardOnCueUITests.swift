//
//  CardOnCueUITests.swift
//  CardOnCueUITests
//
//  Created by Nathan Fennel on 11/22/25.
//

import XCTest

final class CardOnCueUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testNewWelcomeAndEmptyArchive() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Your cards, ready to scan."].waitForExistence(timeout: 8))
        attachScreen(app, "01 Welcome")
        app.buttons["welcome.notNow"].tap()
        XCTAssertTrue(app.staticTexts["Room for your first card."].waitForExistence(timeout: 5))
        app.buttons["Archived cards"].tap()
        XCTAssertTrue(app.staticTexts["Nothing tucked away."].waitForExistence(timeout: 5))
        attachScreen(app, "04 Empty archive")
        app.buttons["Back to cards"].tap()
        XCTAssertTrue(app.buttons["Add a card"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAddChoiceOpensManualEntry() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion"]
        app.launch()
        let add = app.buttons["welcome.addCard"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        XCTAssertTrue(app.buttons["addCard.method.photo"].waitForExistence(timeout: 5))
        attachScreen(app, "02 Add method")
        app.buttons["welcome.back"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        app.buttons["addCard.method.manual"].tap()
        XCTAssertTrue(app.textFields["e.g., Costco Membership"].waitForExistence(timeout: 8))
        attachScreen(app, "03 Manual entry")
    }

    @MainActor
    func testLibraryHidesICloudStatus() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion"]
        app.launch()
        app.buttons["welcome.notNow"].tap()
        let settings = app.buttons["cards.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Sync cards with iCloud"].exists)
        settings.tap()
        app.buttons["settings.iCloud"].tap()
        let toggle = app.switches["icloud.sync.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(toggle.isEnabled)
        attachScreen(app, "05 iCloud settings")
    }

    @MainActor
    func testReplayOnboardingWithoutResettingLibrary() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion"]
        app.launch()
        app.buttons["welcome.notNow"].tap()
        app.buttons["cards.settings"].tap()
        app.buttons["settings.replayOnboarding"].tap()
        XCTAssertTrue(app.staticTexts["Your cards, ready to scan."].waitForExistence(timeout: 8))
        app.buttons["welcome.addCard"].tap()
        XCTAssertTrue(app.buttons["addCard.method.manual"].waitForExistence(timeout: 5))
        app.buttons["welcome.back"].tap()
        app.buttons["welcome.notNow"].tap()
        XCTAssertTrue(app.staticTexts["Room for your first card."].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSmallWalletUsesBrandNamesWithoutAddresses() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion", "--qa-cardoncue-returning",
                                "--qa-cardoncue-wallet-fixture"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Chuck E. Cheese"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Elitch Gardens"].exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: "Elitch Gardens").count, 1)
        XCTAssertTrue(app.staticTexts["Fun Pass Gift"].exists)
        XCTAssertTrue(app.staticTexts["Alex"].exists)
        XCTAssertTrue(app.staticTexts["Morgan"].exists)
        XCTAssertFalse(app.staticTexts["Alex’s Elitch Garden’s Pass"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Example Avenue")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Code 128"].exists)
        attachScreen(app, "My Cards – three sample passes")
    }

    @MainActor
    private func attachScreen(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
