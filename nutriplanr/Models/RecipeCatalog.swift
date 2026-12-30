import Foundation

/// An ordered snapshot. Both fresh and persisted catalogs pass through the same validator.
struct RecipeCatalog: Codable {
    let recipes: [Recipe]

    init(recipes: [Recipe]) throws {
        var recipeIDs = Set<UUID>()
        var ingredientsByID: [UUID: Ingredient] = [:]
        for recipe in recipes {
            guard recipeIDs.insert(recipe.id).inserted else { throw CatalogError.duplicateRecipeID }
            guard recipe.servings > 0 else { throw CatalogError.invalidServings }
            guard recipe.prepTime >= 0, recipe.cookTime >= 0,
                  !recipe.prepTime.addingReportingOverflow(recipe.cookTime).overflow else {
                throw CatalogError.invalidDuration
            }
            guard !recipe.ingredients.isEmpty else { throw CatalogError.missingIngredients }
            let perServing = [recipe.calories, recipe.protein, recipe.carbohydrates, recipe.fat,
                              recipe.fiber, recipe.sugar, recipe.sodium]
            guard perServing.allSatisfy({
                $0 >= 0 && ($0 * Double(recipe.servings)).isFinite
            }) else { throw CatalogError.invalidNutrition }

            var lineIDs = Set<UUID>()
            for line in recipe.ingredients {
                guard lineIDs.insert(line.id).inserted else { throw CatalogError.duplicateLineID }
                guard let factor = line.unit.gramsPerUnit else { throw CatalogError.unsupportedUnit }
                guard line.quantity > 0, (line.quantity * factor).isFinite else {
                    throw CatalogError.invalidQuantity
                }
                let ingredient = line.ingredient
                if let previous = ingredientsByID[ingredient.id], previous != ingredient {
                    throw CatalogError.conflictingIngredient
                }
                let info = ingredient.nutritionalInfo
                let per100g = [info.caloriesPer100g, info.proteinPer100g, info.carbohydratesPer100g,
                               info.fatPer100g, info.fiberPer100g, info.sugarPer100g, info.sodiumPer100g]
                guard per100g.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                    throw CatalogError.invalidNutrition
                }
                ingredientsByID[ingredient.id] = ingredient
            }
        }
        self.recipes = recipes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(recipes: container.decode([Recipe].self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(recipes)
    }
}

enum CatalogError: Error, Equatable {
    case duplicateRecipeID, duplicateLineID, conflictingIngredient
    case invalidServings, invalidDuration, missingIngredients, unsupportedUnit, invalidQuantity, invalidNutrition
}

extension MeasurementUnit {
    /// Volume and counts need ingredient-specific weights. Do not treat a cup or a piece as grams.
    var gramsPerUnit: Double? {
        switch self {
        case .grams: return 1
        case .kilograms: return 1_000
        case .ounces: return 28.349523125
        case .pounds: return 453.59237
        default: return nil
        }
    }
}
