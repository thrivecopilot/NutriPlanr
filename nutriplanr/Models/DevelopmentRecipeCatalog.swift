#if DEBUG
import Foundation

/// Offline fixtures for development and tests only. All values and tags are synthetic.
enum DevelopmentRecipeCatalog {
    static func load() throws -> RecipeCatalog {
        let grain = Ingredient(id: id(1, 1), name: "Cooked grain (fixture)", category: .grains,
            nutritionalInfo: NutritionalInfo(caloriesPer100g: 120, proteinPer100g: 4,
                carbohydratesPer100g: 22, fatPer100g: 2, fiberPer100g: 3, sugarPer100g: 1, sodiumPer100g: 10), preparationState: "Cooked")
        let beans = Ingredient(id: id(1, 2), name: "Cooked beans (fixture)", category: .legumes,
            nutritionalInfo: NutritionalInfo(caloriesPer100g: 140, proteinPer100g: 8,
                carbohydratesPer100g: 24, fatPer100g: 1, fiberPer100g: 6, sugarPer100g: 2, sodiumPer100g: 20), preparationState: "Cooked")
        let chicken = Ingredient(id: id(1, 3), name: "Cooked chicken (fixture)", category: .protein,
            nutritionalInfo: NutritionalInfo(caloriesPer100g: 165, proteinPer100g: 30,
                carbohydratesPer100g: 0, fatPer100g: 5, fiberPer100g: 0, sugarPer100g: 0, sodiumPer100g: 40), preparationState: "Cooked")

        let beanBowl = try recipe(1, "Bean and grain bowl", .mexican, [.vegan, .vegetarian], servings: 2, [
            RecipeIngredient(id: id(3, 1), ingredient: grain, quantity: 300, unit: .grams),
            RecipeIngredient(id: id(3, 2), ingredient: beans, quantity: 0.3, unit: .kilograms)
        ])
        let chickenBowl = try recipe(2, "Chicken and grain bowl", .mediterranean, [], servings: 1, [
            RecipeIngredient(id: id(3, 3), ingredient: grain, quantity: 200, unit: .grams),
            RecipeIngredient(id: id(3, 4), ingredient: chicken, quantity: 160, unit: .grams)
        ])
        return try RecipeCatalog(recipes: [beanBowl, chickenBowl])
    }

    // Fixed keys, not positions in an array. Never reassign an existing key.
    private static func id(_ family: UInt8, _ key: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, family, key))
    }

    private static func recipe(_ key: UInt8, _ name: String, _ cuisine: CuisineType,
                               _ tags: Set<DietaryRestriction>, servings: Int,
                               _ lines: [RecipeIngredient]) throws -> Recipe {
        guard servings > 0 else { throw CatalogError.invalidServings }
        let components = try lines.map { line -> (NutritionalInfo, Double) in
            guard let grams = line.unit.gramsPerUnit else { throw CatalogError.unsupportedUnit }
            return (line.ingredient.nutritionalInfo, line.quantity * grams / 100 / Double(servings))
        }
        func perServing(_ path: KeyPath<NutritionalInfo, Double>) -> Double {
            components.reduce(0) { $0 + $1.0[keyPath: path] * $1.1 }
        }
        return Recipe(id: id(2, key), name: name, description: "Synthetic development fixture",
                      cuisineType: cuisine, dietaryTags: tags, difficulty: .easy, prepTime: 5,
                      cookTime: 0, servings: servings, calories: perServing(\.caloriesPer100g),
                      protein: perServing(\.proteinPer100g), carbohydrates: perServing(\.carbohydratesPer100g),
                      fat: perServing(\.fatPer100g), fiber: perServing(\.fiberPer100g),
                      sugar: perServing(\.sugarPer100g), sodium: perServing(\.sodiumPer100g),
                      ingredients: lines, instructions: ["Combine the cooked ingredients."],
                      tags: ["synthetic-development-fixture"])
    }
}
#endif
