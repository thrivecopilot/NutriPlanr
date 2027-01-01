import Foundation

// MARK: - User Profile (Temporary structure for onboarding)
struct UserProfile {
    // Missing measurements are not sample values.
    var height: Double = 0 // inches
    var weight: Double = 0 // pounds
    var age: Int = 0

    var gender: Gender = .other {
        didSet { hasGender = true }
    }
    var activityLevel: ActivityLevel = .moderate {
        didSet { hasActivityLevel = true }
    }
    private(set) var hasGender = false
    private(set) var hasActivityLevel = false
    
    // Goals
    var primaryGoal: PrimaryGoal = .maintain
    var goalIntensity: GoalIntensity = .moderate
    var targetWeight: Double?
    // Transient editing state only: preserve the exact text, including incomplete input, across Back/Next.
    private(set) var targetWeightEntry: String?
    var healthImprovementGoals: Set<HealthImprovementGoal> = []
    
    // Preferences
    var dietaryRestrictions: Set<DietaryRestriction> = []
    var cuisinePreferences: Set<CuisineType> = []
    var weeklyBudget: Double = 100.0
    var mealTiming: MealTiming = MealTiming()
    
    // HealthKit
    var useHealthKit: Bool = false
    
    // Computed properties for validation
    var hasBasicInfo: Bool {
        Self.isValidMeasurement(height) && Self.isValidMeasurement(weight) &&
            age > 0 && hasGender && hasActivityLevel
    }
    
    // Avoid non-finite values and values that can't be displayed as an Int.
    static func isValidMeasurement(_ value: Double) -> Bool {
        value.isFinite && value > 0 && value < Double(Int.max)
    }

    static func measurementNumber(_ input: String, locale: Locale) -> Double? {
        let separator = locale.decimalSeparator ?? "."
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // These inputs never display grouping. Do not silently reinterpret a pasted grouping mark.
        guard separator == "." || !text.contains(".") else { return nil }
        let canonical = asciiDigits(text.replacingOccurrences(of: separator, with: "."))
        guard canonical.allSatisfy({ "0123456789.eE+-".contains($0) }),
              let value = Double(canonical), value.isFinite else { return nil }
        return value
    }

    private static func asciiDigits(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            if scalar.properties.numericType == .decimal, let digit = Character(String(scalar)).wholeNumberValue {
                return String(digit)
            }
            return String(scalar)
        }.joined()
    }

    static func entryInteger(_ text: String) -> Int? {
        Int(asciiDigits(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    static func measurementText(_ value: Double, locale: Locale) -> String {
        // String(Double) round-trips; don't use the two-decimal summary formatter for editable text.
        var valueText = String(value)
        if valueText.hasSuffix(".0") { valueText.removeLast(2) }
        return valueText.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }

    mutating func enterHeight(feet: String, inches: String, locale: Locale) {
        guard let ft = Self.entryInteger(feet), ft >= 0,
              let remainder = Self.measurementNumber(inches, locale: locale), (0..<12).contains(remainder) else {
            height = 0
            return
        }
        let total = Double(ft) * 12 + remainder
        height = Self.isValidMeasurement(total) ? total : 0
    }

    mutating func enterWeight(_ text: String, locale: Locale) {
        weight = Self.measurementNumber(text, locale: locale).flatMap { Self.isValidMeasurement($0) ? $0 : nil } ?? 0
    }

    func targetEntryText(locale: Locale) -> String {
        targetWeightEntry ?? targetWeight.map { Self.measurementText($0, locale: locale) } ?? ""
    }

    mutating func enterTargetWeight(_ text: String, locale: Locale) {
        targetWeightEntry = text
        targetWeight = Self.measurementNumber(text, locale: locale).flatMap { Self.isValidMeasurement($0) ? $0 : nil }
    }

    var canContinueGoals: Bool {
        guard primaryGoal == .loseWeight || primaryGoal == .gainWeight else { return true }
        return (targetWeightEntry ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || targetWeight != nil
    }

    mutating func selectGender(_ value: Gender?) {
        gender = value ?? .other
        hasGender = value != nil
    }

    mutating func selectActivityLevel(_ value: ActivityLevel?) {
        activityLevel = value ?? .moderate
        hasActivityLevel = value != nil
    }

    // Apple Health does not guarantee that any read permission was granted.
    // Import only actual valid values and leave missing inputs unconfirmed.
    mutating func applyHealthImport(_ data: HealthKitData?) {
        height = (data?.height).flatMap { Self.isValidMeasurement($0) ? $0 : nil } ?? 0
        weight = (data?.weight).flatMap { Self.isValidMeasurement($0) ? $0 : nil } ?? 0
        age = (data?.age).flatMap { $0 > 0 ? $0 : nil } ?? 0
        gender = data?.gender ?? .other
        hasGender = data?.gender != nil

        // Do not estimate activity from the fact that Apple Health connected.
        // The current service only fetches physical measurements and characteristics.
        activityLevel = .moderate
        hasActivityLevel = false
        useHealthKit = height > 0 || weight > 0 || age > 0 || hasGender
    }

    var hasGoals: Bool {
        primaryGoal != .maintain || (targetWeight != nil && targetWeight! > 0)
    }
    
    var hasPreferences: Bool {
        !dietaryRestrictions.isEmpty ||
        !cuisinePreferences.isEmpty ||
        weeklyBudget > 0
    }
    
    func createUser() -> User {
        return User(
            height: height,
            weight: weight,
            age: age,
            gender: gender,
            activityLevel: activityLevel,
            primaryGoal: primaryGoal,
            goalIntensity: goalIntensity,
            targetWeight: targetWeight,
            dietaryRestrictions: dietaryRestrictions,
            cuisinePreferences: cuisinePreferences,
            weeklyBudget: weeklyBudget,
            mealTiming: mealTiming,
            healthImprovementGoals: healthImprovementGoals
        )
    }
    
    func calculateMaintenanceCalories() -> Double {
        // Mifflin-St Jeor Equation (using inches and pounds)
        let heightInCm = height * 2.54
        let weightInKg = weight * 0.453592
        
        let bmr: Double
        switch gender {
        case .male:
            bmr = 10 * weightInKg + 6.25 * heightInCm - 5 * Double(age) + 5
        case .female:
            bmr = 10 * weightInKg + 6.25 * heightInCm - 5 * Double(age) - 161
        case .other:
            // Use average of male and female calculations
            let maleBMR = 10 * weightInKg + 6.25 * heightInCm - 5 * Double(age) + 5
            let femaleBMR = 10 * weightInKg + 6.25 * heightInCm - 5 * Double(age) - 161
            bmr = (maleBMR + femaleBMR) / 2
        }
        
        return bmr * activityLevel.multiplier
    }
    
    func calculateTargetCalories() -> Double {
        let maintenance = calculateMaintenanceCalories()
        switch primaryGoal {
        case .loseWeight:
            let deficit = goalIntensity.calorieDeficit
            return maintenance - deficit
        case .gainWeight:
            let surplus = goalIntensity.calorieSurplus
            return maintenance + surplus
        case .maintain, .improveHealth:
            return maintenance
        }
    }
}

extension UserProfile {
    // Storage and onboarding entry use inches and pounds. Format only for display.
    func summaryHeight(locale: Locale = .current) -> String {
        "\(Self.displayNumber(height, locale: locale)) in"
    }

    func summaryWeight(locale: Locale = .current) -> String {
        "\(Self.displayNumber(weight, locale: locale)) lb"
    }

    func summaryTargetWeight(locale: Locale = .current) -> String? {
        targetWeight.map { "\(Self.displayNumber($0, locale: locale)) lb" }
    }

    private static func displayNumber(_ value: Double, locale: Locale) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...2)))
    }
}
