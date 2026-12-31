#if DEBUG
import XCTest

final class ShoppingReviewUITests: XCTestCase {
    @MainActor
    func testSavedWeekToSelectedShoppingPreviewAndBackWithoutSending() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"]
        app.launch()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<7 {
                if element.exists, app.frame.insetBy(dx: 0, dy: 82).contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) { return }
                app.swipeUp()
            }
        }
        let plan = app.buttons["dashboardMealPlan"]
        reveal(plan); plan.tap()
        let generate = app.buttons["weeklyPlanGenerate"]
        reveal(generate); generate.tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        let groceries = app.buttons["weeklyGroceryList"]
        XCTAssertTrue(groceries.waitForExistence(timeout: 5))
        reveal(groceries); groceries.tap()
        app.buttons["reviewShoppingList"].tap()
        let preview = app.buttons["previewShoppingDraft"]
        XCTAssertFalse(preview.isEnabled)
        let include = app.buttons["Include Cooked beans (fixture)"]
        XCTAssertTrue(include.waitForExistence(timeout: 5))
        include.tap()
        XCTAssertTrue(include.isSelected, app.debugDescription)
        reveal(preview)
        XCTAssertTrue(preview.isEnabled, app.debugDescription)
        preview.tap()
        let exported = app.staticTexts["shoppingShareContents"]
        guard exported.waitForExistence(timeout: 5) else {
            XCTFail("The reviewed list was not shown: " + app.debugDescription); return
        }
        XCTAssertTrue(exported.label.contains("sample shopping list"))
        XCTAssertTrue(exported.label.contains("Cooked beans (fixture) — amount not set"))
        XCTAssertFalse(exported.label.contains("Cooked grain"))
        XCTAssertFalse(exported.label.contains("Recipe uses"))
        XCTAssertTrue(app.buttons["shareReviewedShoppingList"].exists)
        // Do not send to any destination. Edit and deselect; stale preview must disappear.
        app.buttons["Edit"].tap()
        for _ in 0..<3 where !include.isHittable { app.swipeDown() }
        include.tap()
        reveal(preview)
        XCTAssertFalse(preview.isEnabled)
        XCTAssertFalse(exported.exists)
    }
}
#endif
