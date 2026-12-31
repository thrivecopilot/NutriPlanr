#if DEBUG
import Foundation

/// Derived from the displayed saved week. Never generates a week or writes its own list.
enum WeeklyGroceryList {
    struct Key: Hashable {
        let ingredientID: UUID
        let note: String?
        // Unknown state: only repeated uses of this exact recipe line can safely be added.
        let unknownRecipeID: UUID?
        let unknownLineID: UUID?
    }

    struct Row: Identifiable, Equatable {
        let id: Key
        let name: String
        let preparationState: String?
        let note: String?
        var recipeGrams: Double
        // The catalog does not supply a verified purchase form or yield.
        var verifiedPurchaseGrams: Double? { nil }
    }

    enum Failure: Error, Equatable {
        case missingCatalog, missingRecipe, invalidQuantity, emptyWeek
    }

    static func rows(for week: WeeklyPlanner.Week, catalog: RecipeCatalog?) throws -> [Row] {
        guard let catalog, !catalog.recipes.isEmpty else { throw Failure.missingCatalog }
        // RecipeCatalog has validated unique IDs, batch servings and mass units.
        let recipes = Dictionary(uniqueKeysWithValues: catalog.recipes.map { ($0.id, $0) })
        var rows: [Row] = []
        var indexes: [Key: Int] = [:]
        for day in week.days {
            for meal in day.meals {
                guard let recipe = recipes[meal.recipeID] else { throw Failure.missingRecipe }
                guard meal.portions.isFinite, meal.portions > 0 else { throw Failure.invalidQuantity }
                let scale = meal.portions / Double(recipe.servings)
                for line in recipe.ingredients {
                    guard let factor = line.unit.gramsPerUnit else { throw CatalogError.unsupportedUnit }
                    let grams = line.quantity * factor * scale
                    guard grams.isFinite, grams > 0 else { throw Failure.invalidQuantity }
                    let ingredient = line.ingredient
                    let state = nonblank(ingredient.preparationState)
                    let note = nonblank(line.notes)
                    let key = Key(ingredientID: ingredient.id, note: note,
                                  unknownRecipeID: state == nil ? recipe.id : nil,
                                  unknownLineID: state == nil ? line.id : nil)
                    if let index = indexes[key] {
                        let total = rows[index].recipeGrams + grams
                        guard total.isFinite else { throw Failure.invalidQuantity }
                        rows[index].recipeGrams = total
                    } else {
                        indexes[key] = rows.count
                        rows.append(Row(id: key, name: ingredient.name, preparationState: state,
                                        note: note, recipeGrams: grams))
                    }
                }
            }
        }
        guard !rows.isEmpty else { throw Failure.emptyWeek }
        return rows
    }

    private static func nonblank(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }
}
#endif
