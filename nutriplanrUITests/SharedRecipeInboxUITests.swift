import XCTest

final class SharedRecipeInboxUITests: XCTestCase {
    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testPendingLinkWaitsAcrossCancelAndRelaunchThenSavesOnce() throws {
        let app = XCUIApplication()
        app.launchEnvironment["NUTRIPLANR_SYNTHETIC_SHARE_QUEUE"] = UUID().uuidString
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid", "-seedSyntheticPendingShare"]
        app.launch()
        func openInbox() {
            let recipes = app.tabBars.buttons["Recipes"]
            XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        }
        openInbox()
        let pending = app.buttons["pendingShare-SyntheticShareUI"]
        let draft = app.buttons["inboxDraft-SyntheticShareUI"]
        XCTAssertTrue(pending.waitForExistence(timeout: 5)); XCTAssertFalse(draft.exists)
        pending.tap(); app.buttons["Not now"].tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5)); XCTAssertFalse(draft.exists)
        app.terminate(); app.launchArguments = ["-profileRepairUITest"]; app.launch(); openInbox()
        XCTAssertTrue(pending.waitForExistence(timeout: 5)); pending.tap()
        app.buttons["confirmPendingShare"].tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5)); XCTAssertFalse(pending.exists)
        app.terminate(); app.launch(); openInbox()
        XCTAssertTrue(draft.waitForExistence(timeout: 5)); XCTAssertFalse(pending.exists)
    }
    /// Exercises a real UIActivityViewController and embedded extension using a
    /// synthetic URL. This is not a claim about Instagram's actual share payload.
    @MainActor
    func testSystemShareQueuesSyntheticURLForExplicitHostReview() throws {
        try systemShare(cancelText: false)
    }

    @MainActor
    func testSystemShareAcceptsSingleTextLinkAndCancelWritesNothing() throws {
        try systemShare(cancelText: true)
    }

    @MainActor
    func testSystemShareQueuesURLWithoutRichPreview() throws {
        try systemShare(cancelText: false, bareURL: true)
    }

    @MainActor
    private func systemShare(cancelText: Bool, bareURL: Bool = false) throws {
        let app = XCUIApplication()
        let route = cancelText ? "syntheticRecipeShareTextHost" : (bareURL ? "syntheticRecipeBareURLHost" : "syntheticRecipeShareHost")
        let sourceID = bareURL ? "SyntheticBareURL" : "SyntheticSystemShare"
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid", "-"+route]
        app.launch()
        let recipes = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        app.buttons[route].tap()
        let sheet = app.descendants(matching: .any)
        func visible(_ label: String) -> XCUIElement {
            sheet.matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d OR elementType == %d)", label, XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.staticText.rawValue)).firstMatch
        }
        var destination = visible("NutriPlanr")
        if !destination.waitForExistence(timeout: 2) || !destination.isHittable {
            let more = visible("More")
            XCTAssertTrue(more.waitForExistence(timeout: 4)); more.tap()
            destination = visible("NutriPlanr")
        }
        XCTAssertTrue(destination.waitForExistence(timeout: 8), app.debugDescription); destination.tap()
        let confirm = app.buttons["Queue for review"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: confirm)], timeout: 5), .completed)
        if cancelText {
            app.buttons["Cancel"].tap()
            app.terminate(); app.launchArguments = ["-profileRepairUITest"]; app.launch()
            XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
            XCTAssertTrue(app.textFields["inboxURL"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["pendingShare-SyntheticTextCancel"].exists)
            XCTAssertFalse(app.buttons["inboxDraft-SyntheticTextCancel"].exists)
            return
        }
        confirm.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5)); app.buttons["Done"].tap()
        let pending = app.buttons["pendingShare-\(sourceID)"]
        // A share sheet presented by NutriPlanr itself may not change scenePhase.
        // Navigate to the inbox as someone returning from a separate host would.
        app.terminate(); app.launchArguments = ["-profileRepairUITest"]; app.launch()
        XCTAssertTrue(recipes.waitForExistence(timeout: 8)); recipes.tap()
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["inboxDraft-\(sourceID)"].exists)
        pending.tap(); app.buttons["confirmPendingShare"].tap()
        XCTAssertTrue(app.buttons["inboxDraft-\(sourceID)"].waitForExistence(timeout: 5))
    }
    #endif
}
