#if DEBUG
import Foundation
import Testing
@testable import nutriplanr

struct WeeklyPlannerTests {
    typealias Planner = WeeklyPlanner

    @Test func confirmedProfileSuppliesOnlyItsCalorieTargetAndEnabledSlots() throws {
        var user = User()
        user.dietaryRestrictions = [.vegan, .vegetarian]
        user.mealTiming.includeBreakfast = false
        user.mealTiming.includeSnacks = false
        let request = Planner.Request(confirmedProfile: user)
        let catalog = try DevelopmentRecipeCatalog.load()
        let week = try Planner.generate(request, catalog: catalog)
        #expect(week.targets == Planner.Targets(calories: user.targetCalories))
        #expect(week.days.map(\.number) == Array(1...7))
        for day in week.days {
            #expect(day.meals.map(\.slot) == [.lunch, .dinner])
            #expect(day.meals.allSatisfy { $0.recipeID == catalog.recipes[0].id })
        }
    }

    @Test func fractionalPortionUsesPerServingNotBatchForAllNutrients() throws {
        let catalog = try DevelopmentRecipeCatalog.load()
        // The vegan fixture has 390 kcal/serving and 2 servings/batch.
        let request = Planner.Request(targets: .init(calories: 585), restrictions: [.vegan], slots: [.dinner])
        let week = try Planner.generate(request, catalog: catalog)
        for day in week.days {
            #expect(day.meals.first?.portions == 1.5)
            #expect(day.totals == Planner.Nutrition(calories: 585, protein: 27, carbohydrates: 103.5,
                   fat: 6.75, fiber: 20.25, sugar: 6.75, sodium: 67.5))
        }
    }

    @Test func multiSlotTargetsAreDailyAndSummedOnce() throws {
        let catalog = try DevelopmentRecipeCatalog.load()
        let request = Planner.Request(targets: .init(calories: 1170),
                                      restrictions: [.vegan], slots: [.snack, .dinner, .breakfast])
        let days = try Planner.generate(request, catalog: catalog).days
        for day in days {
            #expect(day.meals.map(\.slot) == [.breakfast, .dinner, .snack])
            #expect(day.meals.map(\.portions) == [1, 1, 1])
            #expect(day.totals.calories == 1170 && day.totals.protein == 54 && day.totals.sodium == 135)
        }
    }

    @Test func recipesMustIndividuallySatisfyAllRestrictions() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        recipes[0].dietaryTags = [.vegan]
        recipes[1].dietaryTags = [.glutenFree]
        let request = Planner.Request(targets: .init(calories: 390), restrictions: [.vegan, .glutenFree],
                                      slots: [.lunch])
        let incomplete = try RecipeCatalog(recipes: recipes)
        #expect(throws: Planner.Failure.noEligibleRecipes) { try Planner.generate(request, catalog: incomplete) }
        recipes[1].dietaryTags.insert(.vegan)
        let valid = try RecipeCatalog(recipes: recipes)
        let week = try Planner.generate(request, catalog: valid)
        #expect(week.days.flatMap(\.meals).allSatisfy { $0.recipeID == recipes[1].id })
    }

    @Test func optionalMacroChangesChoiceWithoutSynthesizingOtherTargets() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        // Equal energy; the stable first recipe has less protein. No implicit macro policy.
        recipes[1].calories = recipes[0].calories
        var request = Planner.Request(targets: .init(calories: 390), restrictions: [], slots: [.lunch])
        let catalog = try RecipeCatalog(recipes: recipes)
        let unassessed = try Planner.generate(request, catalog: catalog)
        #expect(unassessed.days[0].meals[0].recipeID == recipes[0].id)
        request.targets.protein = recipes[1].protein
        let requested = try Planner.generate(request, catalog: catalog)
        #expect(requested.days.allSatisfy { $0.meals[0].recipeID == recipes[1].id })
        #expect(requested.targets.carbohydrates == nil && requested.targets.fat == nil)
        #expect(requested.days[0].totals.protein == recipes[1].protein)
    }

    @Test func catalogReorderingAndSerializationDoNotChangeEqualScoreWeek() throws {
        var recipes = try DevelopmentRecipeCatalog.load().recipes
        recipes[1].calories = recipes[0].calories
        let first = try RecipeCatalog(recipes: recipes)
        let reverse = try RecipeCatalog(recipes: Array(recipes.reversed()))
        let request = Planner.Request(targets: .init(calories: 780), restrictions: [], slots: [.lunch, .dinner])
        let week = try Planner.generate(request, catalog: first)
        let again = try Planner.generate(request, catalog: reverse)
        #expect(week == again)
        #expect(week.days.first?.meals.map(\.recipeID) == recipes.map(\.id))
        let roundtrip = try JSONDecoder().decode(Planner.Week.self, from: JSONEncoder().encode(week))
        #expect(roundtrip == week)
    }

    @Test func invalidInputsDoNotYieldAPartialWeek() throws {
        let catalog = try DevelopmentRecipeCatalog.load()
        var r = Planner.Request(targets: .init(calories: 390), restrictions: [], slots: [.lunch])
        #expect(throws: Planner.Failure.missingCatalog) { try Planner.generate(r, catalog: nil) }
        let empty = try RecipeCatalog(recipes: [])
        #expect(throws: Planner.Failure.missingCatalog) { try Planner.generate(r, catalog: empty) }
        for bad in [0, -1, Double.nan, .infinity] {
            r.targets.calories = bad
            #expect(throws: Planner.Failure.invalidTargets) { try Planner.generate(r, catalog: catalog) }
        }
        r.targets.calories = 390
        for bad in [-1, Double.nan, .infinity] {
            r.targets.fat = bad
            #expect(throws: Planner.Failure.invalidTargets) { try Planner.generate(r, catalog: catalog) }
        }
        r.targets.fat = nil
        r.slots = []
        #expect(throws: Planner.Failure.noEnabledSlots) { try Planner.generate(r, catalog: catalog) }
    }

    @Test func impossibleTargetReportsActualIntakeNotRequestedTarget() throws {
        let catalog = try DevelopmentRecipeCatalog.load()
        let request = Planner.Request(targets: .init(calories: 5000), restrictions: [.vegan], slots: [.dinner])
        let week = try Planner.generate(request, catalog: catalog)
        #expect(week.days[0].totals.calories == 780)
        #expect(week.targets.calories == 5000)
    }

    @Test func unusableNutritionCannotProduceAnEmptyOrNonfiniteDay() throws {
        var recipe = try DevelopmentRecipeCatalog.load().recipes[1]
        let request = Planner.Request(targets: .init(calories: 500), restrictions: [], slots: [.lunch])
        recipe.calories = 0
        let zero = try RecipeCatalog(recipes: [recipe])
        #expect(throws: Planner.Failure.unusableNutrition) { try Planner.generate(request, catalog: zero) }
        recipe.calories = 500
        recipe.sodium = Double.greatestFiniteMagnitude
        let extreme = try RecipeCatalog(recipes: [recipe])
        let many = Planner.Request(targets: .init(calories: 2000), restrictions: [],
                                   slots: [.breakfast, .lunch, .dinner, .snack])
        #expect(throws: Planner.Failure.unusableNutrition) { try Planner.generate(many, catalog: extreme) }
    }
}
#endif
