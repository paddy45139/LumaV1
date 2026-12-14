import XCTest

final class LumaUITests: XCTestCase {
    func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demo"]
        app.launch()
        return app
    }

    func testOnboardingSkipShowsEmptyToday() {
        let app = launch()
        app.buttons["onboardingSkip"].tap()
        XCTAssertTrue(app.staticTexts["Noch nichts eingetragen"].waitForExistence(timeout: 3))
    }

    func testTextEntryConsentReviewAndSave() {
        let app = launch()
        app.buttons["onboardingSkip"].tap()
        app.buttons["captureButton"].tap()
        let field = app.textFields["captureText"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("60 Gramm Haferflocken und 150 Gramm Naturjoghurt")
        app.buttons["captureTextSend"].tap()
        app.buttons["consentAccept"].tap()
        let save = app.buttons["saveMeal"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let predicate = NSPredicate(format: "isEnabled == true")
        expectation(for: predicate, evaluatedWith: save)
        waitForExpectations(timeout: 5)
        save.tap()
        XCTAssertTrue(app.staticTexts["312\u{00A0}kcal"].waitForExistence(timeout: 3))
    }
}
