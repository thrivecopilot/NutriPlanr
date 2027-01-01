import Foundation

/// Local preview persistence. This is deliberately not a production data provider.
/// The same storage boundary is used by both dashboard navigation and the Nutrition tab.
struct WeeklyPlanStore {
    enum State: Equatable {
        case catalogUnavailable, profileRequired, empty, changedPreferences, unreadable
        case storageUnavailable
        case ready(Snapshot)

        var snapshot: Snapshot? {
            if case .ready(let value) = self { return value }
            return nil
        }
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

    struct Mark: Codable, Hashable {
        let day: Int
        let slot: WeeklyPlanner.Slot
        let recipeID: UUID
        let portions: Double

        init(day: Int, meal: WeeklyPlanner.Meal) {
            self.day = day; slot = meal.slot; recipeID = meal.recipeID; portions = meal.portions
        }
    }

    struct Snapshot: Equatable {
        let owner: UUID
        let restrictions: Set<DietaryRestriction>
        let week: WeeklyPlanner.Week
        let slots: Set<WeeklyPlanner.Slot>
        let generation: UUID
        let marks: Set<Mark>
        var plannedCount: Int { week.days.reduce(0) { $0 + $1.meals.count } }
    }

    private struct Tracking: Codable {
        let generation: UUID
        var marks: Set<Mark>
    }

    private struct Record: Codable {
        let profileID: UUID
        let restrictions: Set<DietaryRestriction>
        let slots: Set<WeeklyPlanner.Slot>
        var week: WeeklyPlanner.Week
        var tracking: Tracking? // Absent in the original saved-week format.
    }

    // Stores from different views share the same read / validate / write boundary.
    private static let mutationLock = NSLock()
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
        Self.mutationLock.lock(); defer { Self.mutationLock.unlock() }
        return loadLocked(current: current, completed: completed, catalog: catalog)
        #else
        return .catalogUnavailable
        #endif
    }

    #if DEBUG
    private func loadLocked(current: User?, completed: Bool, catalog: RecipeCatalog?) -> State {
        guard let catalog, !catalog.recipes.isEmpty else { return .catalogUnavailable }
        guard let profile = confirmedSavedProfile(current: current, completed: completed) else { return .profileRequired }
        guard let data = defaults.data(forKey: key) else { return .empty }
        guard var record = try? JSONDecoder().decode(Record.self, from: data) else { return .unreadable }
        // Never expose another profile's saved meals.
        guard record.profileID == profile.id else { return .empty }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        guard record.restrictions == request.restrictions, record.slots == request.slots,
              record.week.targets == request.targets else { return .changedPreferences }
        guard WeeklyPlanner.isValid(record.week, for: request, catalog: catalog) else { return .changedPreferences }
        let tracking = record.tracking ?? Tracking(generation: UUID(), marks: [])
        let valid = Set(record.week.days.flatMap { day in day.meals.map { Mark(day: day.number, meal: $0) } })
        guard tracking.marks.isSubset(of: valid) else { return .unreadable }
        if record.tracking == nil {
            record.tracking = tracking
            do { try persist(record) } catch { return .storageUnavailable }
        }
        return .ready(Snapshot(owner: profile.id, restrictions: record.restrictions, week: record.week,
                               slots: record.slots, generation: tracking.generation, marks: tracking.marks))
    }
    #endif

    @discardableResult
    func generateAndSave(current: User?, completed: Bool, catalog: RecipeCatalog?) throws -> WeeklyPlanner.Week {
        #if DEBUG
        Self.mutationLock.lock(); defer { Self.mutationLock.unlock() }
        guard let profile = confirmedSavedProfile(current: current, completed: completed) else { throw SaveError.profileRequired }
        guard let catalog, !catalog.recipes.isEmpty else { throw SaveError.catalogUnavailable }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        let week = try WeeklyPlanner.generate(request, catalog: catalog)
        try persist(Record(profileID: profile.id, restrictions: request.restrictions, slots: request.slots,
                           week: week, tracking: Tracking(generation: UUID(), marks: [])))
        return week
        #else
        throw SaveError.catalogUnavailable
        #endif
    }

    #if DEBUG
    /// Check ownership, current planner inputs and generation even if the two weeks have identical meals.
    /// Keep newer confirmations made while the caller's editor was open.
    private func currentRecord(expected: Snapshot, current: User?, completed: Bool,
                               catalog: RecipeCatalog?) throws -> Record {
        guard let catalog else { throw SaveError.catalogUnavailable }
        guard let saved = loadLocked(current: current, completed: completed, catalog: catalog).snapshot,
              saved.owner == expected.owner, saved.generation == expected.generation,
              saved.restrictions == expected.restrictions, saved.week == expected.week
        else { throw SaveError.staleEdit }
        return Record(profileID: saved.owner, restrictions: saved.restrictions,
                      slots: saved.slots, week: saved.week,
                      tracking: Tracking(generation: saved.generation, marks: saved.marks))
    }

    func setConfirmation(_ confirmed: Bool, expected: Snapshot, day: Int, meal: WeeklyPlanner.Meal,
                         current: User?, completed: Bool, catalog: RecipeCatalog?) throws {
        Self.mutationLock.lock(); defer { Self.mutationLock.unlock() }
        var record = try currentRecord(expected: expected, current: current, completed: completed, catalog: catalog)
        guard record.week.days.first(where: { $0.number == day })?.meals.contains(meal) == true
        else { throw SaveError.invalidMeal }
        let mark = Mark(day: day, meal: meal)
        guard var tracking = record.tracking, tracking.marks.contains(mark) != confirmed else { return }
        if confirmed { tracking.marks.insert(mark) } else { tracking.marks.remove(mark) }
        record.tracking = tracking
        try persist(record)
    }

    @discardableResult
    func editAndSave(expected: Snapshot, day: Int, meal: WeeklyPlanner.Meal,
                     current: User?, completed: Bool, catalog: RecipeCatalog?) throws -> WeeklyPlanner.Week {
        Self.mutationLock.lock(); defer { Self.mutationLock.unlock() }
        var record = try currentRecord(expected: expected, current: current, completed: completed, catalog: catalog)
        guard let profile = current, let catalog else { throw SaveError.staleEdit }
        let request = WeeklyPlanner.Request(confirmedProfile: profile)
        guard let edited = WeeklyPlanner.replacing(meal, on: day, in: record.week, for: request, catalog: catalog)
        else { throw SaveError.invalidMeal }
        _ = try WeeklyGroceryList.rows(for: edited, catalog: catalog)
        if let prior = record.week.days.first(where: { $0.number == day })?.meals.first(where: { $0.slot == meal.slot }),
           prior != meal {
            record.tracking?.marks.remove(Mark(day: day, meal: prior))
        }
        record.week = edited
        try persist(record)
        return edited
    }

    private func persist(_ record: Record) throws {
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
    }
    #endif
}
