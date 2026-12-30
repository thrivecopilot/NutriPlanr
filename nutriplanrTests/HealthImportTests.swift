import Foundation
import Testing
@testable import nutriplanr

struct HealthImportTests {
    @Test func profileReviewUsesStoredUnitsAndKeepsFractionalValues() {
        let us = Locale(identifier: "en_US")
        var profile = UserProfile()
        profile.height = 66
        profile.weight = 140
        #expect(profile.summaryHeight(locale: us) == "66 in")
        #expect(profile.summaryWeight(locale: us) == "140 lb")
        #expect(profile.summaryTargetWeight(locale: us) == nil)
        profile.height = 66.25
        profile.weight = 140.5
        profile.targetWeight = 145.75
        #expect(profile.summaryHeight(locale: us) == "66.25 in")
        #expect(profile.summaryWeight(locale: us) == "140.5 lb")
        #expect(profile.summaryTargetWeight(locale: us) == "145.75 lb")
        #expect(profile.createUser().targetWeight == 145.75)
    }

    @Test func deniedOrUnavailableImportRequiresManualEntry() {
        var profile = UserProfile()
        profile.applyHealthImport(nil)

        #expect(!profile.hasBasicInfo)
        #expect(profile.height == 0)
        #expect(profile.weight == 0)
        #expect(profile.age == 0)
        #expect(!profile.hasGender)
        #expect(!profile.hasActivityLevel)
        #expect(!profile.useHealthKit)
    }

    @Test func emptyImportNeverConfirmsDefaults() {
        var profile = UserProfile()
        profile.applyHealthImport(HealthKitData())

        #expect(!profile.hasBasicInfo)
        #expect(profile.height == 0)
        #expect(profile.weight == 0)
        #expect(profile.age == 0)
        #expect(!profile.hasGender)
        #expect(!profile.hasActivityLevel)
        #expect(!profile.useHealthKit)
    }

    @Test func partialImportPreservesValidFields() {
        var data = HealthKitData()
        data.height = 63.25
        data.weight = 137.5
        var profile = UserProfile()
        profile.applyHealthImport(data)

        #expect(profile.useHealthKit)
        #expect(profile.height == 63.25)
        #expect(profile.weight == 137.5)
        #expect(profile.age == 0)
        #expect(!profile.hasGender)
        #expect(!profile.hasBasicInfo)
        profile.age = 41
        profile.selectGender(.other)
        #expect(!profile.hasBasicInfo)
        profile.selectActivityLevel(.moderate)
        #expect(profile.hasBasicInfo)
        let user = profile.createUser()
        #expect(user.height == 63.25)
        #expect(user.weight == 137.5)
        #expect(user.age == 41)
    }

    @Test func validImportStillNeedsActivityChoice() {
        var data = HealthKitData()
        data.height = 68.75
        data.weight = 153.25
        data.age = 46
        data.gender = .female
        var profile = UserProfile()
        profile.applyHealthImport(data)

        #expect(profile.hasGender)
        #expect(profile.gender == .female)
        #expect(!profile.hasActivityLevel)
        #expect(!profile.hasBasicInfo)
        profile.selectActivityLevel(.moderate)
        #expect(profile.hasBasicInfo)
        #expect(profile.createUser().targetCalories == profile.calculateTargetCalories())
    }

    @Test(arguments: [0.0, -1.0, Double.nan, Double.infinity, -Double.infinity, Double(Int.max)])
    func invalidMeasurementsAreNotImported(invalid: Double) {
        var data = HealthKitData()
        data.height = invalid
        data.weight = invalid
        data.age = -1
        var profile = UserProfile()
        profile.applyHealthImport(data)
        profile.selectGender(.male)
        profile.selectActivityLevel(.moderate)

        #expect(!profile.hasBasicInfo)
        #expect(profile.height == 0)
        #expect(profile.weight == 0)
        #expect(profile.age == 0)
    }

    @Test func manualEntryAndClearedValuesAreValidated() {
        var profile = UserProfile()
        #expect(!profile.hasBasicInfo)
        profile.height = 64
        profile.weight = 142
        profile.age = 39
        profile.selectGender(.other)
        profile.selectActivityLevel(.moderate)
        #expect(profile.hasBasicInfo)
        profile.weight = 0
        #expect(!profile.hasBasicInfo)
        profile.weight = 142
        profile.selectActivityLevel(nil)
        #expect(!profile.hasBasicInfo)
        profile.selectActivityLevel(.moderate)
        profile.selectGender(nil)
        #expect(!profile.hasBasicInfo)
    }
}
