import XCTest

final class RecipeDiscoveryUITests: XCTestCase {
    #if DEBUG
    @MainActor func testSearchRetryPreviewAndReadOfflineSource() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid", "-discoveryFailFirstUITest"]
        app.launch()
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 8))
        recipes.tap()
        let entry = app.buttons["openRecipeDiscovery"]
        if !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        XCTAssertFalse(app.buttons["submitDiscovery"].isEnabled)
        app.textFields["discoveryKeyword"].tap()
        app.textFields["discoveryKeyword"].typeText("soup")
        app.textFields["discoveryIngredient"].tap()
        app.textFields["discoveryIngredient"].typeText("rice\n")
        let retry = app.buttons["Retry search"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5)); retry.tap()
        let result = app.buttons["discoveryResult-tomato-rice-soup"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["discoveryResult-ginger-carrot-soup"].exists)
        result.tap()
        XCTAssertTrue(app.staticTexts["tomato"].exists)
        app.buttons["Read sample source"].tap()
        XCTAssertTrue(app.staticTexts["nutriplanr-demo://recipes/tomato-rice-soup"].waitForExistence(timeout: 5))
    }
    #endif
}
