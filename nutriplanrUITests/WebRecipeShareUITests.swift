#if DEBUG && targetEnvironment(simulator)
import XCTest

final class WebRecipeShareUITests: XCTestCase {
    @MainActor
    func testActualSystemShareOpensWebSourceAndCancelKeepsReceipt() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid", "-syntheticWebShareHost"]
        app.launch()
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        app.buttons["syntheticWebShareHost"].tap()
        func named(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d OR elementType == %d)", name,
               XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.staticText.rawValue)).firstMatch
        }
        var dest = named("NutriPlanr")
        if !dest.waitForExistence(timeout: 2) || !dest.isHittable { named("More").tap(); dest = named("NutriPlanr") }
        XCTAssertTrue(dest.waitForExistence(timeout: 8)); dest.tap()
        let confirm = app.buttons["Queue for review"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: confirm)], timeout: 5), .completed)
        confirm.tap(); XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5)); app.buttons["Done"].tap()
        app.terminate(); app.launchArguments = ["-profileRepairUITest"]; app.launch()
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        let pending = app.buttons["pendingShare-web-share-test"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5)); pending.tap()
        let source = app.textFields["webRecipeSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5)); XCTAssertEqual(source.value as? String, "https://recipes.example/web-share-test")
        app.buttons["Not now"].tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5)); pending.tap()
        app.buttons["Enter a link manually"].tap()
        XCTAssertTrue(app.navigationBars["Review webpage"].waitForExistence(timeout: 5))
        app.textFields["webRecipeTitle"].tap(); app.textFields["webRecipeTitle"].typeText("Shared web bowl")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["webRecipeInbox"].waitForExistence(timeout: 6))
        XCTAssertFalse(pending.exists)
        let inbox = app.buttons["webRecipeInbox"]
        if !inbox.isHittable { app.swipeUp() }; inbox.tap()
        XCTAssertTrue(app.buttons["Shared web bowl"].waitForExistence(timeout: 5))
    }
}
#endif
