import XCTest

final class RecipeReimportUITests: XCTestCase {
    #if DEBUG
    @MainActor
    func testRepeatedPostExplainsNoChangeBeforeConfirming() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid"]
        app.launch()
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        let url = "https://instagram.com/p/SyntheticRepeatUI/"
        func review() {
            let field = app.textFields["inboxURL"]
            XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(url)
            app.buttons["Review link"].tap()
        }
        review()
        let row = app.buttons["reviewPost-SyntheticRepeatUI"]
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.tap()
        let confirm = app.buttons["saveInboxSelection"]
        XCTAssertEqual(confirm.label, "Save (1)"); confirm.tap()
        let saved = app.buttons["inboxDraft-SyntheticRepeatUI"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()
        let name = app.textFields["draftTitle"]; name.tap(); name.typeText("My saved recipe")
        app.buttons["saveInboxDraft"].tap()
        review()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("My saved recipe"))
        XCTAssertTrue(row.label.contains("Already saved")); XCTAssertTrue(row.label.contains("No changes"))
        XCTAssertTrue(row.label.contains("No saved ingredients"))
        row.tap(); XCTAssertEqual(confirm.label, "Done"); confirm.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "inboxDraft-SyntheticRepeatUI").count, 1)
    }
    #endif
}
