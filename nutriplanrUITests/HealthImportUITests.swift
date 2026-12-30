import XCTest

final class HealthImportUITests: XCTestCase {
    private func launchOnboarding() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-isOnboardingComplete", "NO"]
        app.launch()
        return app
    }

    func testSkippingAppleHealthRequiresManualConfirmation() {
        let app = launchOnboarding()
        let healthImport = app.buttons["onboarding.healthImport"]
        XCTAssertTrue(healthImport.waitForExistence(timeout: 5))
        healthImport.tap()

        let manual = app.buttons["onboarding.next"]
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()

        XCTAssertTrue(app.staticTexts["Basic Information"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Weight"].exists)
        XCTAssertTrue(["", "Weight"].contains(app.textFields["Weight"].value as? String ?? "unexpected"))
        XCTAssertFalse(app.buttons["onboarding.next"].isEnabled)
    }

    func testManualEntryDoesNotOfferConfirmedSampleDefaults() {
        let app = launchOnboarding()
        let manual = app.buttons["onboarding.manualEntry"]
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()

        XCTAssertTrue(app.staticTexts["Basic Information"].waitForExistence(timeout: 5))
        XCTAssertTrue(["", "Age"].contains(app.textFields["Age"].value as? String ?? "unexpected"))
        XCTAssertFalse(app.buttons["onboarding.next"].isEnabled)
    }
}
