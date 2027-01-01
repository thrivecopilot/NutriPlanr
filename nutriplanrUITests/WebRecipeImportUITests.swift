#if DEBUG
import XCTest

final class WebRecipeImportUITests: XCTestCase {
    @MainActor
    func testChooseRecipeCancelThenSaveAndReviewOnlyItsIngredients() {
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid", "-webRecipeUITestPage"]
        app.launch()
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        let web = app.buttons["webRecipeInbox"]
        if !web.isHittable { app.swipeUp() }
        XCTAssertTrue(web.waitForExistence(timeout: 5)); web.tap()
        app.buttons["Review test webpage"].tap()
        app.buttons["Demo beans"].tap()
        XCTAssertTrue(app.navigationBars["Review webpage"].exists)
        XCTAssertTrue(app.staticTexts["https://recipes.example/beans"].exists)
        app.buttons["Cancel"].tap()
        app.buttons["Demo rice"].tap()
        app.buttons["Save"].tap()
        app.buttons["Demo rice"].tap()
        let review = app.buttons["webRecipeShopping"]
        if !review.isHittable { app.swipeUp() }; review.tap()
        app.buttons["Include 1 cup rice"].tap()
        XCTAssertFalse(app.buttons["Include 1 cup beans"].exists)
        let preview = app.buttons["previewShoppingDraft"]
        if !preview.isHittable { app.swipeUp() }; preview.tap()
        let contents = app.staticTexts["shoppingShareContents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 5))
        XCTAssertTrue(contents.label.contains("rice")); XCTAssertTrue(contents.label.contains("amount not set"))
        XCTAssertFalse(contents.label.contains("recipes.example"))
    }
}
#endif
