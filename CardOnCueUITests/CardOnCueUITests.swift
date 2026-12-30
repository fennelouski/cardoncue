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
    func testSavedBonuskaartOpensTheStoreDirectory() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion", "-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["welcome.addCard"].tap()
        app.buttons["addCard.method.manual"].tap()

        let name = app.textFields["e.g., Costco Membership"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("AH Bonuskaart")
        let number = app.textFields["Enter card number or barcode"]
        number.tap()
        number.typeText("1234567890123\n")

        let save = app.buttons["Save Card"]
        let form = app.scrollViews.firstMatch
        for _ in 0..<5 where !save.isHittable { form.swipeUp() }
        XCTAssertTrue(save.isHittable)
        save.tap()

        let locations = app.buttons["View All Locations"]
        if !locations.exists {
            let card = app.staticTexts["AH Bonuskaart"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            card.tap()
        }
        let details = app.scrollViews.firstMatch
        for _ in 0..<5 where !locations.isHittable { details.swipeUp() }
        XCTAssertTrue(locations.isHittable)
        locations.tap()

        let storeFinder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Find all stores on Albert Heijn’s website")).firstMatch
        XCTAssertTrue(storeFinder.waitForExistence(timeout: 8))
        attachScreen(app, "Albert Heijn location artwork")
    }

    @MainActor
    func testDenverLibraryCardOffersTwoBackendArtworkChoices() {
        let app = showLibraryArtworkPicker(for: "Denver Public Library")
        let fullLogo = app.buttons["Full logo"]
        let websiteIcon = app.buttons["Website icon"]
        let enabled = NSPredicate(format: "exists == true AND enabled == true")
        let artworkReady = expectation(for: enabled, evaluatedWith: websiteIcon)
        wait(for: [artworkReady], timeout: 20)
        XCTAssertTrue(fullLogo.isEnabled)
        attachScreen(app, "Denver library artwork choices")
        websiteIcon.tap()

        let changeIcon = app.buttons["Change card icon"]
        XCTAssertTrue(changeIcon.waitForExistence(timeout: 8))
        changeIcon.tap()
        let selected = expectation(for: NSPredicate(format: "selected == true"), evaluatedWith: websiteIcon)
        wait(for: [selected], timeout: 10)
    }

    @MainActor
    func testSchoolLibraryCardOffersItsOnlyOfficialLogo() {
        let app = showLibraryArtworkPicker(for: "Denver School of the Arts Library")
        let fullLogo = app.buttons["Full logo"]
        let available = expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: fullLogo)
        wait(for: [available], timeout: 20)
        XCTAssertFalse(app.buttons["Website icon"].exists)
    }

    @MainActor
    private func showLibraryArtworkPicker(for libraryName: String) -> XCUIApplication {
        let app = saveManualCard(named: libraryName)
        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        edit.tap()
        app.buttons["Change card icon"].tap()
        return app
    }

    @MainActor
    func testCardShowsLocationPinAfterSavingCoordinates() {
        let app = saveManualCard(named: "Photo Pass")
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        let card = app.staticTexts["Photo Pass"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        let pin = app.descendants(matching: .any)["cards.locationPin"].firstMatch
        XCTAssertFalse(pin.exists)
        card.tap()

        let addLocation = app.buttons["Add a location"]
        let details = app.scrollViews.firstMatch
        for _ in 0..<5 where !addLocation.isHittable { details.swipeUp() }
        XCTAssertTrue(addLocation.isHittable)
        addLocation.tap()

        let name = app.textFields["Location name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Photo Pass".count) + "Disneyland Paris")
        let latitude = app.textFields["Latitude"]
        latitude.tap()
        latitude.typeText("48.872")
        let longitude = app.textFields["Longitude"]
        longitude.tap()
        longitude.typeText("2.777")
        app.buttons["Save Location"].tap()

        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
        XCTAssertTrue(pin.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Disneyland Paris"].exists)
        attachScreen(app, "Compact card with location pin")
    }

    @MainActor
    private func saveManualCard(named cardName: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion", "-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["welcome.addCard"].tap()
        app.buttons["addCard.method.manual"].tap()

        let name = app.textFields["e.g., Costco Membership"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText(cardName)
        let number = app.textFields["Enter card number or barcode"]
        number.tap()
        number.typeText("9876543210123\n")

        let save = app.buttons["Save Card"]
        let form = app.scrollViews.firstMatch
        for _ in 0..<5 where !save.isHittable { form.swipeUp() }
        XCTAssertTrue(save.isHittable)
        save.tap()

        let edit = app.buttons["Edit"]
        if !edit.exists {
            let card = app.staticTexts[cardName].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            card.tap()
        }
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        return app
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
    func testNearbyReminderTimingControls() {
        let app = XCUIApplication()
        app.launchArguments += ["--qa-cardoncue-motion", "-CardOnCueNearbyRemindersEnabled", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["welcome.notNow"].tap()
        app.buttons["cards.settings"].tap()

        let delay = app.buttons["reminders.delay"]
        XCTAssertTrue(delay.waitForExistence(timeout: 5))
        delay.tap()
        let delayed = app.buttons["30 sec"]
        XCTAssertTrue(delayed.waitForExistence(timeout: 3))
        delayed.tap()
        XCTAssertEqual(delay.value as? String, "30 sec")

        let duration = app.buttons["reminders.duration"]
        duration.tap()
        let short = app.buttons["2 min"]
        XCTAssertTrue(short.waitForExistence(timeout: 3))
        short.tap()
        XCTAssertEqual(duration.value as? String, "2 min")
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
