import Foundation

/// Offline planner. The caller confirms the profile before constructing a request.
enum WeeklyPlanner {
    typealias Slot = MealTiming.Slot

    struct Targets: Codable, Equatable {
        var calories: Double
        var protein: Double? = nil       // g/day; nil means not assessed
        var carbohydrates: Double? = nil
        var fat: Double? = nil

        fileprivate var isValid: Bool {
            calories.isFinite && calories > 0 &&
                [protein, carbohydrates, fat].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 }
        }
    }

    struct Request {
        var targets: Targets
        var restrictions: Set<DietaryRestriction>
        var slots: Set<Slot>

        init(targets: Targets, restrictions: Set<DietaryRestriction>, slots: Set<Slot>) {
            self.targets = targets
            self.restrictions = restrictions
            self.slots = slots
        }

        /// Uses only the existing calorie policy. No macro, allergy, price or timing assumptions.
        init(confirmedProfile user: User) {
            let timing = user.mealTiming
            let slots = timing.enabledSlots
            self.init(targets: Targets(calories: user.targetCalories),
                      restrictions: user.dietaryRestrictions, slots: slots)
        }
    }

    struct Nutrition: Codable, Equatable {
        var calories = 0.0
        var protein = 0.0
        var carbohydrates = 0.0
        var fat = 0.0
        var fiber = 0.0
        var sugar = 0.0
        var sodium = 0.0 // mg; other nutrients are grams, energy is kcal

        fileprivate func adding(_ r: Recipe, portions: Double) -> Self? {
            let n = Self(calories: calories + r.calories * portions,
                         protein: protein + r.protein * portions,
                         carbohydrates: carbohydrates + r.carbohydrates * portions,
                         fat: fat + r.fat * portions, fiber: fiber + r.fiber * portions,
                         sugar: sugar + r.sugar * portions, sodium: sodium + r.sodium * portions)
            guard [n.calories, n.protein, n.carbohydrates, n.fat, n.fiber, n.sugar, n.sodium]
                .allSatisfy({ $0.isFinite }) else { return nil }
            return n
        }

        /// Compare running totals against progress through the day, not against a full day's
        /// target at each slot. This is a ranking heuristic, not a claim that a target is met.
        fileprivate func distance(to targets: Targets, progress: Double) -> Double {
            let pairs: [(Double, Double?)] = [(calories, targets.calories), (protein, targets.protein),
                                              (carbohydrates, targets.carbohydrates), (fat, targets.fat)]
            // Divide each error by the same constant to avoid overflow when summing distant targets.
            return pairs.reduce(0.0) { sum, pair in
                guard let daily = pair.1 else { return sum }
                let expected = daily * progress
                return sum + (abs(pair.0 - expected) / max(1, expected)) / 4
            }
        }
    }

    // Order is the generator's tie-breaker. The editor offers these same counts in numeric order.
    static let servingCounts = [1.0, 0.5, 1.5, 2.0]

    static func eligibleRecipes(in catalog: RecipeCatalog, restrictions: Set<DietaryRestriction>) -> [Recipe] {
        catalog.recipes.filter { restrictions.isSubset(of: $0.dietaryTags) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    struct Meal: Codable, Equatable {
        let slot: Slot
        let recipeID: UUID
        /// Number of the catalog recipe's per-serving portions, not batches.
        let portions: Double
    }
    struct Day: Codable, Equatable {
        let number: Int // 1...7, relative to the start date chosen by the UI
        let meals: [Meal]
        let totals: Nutrition
    }
    struct Week: Codable, Equatable {
        let targets: Targets
        let days: [Day]
    }

    enum Failure: Error, Equatable, LocalizedError {
        case invalidTargets, noEnabledSlots, missingCatalog, noEligibleRecipes, unusableNutrition

        var errorDescription: String? {
            switch self {
            case .invalidTargets: return "Review the daily targets before generating a plan."
            case .noEnabledSlots: return "Enable at least one meal in your preferences."
            case .missingCatalog: return "No recipe catalog is available for planning."
            case .noEligibleRecipes: return "No recipe in this catalog matches all your dietary restrictions."
            case .unusableNutrition: return "The eligible recipes do not have usable nutrition for this plan."
            }
        }
    }

    /// No time, randomness, network, or catalog-order dependency. The slot labels place meals
    /// in an enabled slot, not at a clock time. Budget and medical outcomes are not assessed.
    static func generate(_ request: Request, catalog: RecipeCatalog?) throws -> Week {
        guard request.targets.isValid else { throw Failure.invalidTargets }
        let slots = Slot.allCases.filter { request.slots.contains($0) }
        guard !slots.isEmpty else { throw Failure.noEnabledSlots }
        guard let catalog, !catalog.recipes.isEmpty else { throw Failure.missingCatalog }
        let eligible = eligibleRecipes(in: catalog, restrictions: request.restrictions)
        guard !eligible.isEmpty else { throw Failure.noEligibleRecipes }

        var uses = [UUID: Int]()
        var days = [Day]()
        for number in 1...7 {
            var meals = [Meal]()
            var total = Nutrition()
            for (index, slot) in slots.enumerated() {
                let progress = Double(index + 1) / Double(slots.count)
                var best: (meal: Meal, total: Nutrition, score: Double, uses: Int)?
                // Realistic discrete portions for comparing recipes, not a dietary threshold.
                // Equal scores prefer less-used recipes, then stable recipe ID and whole portions.
                for recipe in eligible where recipe.calories > 0 {
                    let count = uses[recipe.id, default: 0]
                    for portions in servingCounts {
                        guard let next = total.adding(recipe, portions: portions) else { continue }
                        let score = next.distance(to: request.targets, progress: progress)
                        if let best, !(score < best.score || (score == best.score && count < best.uses)) {
                            continue
                        }
                        best = (Meal(slot: slot, recipeID: recipe.id, portions: portions), next, score, count)
                    }
                }
                guard let best else { throw Failure.unusableNutrition }
                meals.append(best.meal)
                total = best.total
                uses[best.meal.recipeID, default: 0] += 1
            }
            days.append(Day(number: number, meals: meals, totals: total))
        }
        return Week(targets: request.targets, days: days)
    }
}

#if DEBUG
extension WeeklyPlanner {
    /// Rebuild every nutrient from per-serving values; never trust totals in local storage.
    private static func checkedTotals(_ meals: [Meal], slots: [Slot], recipes: [UUID: Recipe]) -> Nutrition? {
        guard meals.map(\.slot) == slots else { return nil }
        var total = Nutrition()
        for meal in meals {
            guard servingCounts.contains(meal.portions), let recipe = recipes[meal.recipeID],
                  recipe.calories > 0, let next = total.adding(recipe, portions: meal.portions) else { return nil }
            total = next
        }
        return total
    }

    static func isValid(_ week: Week, for request: Request, catalog: RecipeCatalog) -> Bool {
        let slots = Slot.allCases.filter(request.slots.contains)
        let recipes = Dictionary(uniqueKeysWithValues: eligibleRecipes(in: catalog, restrictions: request.restrictions).map { ($0.id, $0) })
        guard request.targets.isValid, week.targets == request.targets, !slots.isEmpty,
              week.days.map(\.number) == Array(1...7) else { return false }
        return week.days.allSatisfy { checkedTotals($0.meals, slots: slots, recipes: recipes) == $0.totals }
    }

    /// Called only with the validated, current saved week. Change one addressed meal, not its neighbors.
    static func replacing(_ meal: Meal, on dayNumber: Int, in week: Week, for request: Request,
                          catalog: RecipeCatalog) -> Week? {
        var days = week.days
        guard let d = days.firstIndex(where: { $0.number == dayNumber }),
              let m = days[d].meals.firstIndex(where: { $0.slot == meal.slot }) else { return nil }
        var meals = days[d].meals
        meals[m] = meal
        let recipes = Dictionary(uniqueKeysWithValues: eligibleRecipes(in: catalog, restrictions: request.restrictions).map { ($0.id, $0) })
        guard let totals = checkedTotals(meals, slots: Slot.allCases.filter(request.slots.contains), recipes: recipes) else { return nil }
        days[d] = Day(number: dayNumber, meals: meals, totals: totals)
        return Week(targets: week.targets, days: days)
    }
}
#endif
