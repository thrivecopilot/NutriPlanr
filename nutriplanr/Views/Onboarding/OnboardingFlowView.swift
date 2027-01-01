import SwiftUI

struct OnboardingFlowView: View {
    @EnvironmentObject var appStateManager: AppStateManager
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var currentStep: OnboardingStep = .welcome
    @State private var userProfile = UserProfile()
    @State private var useHealthKit: Bool = false
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if !scrollBasicNavigation {
                    OnboardingProgressView(currentStep: currentStep)
                }
                stepContent
                    .padding(.horizontal, Spacing.xl)
                    .padding(.vertical, scrollBasicNavigation ? 0 : Spacing.xl)
                if !scrollBasicNavigation {
                    Spacer()
                    navigation.padding(Spacing.xl)
                }
            }
            .background(AppColors.lightGreenTint)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
    
    // In landscape the keyboard leaves too little space between two fixed bars.
    private var scrollBasicNavigation: Bool {
        verticalSizeClass == .compact && currentStep == .basicInfo
    }

    private var canContinue: Bool {
        switch currentStep {
        case .basicInfo: return userProfile.hasBasicInfo
        case .goals: return userProfile.canContinueGoals
        default: return true
        }
    }

    private var navigation: OnboardingNavigationView {
        OnboardingNavigationView(
            currentStep: $currentStep,
            onNext: nextStep,
            onPrevious: previousStep,
            onComplete: completeOnboarding,
            canProceed: canContinue
        )
    }

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .welcome:
            WelcomeStepView(useHealthKit: $useHealthKit, onSelection: {
                // Always confirm basic information before entering Goals.
                if useHealthKit {
                    // Go to HealthKit step
                    currentStep = .healthKit
                } else {
                    // Skip HealthKit step and go to Basic Info
                    currentStep = .basicInfo
                }
            })
        case .healthKit:
            HealthKitStepView(onImport: { data in
                guard currentStep == .healthKit else { return }
                userProfile.applyHealthImport(data)
                currentStep = .basicInfo
            })
        case .basicInfo:
            BasicInfoStepView(userProfile: $userProfile, reviewingHealthImport: useHealthKit,
                              scrollingNavigation: scrollBasicNavigation ? navigation : nil)
        case .goals:
            GoalsStepView(userProfile: $userProfile)
        case .dietaryPreferences:
            DietaryPreferencesStepView(userProfile: $userProfile)
        case .mealTiming:
            MealTimingStepView(userProfile: $userProfile)
        case .budget:
            BudgetStepView(userProfile: $userProfile)
        case .summary:
            SummaryStepView(userProfile: userProfile)
        }
    }
    
    private func nextStep() {
        // The Health Data step's footer is an explicit manual-entry path.
        guard canContinue else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            if let next = currentStep.next {
                currentStep = next
            }
        }
    }
    
    private func previousStep() {
        withAnimation(.easeInOut(duration: 0.3)) {
            switch currentStep {
            case .welcome:
                // Can't go back from welcome
                break
            case .healthKit:
                // Go back to welcome
                currentStep = .welcome
            case .basicInfo:
                // Return to the import choice or manual entry choice.
                currentStep = .welcome
            case .goals:
                currentStep = .basicInfo
            case .dietaryPreferences:
                currentStep = .goals
            case .mealTiming:
                currentStep = .dietaryPreferences
            case .budget:
                currentStep = .mealTiming
            case .summary:
                currentStep = .budget
            }
        }
    }
    
    private func completeOnboarding() {
        guard userProfile.hasBasicInfo else {
            currentStep = .basicInfo
            return
        }
        // Create user from profile
        let user = userProfile.createUser()
        appStateManager.user = user
        appStateManager.completeOnboarding()
    }
}

// MARK: - Onboarding Steps
enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case healthKit = 1
    case basicInfo = 2
    case goals = 3
    case dietaryPreferences = 4
    case mealTiming = 5
    case budget = 6
    case summary = 7
    
    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .healthKit: return "Health Data"
        case .basicInfo: return "Basic Info"
        case .goals: return "Goals"
        case .dietaryPreferences: return "Dietary Preferences"
        case .mealTiming: return "Meal Timing"
        case .budget: return "Budget"
        case .summary: return "Summary"
        }
    }
    
    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }
    
    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }
}

#Preview {
    OnboardingFlowView()
        .environmentObject(AppStateManager())
}
