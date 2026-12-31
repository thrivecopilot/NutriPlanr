import Foundation
import Testing
@testable import nutriplanr

@MainActor
struct ProfileRevisionTests {
    private func sandbox(_ work: (UserDefaults) throws -> Void) throws {
        let suite = "SyntheticProfileRepair.\(UUID())"
        let d = try #require(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        try work(d)
    }

    private func fill(_ draft: inout ProfileRevision) {
        draft.height = "69.125"; draft.weight = "150.75"; draft.age = "36"
        draft.budget = "85.50"; draft.gender = .other; draft.activity = .moderate
        draft.goal = .maintain; draft.intensity = .slow; draft.timing.setIncluded(.lunch, true)
    }

    @Test func brokenCompletedProfilesStayInRecoveryUntilExplicitValidSave() throws {
        for broken in [nil, Data("synthetic broken record".utf8)] as [Data?] {
            try sandbox { defaults in
                defaults.set("keep", forKey: "unrelated")
                defaults.set(true, forKey: "isOnboardingComplete")
                defaults.set(broken, forKey: "userData")
                let app = AppStateManager(defaults: defaults)
                #expect(app.destination == .recovery)
                var draft = ProfileRevision(app.user)
                #expect(draft.height.isEmpty && draft.gender == nil && draft.timing.enabledSlots.isEmpty)
                #expect(!app.saveRevision(draft))
                #expect(defaults.data(forKey: "userData") == broken)
                fill(&draft)
                #expect(app.saveRevision(draft))
                let reopened = AppStateManager(defaults: defaults)
                #expect(reopened.destination == .home)
                #expect(reopened.user?.height == 69.125)
                #expect(reopened.user?.mealTiming.enabledSlots == [.lunch])
                #expect(defaults.string(forKey: "unrelated") == "keep")
            }
        }
    }

    @Test func onboardingStillRoutesNormallyAndUnsafeDecodedValuesCanBeCorrected() throws {
        try sandbox { defaults in
            #expect(AppStateManager(defaults: defaults).destination == .onboarding)
            var synthetic = User()
            synthetic.weeklyBudget = 1e100
            defaults.set(true, forKey: "isOnboardingComplete")
            defaults.set(try JSONEncoder().encode(synthetic), forKey: "userData")
            let app = AppStateManager(defaults: defaults)
            #expect(app.destination == .recovery)
            var draft = ProfileRevision(app.user)
            #expect(!app.saveRevision(draft))
            draft.budget = "0"
            #expect(app.saveRevision(draft))
            #expect(app.user?.id == synthetic.id && app.destination == .home)
        }
    }

    @Test func draftIsolationValidationIdentityAndMetadata() throws {
        try sandbox { defaults in
            var synthetic = User(height: 68.375, weight: 140.25)
            synthetic.cuisinePreferences = [.italian]
            synthetic.healthImprovementGoals = [.energyLevels]
            synthetic.healthKitData = HealthKitData(lastSyncDate: Date(timeIntervalSince1970: 1))
            synthetic.mealTiming.selectPreset(.omad); synthetic.mealTiming.selectSingleSlot(.dinner)
            let bytes = try JSONEncoder().encode(synthetic)
            defaults.set(true, forKey: "isOnboardingComplete"); defaults.set(bytes, forKey: "userData")
            let app = AppStateManager(defaults: defaults)
            var draft = ProfileRevision(app.user)
            draft.weight = "abc"
            #expect(!app.saveRevision(draft))
            draft.weight = "1e300"
            #expect(!app.saveRevision(draft))
            draft.weight = "151.75"; draft.targetWeight = "nan"
            #expect(!app.saveRevision(draft))
            #expect(defaults.data(forKey: "userData") == bytes)
            #expect(app.user?.weight == 140.25) // dismissing the draft does not write
            draft.targetWeight = ""; draft.restrictions = [.dairyFree]
            #expect(app.saveRevision(draft))
            let changed = try #require(AppStateManager(defaults: defaults).user)
            #expect(changed.id == synthetic.id && changed.height == 68.375 && changed.weight == 151.75)
            #expect(changed.healthKitData?.lastSyncDate == synthetic.healthKitData?.lastSyncDate)
            #expect(changed.healthImprovementGoals == synthetic.healthImprovementGoals)
            #expect(changed.cuisinePreferences == synthetic.cuisinePreferences)
            #expect(changed.mealTiming.preset == .omad && changed.mealTiming.enabledSlots == [.dinner])
            #expect(changed.dietaryRestrictions == [.dairyFree])
            #expect(!app.saveRevision(ProfileRevision(nil)))
        }
    }

    @Test func staleEditorCannotOverwriteAReplacedProfile() throws {
        try sandbox { defaults in
            let first = User()
            defaults.set(true, forKey: "isOnboardingComplete")
            defaults.set(try JSONEncoder().encode(first), forKey: "userData")
            let app = AppStateManager(defaults: defaults)
            var edit = ProfileRevision(app.user)
            edit.weight = "159"
            let replacement = User(height: 70.25)
            let replaced = try JSONEncoder().encode(replacement)
            defaults.set(replaced, forKey: "userData")
            #expect(!app.saveRevision(edit))
            #expect(app.user?.id == replacement.id)
            #expect(defaults.data(forKey: "userData") == replaced)
        }
    }

    #if DEBUG
    @Test func repairOfUnreadableIdentityCannotUnlockPreviousProfilesMeals() throws {
        try sandbox { defaults in
            let original = User()
            defaults.set(true, forKey: "isOnboardingComplete")
            defaults.set(try JSONEncoder().encode(original), forKey: "userData")
            let catalog = try WeeklyPlanStore.developmentCatalog()
            _ = try WeeklyPlanStore(defaults: defaults).generateAndSave(current: original, completed: true, catalog: catalog)
            let old = defaults.data(forKey: "weeklyPlan.development.v1")
            defaults.set(Data("malformed".utf8), forKey: "userData")
            let app = AppStateManager(defaults: defaults)
            var draft = ProfileRevision(app.user)
            fill(&draft)
            #expect(app.saveRevision(draft))
            #expect(app.user?.id != original.id)
            #expect(app.weeklyPlanStore.load(current: app.user, completed: true, catalog: catalog) == .empty)
            #expect(old != nil && old == defaults.data(forKey: "weeklyPlan.development.v1"))
        }
    }

    @Test func changedRestrictionHidesWeekWithoutDeletingOrReplacingIt() throws {
        try sandbox { defaults in
            let user = User()
            defaults.set(true, forKey: "isOnboardingComplete")
            defaults.set(try JSONEncoder().encode(user), forKey: "userData")
            let app = AppStateManager(defaults: defaults)
            let catalog = try WeeklyPlanStore.developmentCatalog()
            _ = try app.weeklyPlanStore.generateAndSave(current: user, completed: true, catalog: catalog)
            let old = defaults.data(forKey: "weeklyPlan.development.v1")
            var draft = ProfileRevision(user)
            draft.restrictions = [.halal]
            #expect(app.saveRevision(draft))
            let again = AppStateManager(defaults: defaults)
            #expect(again.weeklyPlanStore.load(current: again.user, completed: true, catalog: catalog) == .changedPreferences)
            #expect(old != nil && old == defaults.data(forKey: "weeklyPlan.development.v1"))
        }
    }
    #endif
}
