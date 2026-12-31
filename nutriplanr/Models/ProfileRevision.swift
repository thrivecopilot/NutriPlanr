import Foundation

/// A value draft: opening or cancelling an editor must not write to preferences.
struct ProfileRevision {
    let originalID: UUID?
    var height, weight, age, budget, targetWeight: String
    var gender: Gender?
    var activity: ActivityLevel?
    var goal: PrimaryGoal?
    var intensity: GoalIntensity?
    var restrictions: Set<DietaryRestriction>
    var timing: MealTiming

    init(_ saved: User?) {
        originalID = saved?.id
        height = saved.map { String($0.height) } ?? ""
        weight = saved.map { String($0.weight) } ?? ""
        age = saved.map { String($0.age) } ?? ""
        budget = saved.map { String($0.weeklyBudget) } ?? ""
        targetWeight = saved?.targetWeight.map { String($0) } ?? ""
        gender = saved?.gender
        activity = saved?.activityLevel
        goal = saved?.primaryGoal
        intensity = saved?.goalIntensity
        restrictions = saved?.dietaryRestrictions ?? []
        timing = saved?.mealTiming ?? MealTiming()
        if saved == nil {
            for slot in MealTiming.Slot.allCases { timing.setIncluded(slot, false) }
        }
    }

    private func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(trimmed.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: "."))
    }

    /// Input/representation checks, not clinical cutoffs. Legacy views display these as Int.
    static func displayable(_ value: Double) -> Bool {
        value.isFinite && value > 0 && value < Double(Int.max)
    }

    static func isUsable(_ user: User) -> Bool {
        displayable(user.height) && displayable(user.weight) && user.age > 0 &&
        (user.targetWeight.map(displayable) ?? true) &&
        user.weeklyBudget.isFinite && user.weeklyBudget >= 0 && user.weeklyBudget < Double(Int.max) &&
        user.targetCalories.isFinite && user.targetCalories >= Double(Int.min) &&
        user.targetCalories < Double(Int.max)
    }

    func validated(updating original: User?) -> User? {
        guard originalID == original?.id, let h = number(height), let w = number(weight),
              let years = Int(age.trimmingCharacters(in: .whitespacesAndNewlines)),
              let amount = number(budget), let gender, let activity, let goal,
              let intensity, !timing.enabledSlots.isEmpty else { return nil }
        let target = number(targetWeight)
        guard targetWeight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || target != nil else { return nil }
        // A valid edit keeps identity, import metadata, cuisine preferences and health goals.
        // A completely unreadable record must never attach a new profile to a previous user's meals.
        var result = original ?? User(height: h, weight: w, age: years, gender: gender,
                                      activityLevel: activity, primaryGoal: goal, goalIntensity: intensity,
                                      targetWeight: target, dietaryRestrictions: restrictions,
                                      weeklyBudget: amount, mealTiming: timing)
        result.height = h
        result.weight = w
        result.age = years
        result.gender = gender
        result.activityLevel = activity
        result.primaryGoal = goal
        result.goalIntensity = intensity
        result.weeklyBudget = amount
        result.targetWeight = target
        result.dietaryRestrictions = restrictions
        result.mealTiming = timing
        return Self.isUsable(result) ? result : nil
    }
}
