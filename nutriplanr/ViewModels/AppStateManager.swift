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
    var weeklyPlanStore: WeeklyPlanStore { WeeklyPlanStore(defaults: defaults) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Load saved state if available
        loadAppState()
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
            }
        }
    }
    
    private func loadAppState() {
        isOnboardingComplete = defaults.bool(forKey: "isOnboardingComplete")
        currentOnboardingStep = defaults.integer(forKey: "currentOnboardingStep")
        
        // Load user data if available
        if let data = defaults.data(forKey: "userData"),
           let decodedUser = try? JSONDecoder().decode(User.self, from: data) {
            user = decodedUser
        }
    }
}

