import SwiftUI

struct OnboardingNavigationView: View {
    @Binding var currentStep: OnboardingStep
    let onNext: () -> Void
    let onPrevious: () -> Void
    let onComplete: () -> Void
    var canProceed = true
    
    var body: some View {
        VStack(spacing: Spacing.lg) {
            // Navigation buttons
            HStack(spacing: Spacing.md) {
                // Previous button (hidden on first steps)
                if shouldShowPreviousButton {
                    Button(action: onPrevious) {
                        HStack(spacing: Spacing.sm) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .medium))
                            Text("Back")
                                .font(AppTypography.body(.medium))
                        }
                        .foregroundColor(AppColors.textSecondary)
                        .padding(.horizontal, Spacing.lg)
                        .padding(.vertical, Spacing.md)
                        .background(AppColors.background)
                        .cornerRadius(CornerRadius.medium)
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.medium)
                                .stroke(AppColors.textSecondary.opacity(0.3), lineWidth: 1)
                        )
                    }
                }
                
                Spacer()
                
                // Welcome already has two explicit path-selection buttons.
                if currentStep != .welcome {
                    Button(action: {
                        if currentStep == .summary {
                            onComplete()
                        } else {
                            onNext()
                        }
                    }) {
                        HStack(spacing: Spacing.sm) {
                            Text(currentStep == .summary ? "Get Started" : (currentStep == .healthKit ? "Enter manually" : "Next"))
                                .font(AppTypography.body(.semibold))
                        
                            if currentStep != .summary {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 16, weight: .medium))
                            }
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, Spacing.lg)
                        .padding(.vertical, Spacing.md)
                            .background(AppColors.forestGreen)
                        .cornerRadius(CornerRadius.medium)
                    }
                    .accessibilityIdentifier("onboarding.next")
                    .disabled(!canProceed)
                    .opacity(canProceed ? 1.0 : 0.6)
                }
            }
        }
        .padding(.horizontal, Spacing.lg)
        .padding(.bottom, Spacing.xl)
    }
    
    private var shouldShowPreviousButton: Bool {
        switch currentStep {
        case .welcome:
            return false
        default:
            return true
        }
    }
}

#Preview {
    OnboardingNavigationView(
        currentStep: .constant(.goals),
        onNext: {},
        onPrevious: {},
        onComplete: {}
    )
}