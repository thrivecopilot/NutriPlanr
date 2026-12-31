#if DEBUG
import Foundation
import Testing
@testable import nutriplanr

struct RecipeCatalogTests {
    @Test func identitiesSurviveLocalFileRoundTrip() throws {
        let original = try DevelopmentRecipeCatalog.load()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try JSONEncoder().encode(original).write(to: url, options: .atomic)
        let restored = try JSONDecoder().decode(RecipeCatalog.self, from: Data(contentsOf: url))
        let secondLoad = try DevelopmentRecipeCatalog.load()
        func ids(_ catalog: RecipeCatalog) -> [UUID] {
            catalog.recipes.flatMap { recipe in
                [recipe.id] + recipe.ingredients.flatMap { [$0.id, $0.ingredient.id] }
            }
        }
        #expect(ids(restored) == ids(original))
        #expect(ids(secondLoad) == ids(original))
        #expect(restored.recipes[0].ingredients[0].ingredient.id == restored.recipes[1].ingredients[0].ingredient.id)
    }

    @Test func ingredientWeightsProduceOneServingNotTheWholeBatch() throws {
        let recipe = try DevelopmentRecipeCatalog.load().recipes[0]
        #expect(recipe.servings == 2)
        #expect(recipe.calories == 390 && recipe.protein == 18 && recipe.carbohydrates == 69)
        #expect(recipe.fat == 4.5 && recipe.fiber == 13.5 && recipe.sugar == 4.5 && recipe.sodium == 45)
        #expect(recipe.totalCalories == 780 && recipe.totalProtein == 36)
        #expect(recipe.totalCarbohydrates == 138 && recipe.totalFat == 9)
        #expect(MeasurementUnit.pounds.gramsPerUnit == 453.59237)
        #expect(MeasurementUnit.ounces.gramsPerUnit == 28.349523125)
    }

    @Test func invalidServingsRejectedOnReadAndConstruction() throws {
        var recipe = try DevelopmentRecipeCatalog.load().recipes[0]
        for servings in [0, -1] {
            recipe.servings = servings
            #expect(throws: CatalogError.invalidServings) { try RecipeCatalog(recipes: [recipe]) }
            let malformed = try JSONEncoder().encode([recipe])
            #expect(throws: CatalogError.invalidServings) {
                try JSONDecoder().decode(RecipeCatalog.self, from: malformed)
            }
        }
    }

    @Test func rejectUnsupportedUnitsInvalidQuantitiesAndMissingLines() throws {
        var recipe = try DevelopmentRecipeCatalog.load().recipes[0]
        for unit in [MeasurementUnit.cups, .pieces, .milliliters, .slices] {
            recipe.ingredients[0].unit = unit
            #expect(throws: CatalogError.unsupportedUnit) { try RecipeCatalog(recipes: [recipe]) }
        }
        recipe.ingredients[0].unit = .kilograms
        for quantity in [0, -1, Double.nan, .infinity, .greatestFiniteMagnitude] {
            recipe.ingredients[0].quantity = quantity
            #expect(throws: CatalogError.invalidQuantity) { try RecipeCatalog(recipes: [recipe]) }
        }
        recipe.ingredients = []
        #expect(throws: CatalogError.missingIngredients) { try RecipeCatalog(recipes: [recipe]) }
    }

    @Test func rejectInvalidNutritionAndBatchOverflow() throws {
        let original = try DevelopmentRecipeCatalog.load().recipes[0]
        var recipe = original
        recipe.ingredients[0].ingredient.nutritionalInfo.sodiumPer100g = -1
        #expect(throws: CatalogError.invalidNutrition) { try RecipeCatalog(recipes: [recipe]) }
        recipe = original
        for value in [-1, Double.nan, .infinity, .greatestFiniteMagnitude] {
            recipe.calories = value
            #expect(throws: CatalogError.invalidNutrition) { try RecipeCatalog(recipes: [recipe]) }
        }
    }

    @Test func rejectInvalidDurationsBeforeComputingTotalTime() throws {
        var recipe = try DevelopmentRecipeCatalog.load().recipes[0]
        recipe.cookTime = -1
        #expect(throws: CatalogError.invalidDuration) { try RecipeCatalog(recipes: [recipe]) }
        recipe.cookTime = Int.max
        #expect(throws: CatalogError.invalidDuration) { try RecipeCatalog(recipes: [recipe]) }
    }

    @Test func missingPersistedIdentityDoesNotSilentlyCreateANewRecipe() throws {
        let bytes = try JSONEncoder().encode(DevelopmentRecipeCatalog.load().recipes[0])
        var object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        object.removeValue(forKey: "id")
        let corrupted = try JSONSerialization.data(withJSONObject: [object])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(RecipeCatalog.self, from: corrupted) }
    }

    @Test func rejectAmbiguousIdentities() throws {
        let recipes = try DevelopmentRecipeCatalog.load().recipes
        #expect(throws: CatalogError.duplicateRecipeID) { try RecipeCatalog(recipes: [recipes[0], recipes[0]]) }
        var recipe = recipes[0]
        recipe.ingredients.append(recipe.ingredients[0])
        #expect(throws: CatalogError.duplicateLineID) { try RecipeCatalog(recipes: [recipe]) }
        var other = recipes[1]
        other.ingredients[0].ingredient.name = "Different ingredient using the same key"
        #expect(throws: CatalogError.conflictingIngredient) { try RecipeCatalog(recipes: [recipes[0], other]) }
    }
}
#endif
