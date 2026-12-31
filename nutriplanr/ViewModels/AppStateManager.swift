import Foundation
import SwiftUI

@MainActor
class AppStateManager: ObservableObject {
    @Published var isOnboardingComplete: Bool = false
    @Published var currentOnboardingStep: Int = 0
    @Published var totalOnboardingSteps: Int = 8
    
    // User preferences
    @Published var user: User?
    
    private let defaults: UserDefaults
    private var loadedProfileData: Data?
    var weeklyPlanStore: WeeklyPlanStore { WeeklyPlanStore(defaults: defaults) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Load saved state if available
        loadAppState()
    }
    
    enum Destination { case onboarding, recovery, home }

    var destination: Destination {
        guard isOnboardingComplete else { return .onboarding }
        guard let user, ProfileRevision.isUsable(user),
              weeklyPlanStore.confirmedSavedProfile(current: user, completed: true) != nil else { return .recovery }
        return .home
    }

    /// Encode first; a rejected draft must not replace the last saved profile, week or other data.
    @discardableResult
    func saveRevision(_ draft: ProfileRevision) -> Bool {
        // Another instance or a restore can replace the record while the editor is open.
        // Reload before showing another editor instead of writing over a newer profile.
        guard defaults.data(forKey: "userData") == loadedProfileData else {
            loadAppState()
            return false
        }
        guard isOnboardingComplete, defaults.bool(forKey: "isOnboardingComplete"),
              let updated = draft.validated(updating: user),
              let bytes = try? JSONEncoder().encode(updated) else { return false }
        defaults.set(bytes, forKey: "userData")
        guard defaults.data(forKey: "userData") == bytes else { return false }
        loadedProfileData = bytes
        user = updated
        return true
    }

    func completeOnboarding() {
        isOnboardingComplete = true
        saveAppState()
    }
    
    func resetOnboarding() {
        isOnboardingComplete = false
        currentOnboardingStep = 0
        saveAppState()
    }
    
    func updateOnboardingStep(_ step: Int) {
        currentOnboardingStep = step
        saveAppState()
    }
    
    func updateUser(_ user: User) {
        self.user = user
        saveAppState()
    }
    
    private func saveAppState() {
        // Save to UserDefaults
        defaults.set(isOnboardingComplete, forKey: "isOnboardingComplete")
        defaults.set(currentOnboardingStep, forKey: "currentOnboardingStep")
        
        // Save user data if available
        if let user = user {
            if let encoded = try? JSONEncoder().encode(user) {
                defaults.set(encoded, forKey: "userData")
                loadedProfileData = encoded
            }
        }
    }
    
    private func loadAppState() {
        isOnboardingComplete = defaults.bool(forKey: "isOnboardingComplete")
        currentOnboardingStep = defaults.integer(forKey: "currentOnboardingStep")
        
        // Load user data if available
        loadedProfileData = defaults.data(forKey: "userData")
        user = loadedProfileData.flatMap { try? JSONDecoder().decode(User.self, from: $0) }
    }
}

