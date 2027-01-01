#if DEBUG
import Foundation
import Testing
@testable import nutriplanr

// Avoid flooding Foundation preferences with concurrent suite creation during the corruption matrix.
@Suite(.serialized)
struct WeeklyMealEditTests {
    typealias Meal = WeeklyPlanner.Meal
    private let key = "weeklyPlan.development.v1"

    private func fixture(restricted: Bool = false, run: (UserDefaults, User, RecipeCatalog, WeeklyPlanStore, WeeklyPlanner.Week) throws -> Void) throws {
        let name = "WeeklyMealEditTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var profile = User()
        profile.dietaryRestrictions = restricted ? [.vegan, .vegetarian] : []
        defaults.set(try JSONEncoder().encode(profile), forKey: "userData")
        defaults.set(true, forKey: "isOnboardingComplete")
        let catalog = try DevelopmentRecipeCatalog.load()
        let store = WeeklyPlanStore(defaults: defaults)
        let week = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
        try run(defaults, profile, catalog, store, week)
    }

    @Test func swapsOnlySelectedMealAndReopensWithExactActualsAndGroceries() throws {
        try fixture { defaults, profile, catalog, store, old in
            let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let day = old.days[2], original = day.meals[1]
            let before = try #require(catalog.recipes.first { $0.id == original.recipeID })
            let after = try #require(catalog.recipes.first { $0.id != original.recipeID })
            let replacement = Meal(slot: original.slot, recipeID: after.id, portions: 0.5)
            let edited = try store.editAndSave(expected: initial, day: 3, meal: replacement,
                                               current: profile, completed: true, catalog: catalog)
            #expect(edited.targets == old.targets)
            #expect(edited.days.map(\.number) == old.days.map(\.number))
            #expect(edited.days.filter { $0.number != 3 } == old.days.filter { $0.number != 3 })
            #expect(edited.days[2].meals == day.meals.enumerated().map { $0.offset == 1 ? replacement : $0.element })
            let keys: [(KeyPath<WeeklyPlanner.Nutrition, Double>, KeyPath<Recipe, Double>)] = [
                (\.calories, \.calories), (\.protein, \.protein), (\.carbohydrates, \.carbohydrates),
                (\.fat, \.fat), (\.fiber, \.fiber), (\.sugar, \.sugar), (\.sodium, \.sodium)]
            for (total, perServing) in keys {
                #expect(edited.days[2].totals[keyPath: total] == day.totals[keyPath: total] -
                        before[keyPath: perServing] * original.portions + after[keyPath: perServing] * 0.5)
            }
            let reopened = WeeklyPlanStore(defaults: defaults)
            guard case .ready(let restored) = reopened.load(current: profile, completed: true, catalog: catalog)
            else { Issue.record("Edited week was not restored"); return }
            #expect(restored.week == edited)
            func grams(_ w: WeeklyPlanner.Week) throws -> [UUID: Double] {
                Dictionary(uniqueKeysWithValues: try WeeklyGroceryList.rows(for: w, catalog: catalog).map { ($0.id.ingredientID, $0.recipeGrams) })
            }
            var expectedGrams = try grams(old)
            for (r, servings) in [(before, -original.portions), (after, 0.5)] {
                for line in r.ingredients {
                    let factor = try #require(line.unit.gramsPerUnit)
                    expectedGrams[line.ingredient.id, default: 0] += line.quantity * factor * servings / Double(r.servings)
                }
            }
            #expect(try grams(restored.week) == expectedGrams.filter { $0.value > 0 })
        }
    }

    @Test func noEligibleReplacementStillAllowsPortionEditButNeverRelaxesRestrictions() throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
            let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let original = old.days[0].meals[0]
            #expect(WeeklyPlanner.eligibleRecipes(in: catalog, restrictions: profile.dietaryRestrictions).map(\.id) == [original.recipeID])
            let replacement = try #require(catalog.recipes.first { $0.id != original.recipeID })
            let originalBytes = defaults.data(forKey: key)
            for meal in [Meal(slot: original.slot, recipeID: replacement.id, portions: 1),
                         Meal(slot: original.slot, recipeID: UUID(), portions: 1)] +
                         [0, -1, .infinity, .nan, 0.75, 3].map({ Meal(slot: original.slot, recipeID: original.recipeID, portions: $0) }) {
                #expect(throws: WeeklyPlanStore.SaveError.invalidMeal) {
                    try store.editAndSave(expected: initial, day: 1, meal: meal,
                                          current: profile, completed: true, catalog: catalog)
                }
                #expect(defaults.data(forKey: key) == originalBytes)
            }
            #expect(throws: WeeklyPlanStore.SaveError.invalidMeal) {
                try store.editAndSave(expected: initial, day: 0, meal: original,
                                      current: profile, completed: true, catalog: catalog)
            }
            let portions = original.portions == 0.5 ? 1.5 : 0.5
            let newMeal = Meal(slot: original.slot, recipeID: original.recipeID, portions: portions)
            let edited = try store.editAndSave(expected: initial, day: 1, meal: newMeal,
                                               current: profile, completed: true, catalog: catalog)
            let recipe = try #require(catalog.recipes.first { $0.id == original.recipeID })
            #expect(edited.days[0].totals.calories == old.days[0].totals.calories + recipe.calories * (portions - original.portions))
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.week == edited)
        }
    }

    @Test func staleDraftChangedSettingsAndDifferentOwnerCannotReplaceSavedBytes() throws {
        try fixture { defaults, profile, catalog, store, old in
            let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let m = old.days[0].meals[0]
            let meal = Meal(slot: m.slot, recipeID: m.recipeID, portions: m.portions == 1 ? 0.5 : 1)
            _ = try store.editAndSave(expected: initial, day: 1, meal: meal,
                                               current: profile, completed: true, catalog: catalog)
            let bytes = defaults.data(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: initial, day: 2, meal: meal, current: profile, completed: true, catalog: catalog)
            }
            let afterEdit = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            var changed = profile
            changed.dietaryRestrictions = [.vegan]
            defaults.set(try JSONEncoder().encode(changed), forKey: "userData")
            #expect(store.load(current: changed, completed: true, catalog: catalog) == .changedPreferences)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: afterEdit, day: 1, meal: meal, current: changed, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == bytes)
            var other = profile
            other.id = UUID()
            defaults.set(try JSONEncoder().encode(other), forKey: "userData")
            #expect(store.load(current: other, completed: true, catalog: catalog) == .empty)
            let same = try store.generateAndSave(current: other, completed: true, catalog: catalog)
            #expect(same == old)
            let otherBytes = defaults.data(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: initial, day: 1, meal: meal, current: other, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == otherBytes)
        }
    }

    private final class DroppedWrite: UserDefaults {
        var failNextWeekWrite = false
        override func set(_ value: Any?, forKey key: String) {
            if failNextWeekWrite && key == "weeklyPlan.development.v1" {
                failNextWeekWrite = false
                super.removeObject(forKey: key)
            } else {
                super.set(value, forKey: key)
            }
        }
    }

    @Test func failedWriteRestoresOriginalBytesAndReopensOldWeek() throws {
        let suite = "WeeklyMealEditTests.\(UUID())"
        let defaults = try #require(DroppedWrite(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = User(), catalog = try DevelopmentRecipeCatalog.load()
        defaults.set(try JSONEncoder().encode(profile), forKey: "userData")
        defaults.set(true, forKey: "isOnboardingComplete")
        let store = WeeklyPlanStore(defaults: defaults)
        let old = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
        let m = old.days[0].meals[0]
        let bytes = try #require(defaults.data(forKey: key))
        let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
        defaults.failNextWeekWrite = true
        #expect(throws: WeeklyPlanStore.SaveError.storageUnavailable) {
            try store.editAndSave(expected: initial, day: 1,
                                  meal: .init(slot: m.slot, recipeID: m.recipeID, portions: m.portions == 1 ? 0.5 : 1),
                                  current: profile, completed: true, catalog: catalog)
        }
        #expect(defaults.data(forKey: key) == bytes)
        #expect(WeeklyPlanStore(defaults: defaults).load(current: profile, completed: true, catalog: catalog).snapshot?.week == old)
    }

    @Test func identicalNewWeekWithChangedRestrictionSetRejectsOldDraft() throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
            let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            var changed = profile
            changed.dietaryRestrictions = [.vegan] // Same eligible recipe and the same exact generated week.
            defaults.set(try JSONEncoder().encode(changed), forKey: "userData")
            let next = try store.generateAndSave(current: changed, completed: true, catalog: catalog)
            #expect(next == old)
            let bytes = defaults.data(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: initial, day: 1, meal: old.days[0].meals[0],
                                      current: changed, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == bytes)
        }
    }

    @Test func explicitConfirmationIsIdempotentAndUndoSurvivesReopen() throws {
        try fixture { defaults, profile, catalog, store, week in
            let original = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let meal = week.days[0].meals[0]
            #expect(original.marks.isEmpty)
            let plannedSlots = week.days.flatMap { $0.meals }.count
            #expect(original.plannedCount == plannedSlots)
            for _ in 0..<2 {
                try store.setConfirmation(true, expected: original, day: 1, meal: meal,
                                          current: profile, completed: true, catalog: catalog)
            }
            let reopened = WeeklyPlanStore(defaults: defaults)
            let saved = try #require(reopened.load(current: profile, completed: true, catalog: catalog).snapshot)
            #expect(saved.marks == [WeeklyPlanStore.Mark(day: 1, meal: meal)])
            #expect(saved.week == week) // Confirmation does not change planned nutrition or groceries.
            #expect(saved.generation == original.generation)
            for _ in 0..<2 {
                try reopened.setConfirmation(false, expected: saved, day: 1, meal: meal,
                                             current: profile, completed: true, catalog: catalog)
            }
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot == original)
        }
    }

    @Test func identicalGenerationRejectsOldEditorAndOldConfirmation() throws {
        try fixture { _, profile, catalog, store, week in
            let a = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let first = week.days[0].meals[0]
            try store.setConfirmation(true, expected: a, day: 1, meal: first, current: profile, completed: true, catalog: catalog)
            let regenerated = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
            let b = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            #expect(regenerated == week && a.generation != b.generation && b.marks.isEmpty)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.setConfirmation(true, expected: a, day: 1, meal: first, current: profile, completed: true, catalog: catalog)
            }
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: a, day: 1, meal: first, current: profile, completed: true, catalog: catalog)
            }
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot == b)
        }
    }

    @Test(arguments: [true, false])
    func openEditorPreservesLaterMarksAndInvalidatesOnlyTheChangedMeal(swapRecipe: Bool) throws {
        try fixture { _, profile, catalog, store, week in
            let editor = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let first = week.days[0].meals[0], second = week.days[1].meals[0]
            for (day, meal) in [(1, first), (2, second)] {
                try store.setConfirmation(true, expected: editor, day: day, meal: meal, current: profile, completed: true, catalog: catalog)
            }
            // A no-op edit cannot silently clear its own confirmation.
            try store.editAndSave(expected: editor, day: 1, meal: first, current: profile, completed: true, catalog: catalog)
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.marks.count == 2)
            let other = try #require(catalog.recipes.first { $0.id != first.recipeID })
            let changed = Meal(slot: first.slot, recipeID: swapRecipe ? other.id : first.recipeID,
                               portions: swapRecipe ? first.portions : (first.portions == 1 ? 0.5 : 1))
            try store.editAndSave(expected: editor, day: 1, meal: changed, current: profile, completed: true, catalog: catalog)
            let saved = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            #expect(saved.generation == editor.generation)
            #expect(saved.marks == [WeeklyPlanStore.Mark(day: 2, meal: second)])
            #expect(throws: WeeklyPlanStore.SaveError.invalidMeal) {
                try store.setConfirmation(true, expected: saved, day: 1, meal: first, current: profile, completed: true, catalog: catalog)
            }
        }
    }

    @Test func lostWritesAndLegacyMigrationNeverPublishUnsavedMarksOrIdentity() throws {
        let suite = "WeeklyPlanStoreMigration.\(UUID())"
        let defaults = try #require(DroppedWrite(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profile = User(), catalog = try DevelopmentRecipeCatalog.load(), store = WeeklyPlanStore(defaults: defaults)
        defaults.set(try JSONEncoder().encode(profile), forKey: "userData")
        defaults.set(true, forKey: "isOnboardingComplete")
        let week = try store.generateAndSave(current: profile, completed: true, catalog: catalog)
        let original = try #require(defaults.data(forKey: key))
        var object = try #require(try JSONSerialization.jsonObject(with: original) as? [String: Any])
        object.removeValue(forKey: "tracking")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        defaults.set(legacy, forKey: key)
        defaults.failNextWeekWrite = true
        #expect(store.load(current: profile, completed: true, catalog: catalog) == .storageUnavailable)
        #expect(defaults.data(forKey: key) == legacy)
        let migrated = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
        #expect(migrated.week == week && migrated.marks.isEmpty)
        let reopened = WeeklyPlanStore(defaults: defaults)
        #expect(reopened.load(current: profile, completed: true, catalog: catalog).snapshot == migrated)
        let meal = week.days[0].meals[0]
        for confirmed in [true, false] {
            let prior = try #require(defaults.data(forKey: key))
            defaults.failNextWeekWrite = true
            #expect(throws: WeeklyPlanStore.SaveError.storageUnavailable) {
                try reopened.setConfirmation(confirmed, expected: migrated, day: 1, meal: meal, current: profile, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == prior)
            #expect(store.load(current: profile, completed: true, catalog: catalog).snapshot?.marks.count == (confirmed ? 0 : 1))
            try reopened.setConfirmation(confirmed, expected: migrated, day: 1, meal: meal, current: profile, completed: true, catalog: catalog)
        }
    }

    @Test func cannotConfirmAcrossProfilesOrAgainstEmptyOrChangedPlan() throws {
        try fixture { defaults, profile, catalog, store, week in
            let expected = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let meal = week.days[0].meals[0]
            var changed = profile; changed.mealTiming.includeSnacks.toggle()
            var other = profile; other.id = UUID()
            for next in [changed, other] {
                defaults.set(try JSONEncoder().encode(next), forKey: "userData")
                let before = defaults.data(forKey: key)
                #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                    try store.setConfirmation(true, expected: expected, day: 1, meal: meal, current: next, completed: true, catalog: catalog)
                }
                #expect(defaults.data(forKey: key) == before)
            }
            defaults.set(try JSONEncoder().encode(profile), forKey: "userData")
            defaults.removeObject(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.setConfirmation(true, expected: expected, day: 1, meal: meal, current: profile, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == nil)
        }
    }

    @Test(arguments: ["day count", "day number", "missing meal", "duplicate slot", "recipe", "restricted", "portion", "sodium", "slots", "restrictions"])
    func validJSONWithCorruptStructureOrContentStaysHidden(_ damage: String) throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
            let initial = try #require(store.load(current: profile, completed: true, catalog: catalog).snapshot)
            let original = try #require(defaults.data(forKey: key))
            var record = try #require(try JSONSerialization.jsonObject(with: original) as? [String: Any])
            var week = try #require(record["week"] as? [String: Any])
            var days = try #require(week["days"] as? [[String: Any]])
            var meals = try #require(days[6]["meals"] as? [[String: Any]])
            var totals = try #require(days[6]["totals"] as? [String: Any])
            switch damage {
            case "day count": days.removeFirst()
            case "day number": days[6]["number"] = 1
            case "missing meal": meals.removeLast()
            case "duplicate slot": meals[1]["slot"] = meals[0]["slot"]
            case "recipe": meals[1]["recipeID"] = UUID().uuidString
            case "restricted": meals[1]["recipeID"] = catalog.recipes[1].id.uuidString
            case "portion": meals[1]["portions"] = 0.75
            case "sodium": totals["sodium"] = -1
            case "slots": record["slots"] = []
            case "restrictions": record["restrictions"] = []
            default: break
            }
            if days.count == 7 { days[6]["meals"] = meals; days[6]["totals"] = totals }
            week["days"] = days; record["week"] = week
            let corrupt = try JSONSerialization.data(withJSONObject: record)
            defaults.set(corrupt, forKey: key)
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .changedPreferences)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: initial, day: 1, meal: old.days[0].meals[0],
                                      current: profile, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == corrupt)
        }
    }
}
#endif
