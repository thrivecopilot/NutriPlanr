import XCTest

final class RecipeInboxUITests: XCTestCase {
    #if DEBUG
    @MainActor
    func testCopyReviewCancelSaveEditRelaunchAndRemove() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // Existing Debug-only fixture makes an isolated profile. A new UUID
        // from this seed gives every test its own private on-disk inbox.
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid"]
        app.launch()
        func inbox() {
            let tab = app.tabBars.buttons["Recipes"]
            XCTAssertTrue(tab.waitForExistence(timeout: 8)); tab.tap()
        }
        inbox()
        let field = app.textFields["inboxURL"]
        field.tap(); field.typeText("https://instagram.com/p/SyntheticInboxUI/")
        app.buttons["Review link"].tap()
        XCTAssertFalse(app.buttons["saveInboxSelection"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["inboxDraft-SyntheticInboxUI"].exists)
        app.buttons["Review link"].tap()
        app.buttons["reviewPost-SyntheticInboxUI"].tap()
        app.buttons["saveInboxSelection"].tap()
        let draft = app.buttons["inboxDraft-SyntheticInboxUI"]
        XCTAssertTrue(draft.waitForExistence(timeout: 5)); draft.tap()
        let title = app.textFields["draftTitle"]
        title.tap(); title.typeText("Synthetic bowl")
        app.buttons["saveInboxDraft"].tap()
        app.terminate()
        app.launchArguments = ["-profileRepairUITest"]
        app.launch(); inbox()
        XCTAssertTrue(draft.waitForExistence(timeout: 5)); draft.tap()
        XCTAssertEqual(title.value as? String, "Synthetic bowl")
        app.buttons["Remove draft"].tap(); app.sheets.buttons["Remove draft"].tap()
        XCTAssertTrue(app.staticTexts["No saved drafts yet."].waitForExistence(timeout: 5))
    }
    #endif
}
