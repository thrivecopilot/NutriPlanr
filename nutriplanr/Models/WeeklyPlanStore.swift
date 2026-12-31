import Foundation

/// Local preview persistence. This is deliberately not a production data provider.
/// The same storage boundary is used by both dashboard navigation and the Nutrition tab.
struct WeeklyPlanStore {
    enum State: Equatable {
        case catalogUnavailable, profileRequired, empty, changedPreferences, unreadable
        case ready(WeeklyPlanner.Week)
    }

    enum SaveError: LocalizedError, Equatable {
        case profileRequired, catalogUnavailable, storageUnavailable, staleEdit, invalidMeal

        var errorDescription: String? {
            switch self {
            case .profileRequired: return "Review and save your profile before generating a plan."
            case .catalogUnavailable: return "A reviewed recipe catalog is not available yet."
            case .staleEdit: return "The saved week or profile changed. Reopen the meal to edit it."
            case .invalidMeal: return "Choose an eligible recipe and a listed serving count."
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
        guard WeeklyPlanner.isValid(record.week, for: request, catalog: catalog) else { return .changedPreferences }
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
        return try persist(week, for: request, owner: profile.id)
        #else
        throw SaveError.catalogUnavailable
        #endif
    }

    #if DEBUG
    struct EditSnapshot {
        let owner: UUID
        let restrictions: Set<DietaryRestriction>
        let week: WeeklyPlanner.Week

        init(profile: User, week: WeeklyPlanner.Week) {
            owner = profile.id
            restrictions = profile.dietaryRestrictions
            self.week = week
        }
    }

    /// Snapshot and owner are captured when the sheet opens. A stale editor must not overwrite
    /// a newer save, even if a different profile happens to generate exactly the same week.
    @discardableResult
    func editAndSave(expected: EditSnapshot, day: Int, meal: WeeklyPlanner.Meal,
                     current: User?, completed: Bool, catalog: RecipeCatalog?) throws -> WeeklyPlanner.Week {
        guard let profile = confirmedSavedProfile(current: current, completed: completed), profile.id == expected.owner,
              profile.dietaryRestrictions == expected.restrictions
        else { throw SaveError.staleEdit }
        guard let catalog else { throw SaveError.catalogUnavailable }
        guard case let .ready(saved) = load(current: current, completed: completed, catalog: catalog),
              saved == expected.week else { throw SaveError.staleEdit }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        guard let edited = WeeklyPlanner.replacing(meal, on: day, in: saved, for: request, catalog: catalog)
        else { throw SaveError.invalidMeal }
        // Do not commit an edit that makes the derived ingredient quantities unrepresentable.
        _ = try WeeklyGroceryList.rows(for: edited, catalog: catalog)
        return try persist(edited, for: request, owner: profile.id)
    }

    private func persist(_ week: WeeklyPlanner.Week, for request: WeeklyPlanner.Request,
                         owner: UUID) throws -> WeeklyPlanner.Week {
        let record = Record(profileID: owner, restrictions: request.restrictions,
                            slots: request.slots, week: week)
        // Encode before replacing the saved week. Failed planning or encoding changes nothing.
        let data = try JSONEncoder().encode(record)
        let prior = defaults.data(forKey: key)
        defaults.set(data, forKey: key)
        let observed = defaults.data(forKey: key)
        guard observed == data else {
            // If the write left no readable record, restore the prior bytes. Do not roll back
            // a different, readable record that a second writer may have just saved.
            if let prior, observed != prior,
               observed.flatMap({ try? JSONDecoder().decode(Record.self, from: $0) }) == nil {
                defaults.set(prior, forKey: key)
            }
            throw SaveError.storageUnavailable
        }
        return week
    }
    #endif
}
