import XCTest

/// All inputs and attachments in this suite are synthetic. No HealthKit access.
final class PlannerPresentationUITests: XCTestCase {
    #if DEBUG
    @MainActor
    private func readyWeek(extra: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"] + extra
        app.launch()
        XCTAssertFalse(app.buttons["dashboardGroceries"].exists)
        let open = app.buttons["dashboardMealPlan"]
        for _ in 0..<6 where !open.isHittable { app.swipeUp() }
        open.tap()
        let generate = app.buttons["weeklyPlanGenerate"]
        for _ in 0..<6 where !generate.isHittable { app.swipeUp() }
        generate.tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        XCTAssertTrue(app.staticTexts["weeklyPlanSaved"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    func testSelectAllSevenDaysAndEditOnlyTheSelectedDay() throws {
        let app = readyWeek()
        let energy = app.staticTexts["plannedEnergy"]
        let originalDayOne = energy.label
        for number in 1...7 {
            let button = app.buttons["chooseDay\(number)"]
            button.tap()
            XCTAssertTrue(app.staticTexts["weeklyPlanDay\(number)"].waitForExistence(timeout: 5))
            XCTAssertTrue(button.isSelected)
            if number > 1 { XCTAssertFalse(app.staticTexts["weeklyPlanDay\(number - 1)"].exists) }
        }

        let originalDaySeven = energy.label
        let edit = app.buttons["editMeal-7-breakfast"]
        edit.tap()
        let servings = app.segmentedControls["mealServings"].buttons
        let replacement = try XCTUnwrap(servings.allElementsBoundByIndex.first { !$0.isSelected })
        replacement.tap()
        app.buttons["Save"].tap()
        let updated = NSPredicate(format: "exists == true AND label != %@", originalDaySeven)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updated, object: energy)],
                                      timeout: 5), .completed)
        let first = app.buttons["chooseDay1"]
        first.tap()
        XCTAssertEqual(energy.label, originalDayOne)

        app.tabBars.buttons["Home"].tap()
        let groceries = app.buttons["dashboardGroceries"]
        XCTAssertTrue(groceries.waitForExistence(timeout: 5))
        groceries.tap()
        XCTAssertTrue(app.navigationBars["Grocery list"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        app.buttons["dashboardMealPlan"].tap()
        XCTAssertTrue(app.staticTexts["weeklyPlanSaved"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Grocery list"].exists)
        app.tabBars.buttons["Home"].tap()
        app.buttons["dashboardProfile"].tap()
        XCTAssertTrue(app.buttons["editProfile"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCaptureSyntheticSavedHomeAndPlan() {
        captureSyntheticWeek(scheme: "light", override: "-plannerPreviewLight")
    }

    @MainActor
    func testCaptureSyntheticSavedHomeAndPlanDark() {
        captureSyntheticWeek(scheme: "dark", override: "-plannerPreviewDark")
    }

    @MainActor
    private func captureSyntheticWeek(scheme: String, override: String) {
        let app = readyWeek(extra: ["-verifyPlannerTraits", override])
        XCTAssertEqual(app.staticTexts["plannerTitle"].firstMatch.value as? String, "\(scheme),standard")
        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        capture("NutriPlanr-Plan-synthetic")
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.buttons["dashboardGroceries"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["homeTitle"].value as? String, "\(scheme),standard")
        capture("NutriPlanr-Home-synthetic")
    }

    @MainActor
    func testLargeTextKeepsHomeAndDayActionsReachable() {
        let app = readyWeek(extra: ["-verifyPlannerTraits", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        let planTitle = app.staticTexts["plannerTitle"].firstMatch
        XCTAssertTrue((planTitle.value as? String)?.hasSuffix(",accessibility") == true)
        let choose7 = app.buttons["chooseDay7"]
        let scroll = app.scrollViews.firstMatch
        reveal(choose7, in: scroll)
        choose7.tap()
        XCTAssertTrue(app.staticTexts["weeklyPlanDay7"].waitForExistence(timeout: 5))
        XCTAssertTrue(choose7.isSelected)
        app.tabBars.buttons["Home"].tap()
        let groceries = app.buttons["dashboardGroceries"]
        reveal(groceries, in: app.scrollViews.firstMatch)
        groceries.tap()
        XCTAssertTrue(app.navigationBars["Grocery list"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func reveal(_ target: XCUIElement, in scroll: XCUIElement) {
        // Don't ask XCTest for activation points on a completely clipped AX
        // element. Move the live viewport with the same gesture a user makes.
        for attempt in 0..<12 {
            if target.exists, !target.frame.isEmpty,
               scroll.frame.insetBy(dx: 0, dy: 12).contains(CGPoint(x: target.frame.midX, y: target.frame.midY)) { return }
            // The prior tab or generation can retain a lower scroll position.
            // In that case first return toward the top, then move downward.
            let towardTop = attempt < 3
            scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardTop ? 0.3 : 0.72))
                .press(forDuration: 0.05, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardTop ? 0.72 : 0.3)))
        }
        XCTFail("Unable to scroll target into the viewport")
    }

    #else
    /// NSArgumentDomain provides an in-memory synthetic saved profile. No fixture or
    /// app-launch bypass is compiled into the shipping app; Debug's seed flags are absent.
    @MainActor
    func testReleaseNeverOffersSamplePlanningActions() throws {
        XCUIDevice.shared.orientation = .portrait
        let timing: [String: Any] = [
            "intermittentFasting": false, "fastingStartTime": 0, "fastingEndTime": 0,
            "noFoodAfter": 0, "includeBreakfast": true, "includeLunch": true,
            "includeDinner": true, "includeSnacks": false, "breakfastTime": 0,
            "lunchTime": 0, "dinnerTime": 0, "snackTime": 0
        ]
        let user: [String: Any] = [
            "id": "00000000-0000-4000-8000-000000000025", "height": 67,
            "weight": 145, "age": 35, "gender": "other", "activityLevel": "moderate",
            "primaryGoal": "maintain", "goalIntensity": "moderate", "weeklyBudget": 100,
            "healthImprovementGoals": [], "dietaryRestrictions": [], "cuisinePreferences": [],
            "mealTiming": timing
        ]
        let data = try JSONSerialization.data(withJSONObject: user)
        let app = XCUIApplication()
        app.launchArguments = ["-isOnboardingComplete", "YES", "-userData",
                               "<" + data.map { String(format: "%02x", $0) }.joined() + ">"]
        app.launch()
        XCTAssertTrue(app.buttons["dashboardProfile"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["dashboardMealPlan"].exists)
        XCTAssertFalse(app.buttons["dashboardGroceries"].exists)
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(app.staticTexts["Recipe catalog unavailable"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["weeklyPlanGenerate"].exists)
        XCTAssertFalse(app.buttons["weeklyGroceryList"].exists)
        XCTAssertFalse(app.staticTexts["weeklyPlanSaved"].exists)
    }
    #endif
}
