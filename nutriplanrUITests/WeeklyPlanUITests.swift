#if DEBUG
import XCTest

final class WeeklyPlanUITests: XCTestCase {
    @MainActor
    func testBothEntryPointsAndRelaunchRestoreSavedWeek() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"]
        app.launch()
        let dashboardAction = app.buttons["dashboardMealPlan"]
        XCTAssertTrue(dashboardAction.waitForExistence(timeout: 5))
        if !dashboardAction.isHittable { app.swipeUp() }
        dashboardAction.tap()
        let generate = app.buttons["weeklyPlanGenerate"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()
        let confirmation = app.alerts["Review saved profile"].buttons["Generate sample week"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()
        let saved = app.staticTexts["weeklyPlanSaved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        let day = app.staticTexts["weeklyPlanDay1"]
        XCTAssertTrue(day.exists)

        app.tabBars.buttons["Dashboard"].tap()
        app.tabBars.buttons["Nutrition"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(day.exists)

        app.terminate()
        app.launchArguments = ["-weeklyPlanUITest"]
        app.launch()
        app.tabBars.buttons["Nutrition"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(day.exists)
        let grocery = app.buttons["weeklyGroceryList"]
        XCTAssertTrue(grocery.waitForExistence(timeout: 5))
        grocery.tap()
        XCTAssertTrue(app.navigationBars["Grocery list"].waitForExistence(timeout: 5))
        let preparationRow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Recipe amount:", "Amount to buy: not verified")
        ).first
        XCTAssertTrue(preparationRow.waitForExistence(timeout: 5))
    }
}
#endif
