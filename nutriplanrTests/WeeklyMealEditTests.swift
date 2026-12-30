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
            let day = old.days[2], original = day.meals[1]
            let before = try #require(catalog.recipes.first { $0.id == original.recipeID })
            let after = try #require(catalog.recipes.first { $0.id != original.recipeID })
            let replacement = Meal(slot: original.slot, recipeID: after.id, portions: 0.5)
            let edited = try store.editAndSave(expected: .init(profile: profile, week: old), day: 3, meal: replacement,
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
            #expect(restored == edited)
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
            #expect(try grams(restored) == expectedGrams.filter { $0.value > 0 })
        }
    }

    @Test func noEligibleReplacementStillAllowsPortionEditButNeverRelaxesRestrictions() throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
            let original = old.days[0].meals[0]
            #expect(WeeklyPlanner.eligibleRecipes(in: catalog, restrictions: profile.dietaryRestrictions).map(\.id) == [original.recipeID])
            let replacement = try #require(catalog.recipes.first { $0.id != original.recipeID })
            let originalBytes = defaults.data(forKey: key)
            for meal in [Meal(slot: original.slot, recipeID: replacement.id, portions: 1),
                         Meal(slot: original.slot, recipeID: UUID(), portions: 1)] +
                         [0, -1, .infinity, .nan, 0.75, 3].map({ Meal(slot: original.slot, recipeID: original.recipeID, portions: $0) }) {
                #expect(throws: WeeklyPlanStore.SaveError.invalidMeal) {
                    try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: meal,
                                          current: profile, completed: true, catalog: catalog)
                }
                #expect(defaults.data(forKey: key) == originalBytes)
            }
            #expect(throws: WeeklyPlanStore.SaveError.invalidMeal) {
                try store.editAndSave(expected: .init(profile: profile, week: old), day: 0, meal: original,
                                      current: profile, completed: true, catalog: catalog)
            }
            let portions = original.portions == 0.5 ? 1.5 : 0.5
            let newMeal = Meal(slot: original.slot, recipeID: original.recipeID, portions: portions)
            let edited = try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: newMeal,
                                               current: profile, completed: true, catalog: catalog)
            let recipe = try #require(catalog.recipes.first { $0.id == original.recipeID })
            #expect(edited.days[0].totals.calories == old.days[0].totals.calories + recipe.calories * (portions - original.portions))
            #expect(store.load(current: profile, completed: true, catalog: catalog) == .ready(edited))
        }
    }

    @Test func staleDraftChangedSettingsAndDifferentOwnerCannotReplaceSavedBytes() throws {
        try fixture { defaults, profile, catalog, store, old in
            let m = old.days[0].meals[0]
            let meal = Meal(slot: m.slot, recipeID: m.recipeID, portions: m.portions == 1 ? 0.5 : 1)
            let edited = try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: meal,
                                               current: profile, completed: true, catalog: catalog)
            let bytes = defaults.data(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: .init(profile: profile, week: old), day: 2, meal: meal, current: profile, completed: true, catalog: catalog)
            }
            var changed = profile
            changed.dietaryRestrictions = [.vegan]
            defaults.set(try JSONEncoder().encode(changed), forKey: "userData")
            #expect(store.load(current: changed, completed: true, catalog: catalog) == .changedPreferences)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: .init(profile: profile, week: edited), day: 1, meal: meal, current: changed, completed: true, catalog: catalog)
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
                try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: meal, current: other, completed: true, catalog: catalog)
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
        defaults.failNextWeekWrite = true
        #expect(throws: WeeklyPlanStore.SaveError.storageUnavailable) {
            try store.editAndSave(expected: .init(profile: profile, week: old), day: 1,
                                  meal: .init(slot: m.slot, recipeID: m.recipeID, portions: m.portions == 1 ? 0.5 : 1),
                                  current: profile, completed: true, catalog: catalog)
        }
        #expect(defaults.data(forKey: key) == bytes)
        #expect(WeeklyPlanStore(defaults: defaults).load(current: profile, completed: true, catalog: catalog) == .ready(old))
    }

    @Test func identicalNewWeekWithChangedRestrictionSetRejectsOldDraft() throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
            var changed = profile
            changed.dietaryRestrictions = [.vegan] // Same eligible recipe and the same exact generated week.
            defaults.set(try JSONEncoder().encode(changed), forKey: "userData")
            let next = try store.generateAndSave(current: changed, completed: true, catalog: catalog)
            #expect(next == old)
            let bytes = defaults.data(forKey: key)
            #expect(throws: WeeklyPlanStore.SaveError.staleEdit) {
                try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: old.days[0].meals[0],
                                      current: changed, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == bytes)
        }
    }

    @Test(arguments: ["day count", "day number", "missing meal", "duplicate slot", "recipe", "restricted", "portion", "sodium", "slots", "restrictions"])
    func validJSONWithCorruptStructureOrContentStaysHidden(_ damage: String) throws {
        try fixture(restricted: true) { defaults, profile, catalog, store, old in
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
                try store.editAndSave(expected: .init(profile: profile, week: old), day: 1, meal: old.days[0].meals[0],
                                      current: profile, completed: true, catalog: catalog)
            }
            #expect(defaults.data(forKey: key) == corrupt)
        }
    }
}
#endif
