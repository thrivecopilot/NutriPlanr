#if DEBUG
import XCTest

@MainActor
final class ProfileRevisionUITests: XCTestCase {
    private func launch(_ seed: String?) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-profileRepairUITest"] + (seed.map { ["-profileSeed", $0] } ?? [])
        app.launch()
        return app
    }

    func testMissingAndMalformedDoNotRouteToHomeOrSilentlyFillRepair() {
        for seed in ["missing", "malformed"] {
            let app = launch(seed)
            let repair = app.buttons["repairProfile"]
            XCTAssertTrue(repair.waitForExistence(timeout: 5))
            XCTAssertFalse(app.tabBars.buttons["Dashboard"].exists)
            repair.tap()
            XCTAssertFalse(app.buttons["saveProfile"].isEnabled)
            XCTAssertEqual(app.textFields["profileHeight"].value as? String, "Required")
            app.buttons["Cancel"].tap()
            XCTAssertTrue(repair.waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testRepairAndRelaunchUseCorrectedDetails() {
        let app = launch("invalid")
        app.buttons["repairProfile"].tap()
        let age = app.textFields["profileAge"]
        age.tap()
        age.typeText(XCUIKeyboardKey.delete.rawValue + "37")
        app.buttons["saveProfile"].tap()
        XCTAssertTrue(app.tabBars.buttons["Dashboard"].waitForExistence(timeout: 5))
        app.terminate()
        let reopened = launch(nil)
        reopened.tabBars.buttons["Profile"].tap()
        XCTAssertTrue(reopened.staticTexts["37 years"].exists)
    }

    func testCancellingAndSavingRestrictionHaveDifferentEffectsOnWeek() {
        let app = launch("valid")
        let tabs = app.tabBars
        tabs.buttons["Nutrition"].tap()
        app.buttons["weeklyPlanGenerate"].tap()
        app.alerts["Review saved profile"].buttons["Generate sample week"].tap()
        XCTAssertTrue(app.staticTexts["weeklyPlanSaved"].waitForExistence(timeout: 5))

        for save in [false, true] {
            tabs.buttons["Profile"].tap()
            app.buttons["editProfile"].tap()
            let restrictions = app.buttons["Dietary restrictions"]
            for _ in 0..<4 where !restrictions.isHittable { app.swipeUp() }
            restrictions.tap()
            app.switches["restriction-vegan"].tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
            if save { app.buttons["saveProfile"].tap() } else { app.buttons["Cancel"].tap() }
            tabs.buttons["Nutrition"].tap()
            if save {
                XCTAssertTrue(app.staticTexts["Saved week needs review"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.staticTexts["weeklyPlanDay1"].exists)
            } else {
                XCTAssertTrue(app.staticTexts["weeklyPlanSaved"].waitForExistence(timeout: 5))
            }
        }
    }
}
#endif
