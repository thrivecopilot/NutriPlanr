#if DEBUG
import Foundation
import Testing
@testable import nutriplanr

struct WeeklyGroceryListTests {
    private func week(_ entries: [(UUID, Double)]) -> WeeklyPlanner.Week {
        .init(targets: .init(calories: 1), days: entries.enumerated().map { index, entry in
            .init(number: index + 1, meals: [.init(slot: .lunch, recipeID: entry.0, portions: entry.1)], totals: .init())
        })
    }

    @Test func scalesBatchesAndAddsSharedMassByIdentityNotLineOrPosition() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        // Same grain ingredient appears as 300 g / two servings and 0.2 kg / one serving.
        recipes[1].ingredients[0].quantity = 0.2
        recipes[1].ingredients[0].unit = .kilograms
        let saved = week([(recipes[0].id, 0.5), (recipes[0].id, 1.5), (recipes[1].id, 0.5)])
        let rows = try WeeklyGroceryList.rows(for: saved, catalog: RecipeCatalog(recipes: recipes))
        #expect(rows.map(\.recipeGrams) == [400, 300, 80])
        #expect(rows.allSatisfy { $0.preparationState == "Cooked" && $0.verifiedPurchaseGrams == nil })
        let reordered = try WeeklyGroceryList.rows(for: saved, catalog: RecipeCatalog(recipes: recipes.reversed()))
        #expect(rows == reordered)
        let edited = week([(recipes[0].id, 0.5), (recipes[0].id, 1.5)])
        let editedRows = try WeeklyGroceryList.rows(for: edited, catalog: RecipeCatalog(recipes: recipes))
        #expect(editedRows.map(\.recipeGrams) == [300, 300])
    }

    @Test func savedWeekFeedsGroceryListAfterRelaunch() throws {
        let suite = "WeeklyGroceryListTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var sample = User()
        sample.dietaryRestrictions = [.vegan]
        defaults.set(try JSONEncoder().encode(sample), forKey: "userData")
        defaults.set(true, forKey: "isOnboardingComplete")
        let catalog = try #require(try WeeklyPlanStore.developmentCatalog())
        let store = WeeklyPlanStore(defaults: defaults)
        let saved = try store.generateAndSave(current: sample, completed: true, catalog: catalog)
        let reopened = WeeklyPlanStore(defaults: defaults).load(current: sample, completed: true, catalog: catalog)
        guard let week = reopened.snapshot?.week else {
            Issue.record("Expected the persisted development week")
            return
        }
        #expect(week == saved)
        let servings = week.days.flatMap(\.meals).reduce(0.0) { $0 + $1.portions }
        let rows = try WeeklyGroceryList.rows(for: week, catalog: catalog)
        // The vegan fixture calls for 150 g each of cooked grain and beans per serving.
        #expect(rows.map(\.recipeGrams) == [150 * servings, 150 * servings])
    }

    @Test func identicalNamesInDifferentStatesDoNotCombine() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        let cooked = recipes[0].ingredients[0].ingredient
        recipes[1].ingredients[0].ingredient.preparationState = "Dry"
        #expect(throws: CatalogError.conflictingIngredient) { try RecipeCatalog(recipes: recipes) }
        recipes[1].ingredients[0].ingredient = Ingredient(
            id: recipes[1].id, name: cooked.name, category: cooked.category,
            nutritionalInfo: cooked.nutritionalInfo, preparationState: "Dry")
        let rows = try WeeklyGroceryList.rows(for: week(recipes.map { ($0.id, 1) }),
                                               catalog: RecipeCatalog(recipes: recipes))
        let grain = rows.filter { $0.name == cooked.name }
        #expect(grain.map(\.preparationState) == ["Cooked", "Dry"])
        #expect(grain.map(\.recipeGrams) == [150, 200])
        #expect(grain.allSatisfy { $0.verifiedPurchaseGrams == nil })
    }

    @Test func unknownStateAndDifferentLineNotesDoNotAssumeEquivalence() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        let grain = recipes[0].ingredients[0].ingredient.id
        for index in recipes.indices { recipes[index].ingredients[0].ingredient.preparationState = nil }
        let selected = week([(recipes[0].id, 1), (recipes[1].id, 1), (recipes[0].id, 1)])
        let unknown = try WeeklyGroceryList.rows(for: selected, catalog: RecipeCatalog(recipes: recipes))
            .filter { $0.id.ingredientID == grain }
        #expect(unknown.map(\.recipeGrams) == [300, 200])
        #expect(unknown.allSatisfy { $0.preparationState == nil })
        for index in recipes.indices { recipes[index].ingredients[0].ingredient.preparationState = "Cooked" }
        recipes[1].ingredients[0].notes = "Drained"
        let noted = try WeeklyGroceryList.rows(for: selected, catalog: RecipeCatalog(recipes: recipes))
            .filter { $0.id.ingredientID == grain }
        #expect(noted.map(\.note) == [nil, "Drained"])
        #expect(noted.map(\.recipeGrams) == [300, 200])
    }

    @Test func missingAndInvalidInputsFailRatherThanShowAPartialList() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        let first = recipes[0].id
        let saved = week([(first, 1), (UUID(), 1)])
        let valid = try RecipeCatalog(recipes: recipes)
        #expect(throws: WeeklyGroceryList.Failure.missingCatalog) { try WeeklyGroceryList.rows(for: saved, catalog: nil) }
        #expect(throws: WeeklyGroceryList.Failure.missingCatalog) { try WeeklyGroceryList.rows(for: saved, catalog: RecipeCatalog(recipes: [])) }
        #expect(throws: WeeklyGroceryList.Failure.missingRecipe) { try WeeklyGroceryList.rows(for: saved, catalog: valid) }
        for portion in [0, -1, .infinity, .nan, .greatestFiniteMagnitude] as [Double] {
            #expect(throws: WeeklyGroceryList.Failure.invalidQuantity) {
                try WeeklyGroceryList.rows(for: week([(first, portion)]), catalog: valid)
            }
        }
        #expect(throws: WeeklyGroceryList.Failure.emptyWeek) { try WeeklyGroceryList.rows(for: week([]), catalog: valid) }
        recipes[0].ingredients[0].unit = .cups
        #expect(throws: CatalogError.unsupportedUnit) { try RecipeCatalog(recipes: recipes) }
    }

    @Test func failsOnOverflowWhenAddingIndividuallyValidAmounts() throws {
        var recipe = try DevelopmentRecipeCatalog.load().recipes[0]
        recipe.ingredients[0].quantity = .greatestFiniteMagnitude
        let catalog = try RecipeCatalog(recipes: [recipe])
        #expect(throws: WeeklyGroceryList.Failure.invalidQuantity) {
            try WeeklyGroceryList.rows(for: week([(recipe.id, 2), (recipe.id, 2)]), catalog: catalog)
        }
    }
}
#endif
