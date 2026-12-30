import Foundation

/// Local preview persistence. This is deliberately not a production data provider.
/// The same storage boundary is used by both dashboard navigation and the Nutrition tab.
struct WeeklyPlanStore {
    enum State: Equatable {
        case catalogUnavailable, profileRequired, empty, changedPreferences, unreadable
        case ready(WeeklyPlanner.Week)
    }

    enum SaveError: LocalizedError, Equatable {
        case profileRequired, catalogUnavailable, storageUnavailable

        var errorDescription: String? {
            switch self {
            case .profileRequired: return "Review and save your profile before generating a plan."
            case .catalogUnavailable: return "A reviewed recipe catalog is not available yet."
            case .storageUnavailable: return "The week could not be saved. Try again."
            }
        }
    }

    private struct Record: Codable {
        let profileID: UUID
        let restrictions: Set<DietaryRestriction>
        let slots: Set<WeeklyPlanner.Slot>
        let week: WeeklyPlanner.Week
    }

    private let defaults: UserDefaults
    private let key = "weeklyPlan.development.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Only the saved, completed profile may be used. Never manufacture User().
    func confirmedSavedProfile(current: User?, completed: Bool) -> User? {
        guard completed, defaults.bool(forKey: "isOnboardingComplete"),
              let current, let data = defaults.data(forKey: "userData"),
              let saved = try? JSONDecoder().decode(User.self, from: data),
              current.id == saved.id,
              current.height == saved.height, current.weight == saved.weight,
              current.age == saved.age, current.gender == saved.gender,
              current.activityLevel == saved.activityLevel, current.primaryGoal == saved.primaryGoal,
              current.goalIntensity == saved.goalIntensity,
              saved.height.isFinite, saved.height > 0, saved.weight.isFinite, saved.weight > 0,
              saved.age > 0 else { return nil }
        let live = WeeklyPlanner.Request(confirmedProfile: current)
        let persisted = WeeklyPlanner.Request(confirmedProfile: saved)
        guard live.targets == persisted.targets, live.restrictions == persisted.restrictions,
              live.slots == persisted.slots else { return nil }
        return saved
    }

    static func developmentCatalog() throws -> RecipeCatalog? {
        #if DEBUG
        return try DevelopmentRecipeCatalog.load()
        #else
        return nil
        #endif
    }

    func load(current: User?, completed: Bool, catalog: RecipeCatalog?) -> State {
        #if DEBUG
        guard let catalog, !catalog.recipes.isEmpty else { return .catalogUnavailable }
        guard let profile = confirmedSavedProfile(current: current, completed: completed) else { return .profileRequired }
        guard let data = defaults.data(forKey: key) else { return .empty }
        guard let record = try? JSONDecoder().decode(Record.self, from: data) else { return .unreadable }
        // Never expose another profile's saved meals.
        guard record.profileID == profile.id else { return .empty }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        guard record.restrictions == request.restrictions, record.slots == request.slots,
              record.week.targets == request.targets else { return .changedPreferences }
        // The preview is deterministic and read-only. A changed or corrupt catalog/week must
        // not surface a stale recipe, portion or misleading nutrient total. Do not replace it
        // here; the user decides whether to generate again.
        guard let expected = try? WeeklyPlanner.generate(request, catalog: catalog),
              expected == record.week else { return .changedPreferences }
        return .ready(record.week)
        #else
        // Even if a Debug build's defaults survived installation, Release cannot load them.
        return .catalogUnavailable
        #endif
    }

    @discardableResult
    func generateAndSave(current: User?, completed: Bool, catalog: RecipeCatalog?) throws -> WeeklyPlanner.Week {
        #if DEBUG
        guard let profile = confirmedSavedProfile(current: current, completed: completed) else { throw SaveError.profileRequired }
        guard let catalog, !catalog.recipes.isEmpty else { throw SaveError.catalogUnavailable }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        let week = try WeeklyPlanner.generate(request, catalog: catalog)
        let record = Record(profileID: profile.id, restrictions: request.restrictions,
                            slots: request.slots, week: week)
        // Encode before replacing the saved week. Failed planning or encoding changes nothing.
        let data = try JSONEncoder().encode(record)
        defaults.set(data, forKey: key)
        guard defaults.data(forKey: key) == data else { throw SaveError.storageUnavailable }
        return week
        #else
        throw SaveError.catalogUnavailable
        #endif
    }
}
