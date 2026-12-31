#if DEBUG
import XCTest

final class KrogerDemoUITests: XCTestCase {
    @MainActor
    func testSavedWeekToOfflineKrogerReview() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-weeklyPlanUITest", "-weeklyPlanUITestReset"]
        app.launch()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 {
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
        app.buttons["Include Cooked beans (fixture)"].tap()
        let preview = app.buttons["previewShoppingDraft"]
        reveal(preview); preview.tap()
        let demo = app.buttons["krogerDemo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        let store = app.buttons["krogerDemoStore"]
        XCTAssertTrue(store.waitForExistence(timeout: 5))
        store.tap()
        app.buttons["Ralphs demo store A"].tap()
        let product = app.buttons["krogerProduct-0-DEMO-101"]
        reveal(product)
        XCTAssertTrue(product.exists)
        product.tap()
        XCTAssertTrue(product.isSelected)
        let count = app.textFields["krogerCount-0"]
        reveal(count); count.tap(); count.typeText("2")
        app.buttons["Done"].tap()
        let confirm = app.buttons["krogerReviewAdd"]
        reveal(confirm)
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        XCTAssertTrue(app.alerts["Simulate add to cart?"].waitForExistence(timeout: 5))
        app.alerts["Simulate add to cart?"].buttons["Simulate add"].tap()
        XCTAssertTrue(app.staticTexts["krogerDemoComplete"].waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.exists)
    }
}
#endif
