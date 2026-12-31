#if DEBUG
import XCTest

final class RecipeShoppingReviewUITests: XCTestCase {
    @MainActor
    func testSavedRecipeToShoppingPreviewWithoutChangingDraftOrSending() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest", "-profileSeed", "valid"]
        app.launch()

        func reveal(_ element: XCUIElement, downward: Bool = false) {
            for _ in 0..<8 {
                if element.exists, element.isHittable,
                   app.frame.insetBy(dx: 0, dy: 82).contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) { return }
                if downward { app.swipeDown() } else { app.swipeUp() }
            }
        }
        let tab = app.tabBars.buttons["Recipes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 8)); tab.tap()
        let link = app.textFields["inboxURL"]
        link.tap(); link.typeText("https://instagram.com/p/FixtureShoppingUI/")
        app.buttons["Review link"].tap()
        app.buttons["reviewPost-FixtureShoppingUI"].tap()
        app.buttons["saveInboxSelection"].tap()
        let saved = app.buttons["inboxDraft-FixtureShoppingUI"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()

        let source = app.descendants(matching: .any).matching(identifier: "inboxDraftIngredients").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap(); source.typeText("200 g cooked rice\nSalt to taste")
        let reviewLink = app.buttons["recipeShoppingReview"]
        XCTAssertFalse(reviewLink.isEnabled)
        app.buttons["saveInboxDraft"].tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()
        reveal(reviewLink); XCTAssertTrue(reviewLink.isEnabled); reviewLink.tap()

        let preview = app.buttons["previewShoppingDraft"]
        let include = app.buttons["Include 200 g cooked rice"]
        reveal(include)
        XCTAssertTrue(include.waitForExistence(timeout: 5)); XCTAssertFalse(include.isSelected)
        XCTAssertFalse(preview.isEnabled)
        include.tap()
        let name = app.textFields["Shopping name"]
        reveal(name)
        XCTAssertEqual(name.value as? String, "cooked rice")
        let count = app.textFields["Purchase count (optional)"]
        reveal(count); XCTAssertTrue(count.exists)
        XCTAssertNotEqual(count.value as? String, "200")
        reveal(preview); preview.tap()
        let outgoing = app.staticTexts["shoppingShareContents"]
        XCTAssertTrue(outgoing.waitForExistence(timeout: 5))
        XCTAssertTrue(outgoing.label.contains("cooked rice — amount not set"))
        XCTAssertFalse(outgoing.label.contains("200 g"))
        XCTAssertFalse(outgoing.label.contains("Salt to taste"))
        XCTAssertFalse(outgoing.label.contains("FixtureShoppingUI"))
        XCTAssertFalse(outgoing.label.contains("instagram"))
        XCTAssertTrue(app.buttons["shareReviewedShoppingList"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "cannot be sent to a shopping provider")).firstMatch.exists)
        // Do not open share sheet or send to a destination.
        app.buttons["Edit"].tap()
        reveal(count, downward: true)
        count.tap(); count.typeText("2")
        // Use the numeric keypad Done action before selecting the purchase unit.
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5)); done.tap()
        let unit = app.buttons["shoppingPurchaseUnit"]
        reveal(unit); unit.tap()
        app.buttons["Package"].tap()
        reveal(preview); preview.tap()
        XCTAssertTrue(outgoing.waitForExistence(timeout: 5))
        XCTAssertTrue(outgoing.label.contains("cooked rice — 2 packages"))
        XCTAssertFalse(outgoing.label.contains("200 g"))
        app.buttons["Edit"].tap()
        let back = app.navigationBars["Review shopping list"].buttons.firstMatch
        XCTAssertTrue(back.exists); back.tap()
        XCTAssertTrue(reviewLink.waitForExistence(timeout: 5))
        reveal(reviewLink); reviewLink.tap()
        reveal(include); XCTAssertFalse(include.isSelected)
        reveal(preview); XCTAssertFalse(preview.isEnabled)
        app.navigationBars["Review shopping list"].buttons.firstMatch.tap()
        app.buttons["Cancel"].tap()
        // The saved original remains available after cancelling the shopping review.
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); saved.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue((source.value as? String ?? "").contains("200 g cooked rice"))
        XCTAssertTrue((source.value as? String ?? "").contains("Salt to taste"))
    }
}
#endif
