#if DEBUG
import XCTest

final class WeeklyPlanUITests: XCTestCase {
    @MainActor
    func testSelfReportedMealCountPersistsAndCanBeUndone() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"]
        app.launch()
        app.buttons["dashboardMealPlan"].tap()
        app.buttons["weeklyPlanGenerate"].tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        let summary = app.staticTexts["weeklyConfirmationCount"], confirm = app.buttons["confirmMeal-1-breakfast"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let original = summary.label
        XCTAssertTrue(original.hasPrefix("Self-reported: 0 of "))
        if !confirm.isHittable { app.swipeUp() }
        confirm.tap()
        XCTAssertEqual(summary.label, original.replacingOccurrences(of: "Self-reported: 0", with: "Self-reported: 1"))
        app.terminate()
        app.launchArguments = ["-weeklyPlanUITest"]
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.hasPrefix("Self-reported: 1 of "))
        XCTAssertTrue(confirm.label.contains("Undo"))
        if !confirm.isHittable { app.swipeUp() }
        confirm.tap()
        XCTAssertEqual(summary.label, original)
    }

    @MainActor
    func testSwapToAnotherEligibleRecipe() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset", "-weeklyPlanUITestUnrestricted"]
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        app.buttons["weeklyPlanGenerate"].tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        let row = app.descendants(matching: .any)["meal-1-breakfast"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let names = ["Bean and grain bowl", "Chicken and grain bowl"]
        _ = try XCTUnwrap(names.first { row.label.contains($0) })
        let replacement = try XCTUnwrap(names.first { !row.label.contains($0) })
        app.buttons["editMeal-1-breakfast"].tap()
        app.buttons["mealRecipe"].tap()
        app.buttons[replacement].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(replacement))
    }

    @MainActor
    func testRestrictedMealEditCancelSaveAndRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"]
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        app.buttons["weeklyPlanGenerate"].tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        let edit = app.buttons["editMeal-1-breakfast"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(app.staticTexts["noMealReplacement"].waitForExistence(timeout: 5))
        let choices = app.segmentedControls["mealServings"].buttons
        let original = try XCTUnwrap(choices.allElementsBoundByIndex.first { $0.isSelected }?.label)
        let changed = try XCTUnwrap(choices.allElementsBoundByIndex.first { !$0.isSelected }?.label)
        choices[changed].tap()
        app.buttons["Cancel"].tap()
        edit.tap()
        XCTAssertTrue(choices[original].isSelected)
        choices[changed].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-weeklyPlanUITest"]
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(choices[changed].waitForExistence(timeout: 5))
        XCTAssertTrue(choices[changed].isSelected)
        app.buttons["Cancel"].tap()
        app.buttons["weeklyGroceryList"].tap()
        XCTAssertTrue(app.navigationBars["Grocery list"].waitForExistence(timeout: 5))
    }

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

        app.tabBars.buttons["Home"].tap()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(day.exists)

        app.terminate()
        app.launchArguments = ["-weeklyPlanUITest"]
        app.launch()
        app.tabBars.buttons["Plan"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(day.exists)
        let grocery = app.buttons["weeklyGroceryList"]
        XCTAssertTrue(grocery.waitForExistence(timeout: 5))
        grocery.tap()
        XCTAssertTrue(app.navigationBars["Grocery list"].waitForExistence(timeout: 5))
        let preparationRow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Recipe amount:", "Amount to buy: not verified")
        ).firstMatch
        XCTAssertTrue(preparationRow.waitForExistence(timeout: 5))
    }
}
#endif
