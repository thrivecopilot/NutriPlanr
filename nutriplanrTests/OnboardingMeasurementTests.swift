import Foundation
import XCTest
@testable import nutriplanr

final class OnboardingMeasurementTests: XCTestCase {
    let us = Locale(identifier: "en_US")
    let fr = Locale(identifier: "fr_FR")
    let de = Locale(identifier: "de_DE")

    func testLocalizedKeyboardEntriesProduceSamePersistedMeasurements() {
        for (locale, inches, weight, target) in [(us, "6.25", "140.5", "145.75"),
                                                 (fr, "6,25", "140,5", "145,75"),
                                                 (de, "6,25", "140,5", "145,75")] {
            var profile = UserProfile()
            profile.age = 40
            profile.selectGender(.other)
            profile.selectActivityLevel(.moderate)
            profile.primaryGoal = .gainWeight
            profile.enterHeight(feet: "5", inches: inches, locale: locale)
            profile.enterWeight(weight, locale: locale)
            profile.enterTargetWeight(target, locale: locale)
            XCTAssertTrue(profile.hasBasicInfo)
            XCTAssertTrue(profile.canContinueGoals)
            let saved = profile.createUser()
            XCTAssertEqual(saved.height, 66.25)
            XCTAssertEqual(saved.weight, 140.5)
            XCTAssertEqual(saved.targetWeight, 145.75)
            XCTAssertEqual(profile.targetEntryText(locale: locale), target)
        }
    }

    func testUngroupedEditingRejectsAmbiguousInputsWithoutRetainingPriorValue() {
        var profile = UserProfile()
        profile.primaryGoal = .loseWeight
        for (locale, invalid) in [(us,"1,234"),(fr,"1 234,5"),(de,"1.234,5"),(de,"1.234"),(us,"1.2.3"),(us,"0x1p2")] {
            profile.enterWeight("140", locale: locale)
            profile.enterWeight(invalid, locale: locale)
            XCTAssertEqual(profile.weight, 0)
            profile.enterTargetWeight("145", locale: locale)
            profile.enterTargetWeight(invalid, locale: locale)
            XCTAssertNil(profile.createUser().targetWeight)
            XCTAssertEqual(profile.targetEntryText(locale: locale), invalid)
            XCTAssertFalse(profile.canContinueGoals)
        }
    }

    func testRemovingOrCorrectingOptionalTargetClearsStaleValue() {
        var profile = UserProfile()
        profile.primaryGoal = .gainWeight
        profile.enterTargetWeight("145,75", locale: fr)
        profile.enterTargetWeight("", locale: fr)
        XCTAssertTrue(profile.canContinueGoals)
        XCTAssertNil(profile.createUser().targetWeight)
        profile.enterTargetWeight("0", locale: fr)
        XCTAssertFalse(profile.canContinueGoals)
        XCTAssertNil(profile.createUser().targetWeight)
        profile.enterTargetWeight("146,125", locale: fr)
        XCTAssertEqual(profile.createUser().targetWeight, 146.125)
        XCTAssertTrue(profile.canContinueGoals)
    }

    func testImportedFractionsRemainExactForEditingAndReentry() {
        var profile = UserProfile()
        for number in [0.125, 6.25, 140.0005, 145.75, 177.123456789, 1e-8] {
            profile.targetWeight = number
            let editable = profile.targetEntryText(locale: fr)
            XCTAssertEqual(UserProfile.measurementNumber(editable, locale: fr), number)
        }
        profile.enterHeight(feet: "5", inches: "12", locale: fr)
        XCTAssertEqual(profile.height, 0)
        profile.enterHeight(feet: "5", inches: "0", locale: fr)
        XCTAssertEqual(profile.height, 60)
    }

    func testLocalizedDecimalDigitsAndIntegerFields() {
        let arabic = Locale(identifier: "ar_EG")
        let separator = arabic.decimalSeparator ?? "."
        var profile = UserProfile()
        profile.enterHeight(feet: "٥", inches: "٦" + separator + "٢٥", locale: arabic)
        profile.enterWeight("١٤٠" + separator + "٥", locale: arabic)
        XCTAssertEqual(profile.height, 66.25)
        XCTAssertEqual(profile.weight, 140.5)
        XCTAssertEqual(UserProfile.entryInteger("٤٠"), 40)
        XCTAssertNil(UserProfile.entryInteger("4.0"))
    }
}
