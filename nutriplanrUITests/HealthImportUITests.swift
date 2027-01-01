import XCTest

final class HealthImportUITests: XCTestCase {
    @MainActor
    private func launchOnboarding() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-isOnboardingComplete", "NO"]
        app.launch()
        return app
    }

    @MainActor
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

    @MainActor
    func testOnboardingReviewUsesEnteredMeasurementUnits() {
        verifyOnboardingReviewUsesEnteredMeasurementUnits(orientation: .portrait)
    }

    @MainActor
    func testLandscapeOnboardingReviewUsesEnteredMeasurementUnits() {
        verifyOnboardingReviewUsesEnteredMeasurementUnits(orientation: .landscapeRight)
    }

    @MainActor
    func testCommaDecimalKeyboardAndRevisitedTargetKeepExactMeasurements() {
        verifyOnboardingReviewUsesEnteredMeasurementUnits(orientation: .portrait, commaDecimal: true)
    }

    @MainActor
    private func verifyOnboardingReviewUsesEnteredMeasurementUnits(orientation: UIDeviceOrientation, commaDecimal: Bool = false) {
        // Each path sets its own initial state. The launch-performance suite rotates the simulator.
        XCUIDevice.shared.orientation = orientation
        defer { XCUIDevice.shared.orientation = .portrait }
        // Use synthetic input and do not complete onboarding or save a real profile.
        let app = XCUIApplication()
        app.launchArguments = ["-isOnboardingComplete", "NO", "-AppleLocale", commaDecimal ? "fr_FR" : "en_US", "-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["onboarding.manualEntry"].tap()
        func enter(_ placeholder: String, _ value: String) {
            let field = app.textFields[placeholder]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(value)
            // XCTest can return from typeText while the accessibility value still reflects a prefix.
            let valueMatches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: field)
            XCTAssertEqual(XCTWaiter.wait(for: [valueMatches], timeout: 5), .completed,
                           "Expected \(placeholder) to finish with \(value); saw \(String(describing: field.value))")
        }
        func finishNumberEntry() {
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists else { return } // A hardware keyboard does not cover the form.
            let done = app.buttons["onboarding.dismissNumberPad"]
            XCTAssertTrue(done.waitForExistence(timeout: 5), "Number pad must offer a way to finish entry")
            done.tap()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
            XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, "Done must dismiss the keyboard")
        }
        enter("Feet", "5")
        enter("Inches", commaDecimal ? "6,25" : "6.25")
        enter("Weight", commaDecimal ? "140,5" : "140.5")
        enter("Age", "40")
        finishNumberEntry()
        app.buttons["Other"].tap()
        app.buttons["Select activity level"].tap()
        app.buttons["Moderate"].tap()
        let next = app.buttons["onboarding.next"]
        let ready = NSPredicate(format: "exists == true AND enabled == true")
        let readyResult = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: next)], timeout: 5)
        guard readyResult == .completed else { return XCTFail("Basic Info Next did not enable after valid entries. " + app.debugDescription) }
        // A scrollable, offscreen child can report hittable. Reveal it before tapping.
        let viewport = app.windows.firstMatch.frame
        for _ in 0..<4 where !viewport.contains(next.frame) || !next.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }
        guard viewport.contains(next.frame), next.isHittable else { return XCTFail("Basic Info Next is offscreen or covered. " + app.debugDescription) }
        next.tap()
        guard app.staticTexts["Your Goals"].waitForExistence(timeout: 5) else {
            return XCTFail("Tapping enabled Basic Info Next did not show Goals. " + app.debugDescription)
        }
        let gain = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Gain Weight")).firstMatch
        gain.tap()
        enter("Target weight", commaDecimal ? "145,75" : "145.75")
        finishNumberEntry()
        if commaDecimal {
            next.tap()
            XCTAssertTrue(app.staticTexts["Dietary Preferences"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["Back"].tap()
            let target = app.textFields["Target weight"]
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            XCTAssertEqual(target.value as? String, "145,75")
        }
        for step in ["Dietary Preferences", "Meal Timing", "Budget", "Summary"] {
            next.tap()
            XCTAssertTrue(app.staticTexts[step].firstMatch.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(app.staticTexts["Review Your Profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[commaDecimal ? "66,25 in" : "66.25 in"].exists)
        XCTAssertTrue(app.staticTexts[commaDecimal ? "140,5 lb" : "140.5 lb"].exists)
        XCTAssertTrue(app.staticTexts[commaDecimal ? "145,75 lb" : "145.75 lb"].exists)
    }

    @MainActor
    func testLandscapeHeightFieldsRemainReachableWithKeyboardOpen() {
        let device = XCUIDevice.shared
        device.orientation = .landscapeLeft
        defer { device.orientation = .portrait }
        let app = launchOnboarding()
        app.buttons["onboarding.manualEntry"].tap()
        let feet = app.textFields["Feet"], inches = app.textFields["Inches"]
        XCTAssertTrue(feet.waitForExistence(timeout: 5))
        feet.tap()
        feet.typeText("5")
        inches.tap()
        inches.typeText("6.25")
        XCTAssertEqual(inches.value as? String, "6.25")
    }

    @MainActor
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
