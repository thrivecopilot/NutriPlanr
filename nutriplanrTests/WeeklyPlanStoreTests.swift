import Foundation
import Testing
@testable import nutriplanr

struct WeeklyPlanStoreTests {
    private func withDefaults(_ work: (UserDefaults) throws -> Void) throws {
        let suite = "WeeklyPlanStoreTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try work(defaults)
    }

    private func saveProfile(_ user: User, in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(user), forKey: "userData")
        defaults.set(true, forKey: "isOnboardingComplete")
    }

    #if DEBUG
    @Test func generateAndReloadThroughSameStoreBoundary() throws {
        try withDefaults { defaults in
            var profile = User()
            profile.dietaryRestrictions = [.vegan]
            try saveProfile(profile, in: defaults)
            let catalog = try #require(try WeeklyPlanStore.developmentCatalog())
            let store = WeeklyPlanStore(defaults: defaults)
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .empty)
            let saved = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            let reopened = WeeklyPlanStore(defaults: defaults)
            #expect(reopened.load(current: profile, completed: true, catalog: catalog).snapshot?.week == saved)
            #expect(saved.days.count == 7)
        }
    }

    @Test func unsavedOrIncompleteOrDifferentProfileCannotReadOrGenerate() throws {
        try withDefaults { defaults in
            let profile = User()
            let catalog = try WeeklyPlanStore.developmentCatalog()
            let store = WeeklyPlanStore(defaults: defaults)
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .profileRequired)
            #expect(throws: WeeklyPlanStore.SaveError.profileRequired) {
                try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            }
            try saveProfile(profile, in: defaults)
            _ = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            #expect(store.load(current: nil, completed: true, catalog: catalog) == .profileRequired)
            #expect(store.load(current: profile, completed: false, catalog: catalog) == .profileRequired)
            var replacement = profile
            replacement.id = UUID()
            #expect(store.load(current: replacement, completed: true, catalog: catalog) == .profileRequired)
            try saveProfile(replacement, in: defaults)
            #expect(store.load(current: replacement, completed: true, catalog: catalog) == .empty)
        }
    }

    @Test func stricterRestrictionHidesSavedWeekAndFailedRetryPreservesIt() throws {
        try withDefaults { defaults in
            let profile = User()
            try saveProfile(profile, in: defaults)
            let catalog = try WeeklyPlanStore.developmentCatalog()
            let store = WeeklyPlanStore(defaults: defaults)
            let oldWeek = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            var updated = profile
            updated.dietaryRestrictions = [.halal, .kosher]
            #expect(store.load(current: updated, completed: true, catalog: catalog) == .profileRequired)
            try saveProfile(updated, in: defaults)
            #expect(store.load(current: updated, completed: true, catalog: catalog) == .changedPreferences)
            #expect(throws: WeeklyPlanner.Failure.noEligibleRecipes) {
                try store.generateAndSave(current: updated, completed: true, catalog: catalog)
            }
            try saveProfile(profile, in: defaults)
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.week == oldWeek)
        }
    }

    @Test func changedTargetsSlotsAndCatalogNeverShowStaleTotals() throws {
        try withDefaults { defaults in
            let profile = User()
            try saveProfile(profile, in: defaults)
            let catalog = try #require(try WeeklyPlanStore.developmentCatalog())
            let store = WeeklyPlanStore(defaults: defaults)
            let week = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            var changed = profile
            changed.weight += 10
            try saveProfile(changed, in: defaults)
            #expect(store.load(current: changed, completed: true, catalog: catalog) == .changedPreferences)
            changed = profile
            changed.mealTiming.includeSnacks.toggle()
            try saveProfile(changed, in: defaults)
            #expect(store.load(current: changed, completed: true, catalog: catalog) == .changedPreferences)
            try saveProfile(profile, in: defaults)
            var revised = catalog.recipes
            revised[0].calories += 50
            revised[1].calories += 50
            let changedCatalog = try RecipeCatalog(recipes: revised)
            #expect(store.load(current: profile, completed: true, catalog: changedCatalog) == .changedPreferences)
            #expect(store.load(current: profile, completed: true, catalog: nil) == .catalogUnavailable)
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.week == week)
        }
    }

    @Test func corruptSavedWeekHasRecoverableState() throws {
        try withDefaults { defaults in
            let profile = User()
            try saveProfile(profile, in: defaults)
            let store = WeeklyPlanStore(defaults: defaults)
            let catalog = try WeeklyPlanStore.developmentCatalog()
            defaults.set(Data("invalid".utf8), forKey: "weeklyPlan.development.v1")
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .unreadable)
            let result = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.week == result)
        }
    }
    #else
    @Test func releaseNeverLoadsOrWritesDevelopmentRecord() throws {
        try withDefaults { defaults in
            let profile = User()
            try saveProfile(profile, in: defaults)
            let sampleRecord = Data("previous development record".utf8)
            defaults.set(sampleRecord, forKey: "weeklyPlan.development.v1")
            let store = WeeklyPlanStore(defaults: defaults)
            let catalog = try WeeklyPlanStore.developmentCatalog()
            #expect(catalog == nil)
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .catalogUnavailable)
            #expect(throws: WeeklyPlanStore.SaveError.catalogUnavailable) {
                try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: "weeklyPlan.development.v1") == sampleRecord)
        }
    }
    #endif
}
