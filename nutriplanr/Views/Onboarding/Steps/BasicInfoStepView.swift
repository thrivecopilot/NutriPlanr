import SwiftUI

struct BasicInfoStepView: View {
    @Binding var userProfile: UserProfile
    var reviewingHealthImport = false
    var scrollingNavigation: OnboardingNavigationView? = nil
    private enum MeasurementField: Hashable { case feet, inches, weight, age }
    @FocusState private var focusedField: MeasurementField?

    @State private var feetString = ""
    @State private var inchesString = ""
    @State private var weightString = ""
    @State private var ageString = ""

    private var genderSelection: Binding<Gender?> {
        Binding(
            get: { userProfile.hasGender ? userProfile.gender : nil },
            set: { userProfile.selectGender($0) }
        )
    }

    private var activitySelection: Binding<ActivityLevel?> {
        Binding(
            get: { userProfile.hasActivityLevel ? userProfile.activityLevel : nil },
            set: { userProfile.selectActivityLevel($0) }
        )
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xl) {
                if scrollingNavigation != nil {
                    OnboardingProgressView(currentStep: .basicInfo)
                }
                // Header
                VStack(spacing: Spacing.md) {
                    Text("Basic Information")
                        .font(AppTypography.headline())
                        .foregroundColor(AppColors.text)
                    
                    Text(reviewingHealthImport
                         ? "Review any details imported from Apple Health, enter missing information, and select your activity level."
                         : "Enter your information to provide personalized recommendations")
                        .font(AppTypography.body())
                        .foregroundColor(AppColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                
                // Form fields
                VStack(spacing: Spacing.lg) {
                    // Height
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("Height")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(AppColors.text)
                        
                        HStack(spacing: Spacing.sm) {
                            TextField("Feet", text: $feetString)
                                .focused($focusedField, equals: .feet)
                                .keyboardType(.numberPad)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .frame(maxWidth: .infinity)
                                .onChange(of: feetString) { newValue in
                                    updateHeight()
                                }
                            
                            Text("ft")
                                .font(AppTypography.body())
                                .foregroundColor(AppColors.textSecondary)
                            
                            TextField("Inches", text: $inchesString)
                                .focused($focusedField, equals: .inches)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .frame(maxWidth: .infinity)
                                .onChange(of: inchesString) { newValue in
                                    updateHeight()
                                }
                            
                            Text("in")
                                .font(AppTypography.body())
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }
                    
                    // Weight
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("Weight")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(AppColors.text)
                        
                        HStack {
                            TextField("Weight", text: $weightString)
                                .focused($focusedField, equals: .weight)
                                .keyboardType(.decimalPad)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .onChange(of: weightString) { newValue in
                                    let weight = Double(newValue) ?? 0
                                    userProfile.weight = UserProfile.isValidMeasurement(weight) ? weight : 0
                                }
                            
                            Text("lbs")
                                .font(AppTypography.body())
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }
                    
                    // Age
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("Age")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(AppColors.text)
                        
                        TextField("Age", text: $ageString)
                            .focused($focusedField, equals: .age)
                            .keyboardType(.numberPad)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .onChange(of: ageString) { newValue in
                                userProfile.age = Int(newValue).flatMap { $0 > 0 ? $0 : nil } ?? 0
                            }
                    }
                    
                    // Gender
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("Gender")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(AppColors.text)
                        
                        Picker("Gender", selection: genderSelection) {
                            Text("Select").tag(nil as Gender?)
                            ForEach(Gender.allCases, id: \.self) { gender in
                                Text(gender.displayName).tag(Optional(gender))
                            }
                        }
                        .pickerStyle(SegmentedPickerStyle())
                    }
                    
                    // Activity Level - Use MenuPickerStyle to avoid text cutoff
                    VStack(alignment: .leading, spacing: Spacing.sm) {
                        Text("Activity Level")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(AppColors.text)
                        
                        Menu {
                            Picker("Activity Level", selection: activitySelection) {
                                Text("Select").tag(nil as ActivityLevel?)
                                ForEach(ActivityLevel.allCases, id: \.self) { level in
                                    Text(level.displayName).tag(Optional(level))
                                }
                            }
                        } label: {
                            HStack {
                                Text(userProfile.hasActivityLevel ? userProfile.activityLevel.displayName : "Select activity level")
                                    .foregroundColor(AppColors.text)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .foregroundColor(AppColors.textSecondary)
                            }
                            .padding(Spacing.sm)
                            .background(AppColors.background)
                            .cornerRadius(CornerRadius.small)
                            .overlay(
                                RoundedRectangle(cornerRadius: CornerRadius.small)
                                    .stroke(AppColors.primary.opacity(0.3), lineWidth: 1)
                            )
                        }
                    }
                }
                
                // BMI calculation preview
                if userProfile.hasBasicInfo {
                    BMIPreviewView(userProfile: userProfile)
                }
                if let scrollingNavigation { scrollingNavigation }
            }
        }
        .toolbar {
            MeasurementKeyboardToolbar { focusedField = nil }
        }
        .onAppear {
            // Initialize with current values
            if UserProfile.isValidMeasurement(userProfile.height) {
                let feet = Int(userProfile.height / 12)
                let inches = userProfile.height.truncatingRemainder(dividingBy: 12)
                feetString = String(feet)
                inchesString = String(inches)
            }
            if UserProfile.isValidMeasurement(userProfile.weight) {
                weightString = String(userProfile.weight)
            }
            if userProfile.age > 0 {
                ageString = String(userProfile.age)
            }
        }
    }
    
    private func updateHeight() {
        guard let feet = Int(feetString), feet >= 0,
              let inches = Double(inchesString), inches.isFinite, inches >= 0, inches < 12 else {
            userProfile.height = 0
            return
        }
        let height = Double(feet) * 12 + inches
        userProfile.height = UserProfile.isValidMeasurement(height) ? height : 0
    }
}

// Number pads have no Return key. Let the user finish editing before scrolling to Next.
struct MeasurementKeyboardToolbar: ToolbarContent {
    let done: () -> Void
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done", action: done)
                .accessibilityIdentifier("onboarding.dismissNumberPad")
        }
    }
}

struct BMIPreviewView: View {
    let userProfile: UserProfile
    
    private var bmi: Double {
        let heightInMeters = userProfile.height * 0.0254 // Convert inches to meters
        let weightInKg = userProfile.weight * 0.453592 // Convert pounds to kg
        return weightInKg / (heightInMeters * heightInMeters)
    }
    
    private var bmiCategory: String {
        switch bmi {
        case ..<18.5: return "Underweight"
        case 18.5..<25: return "Normal weight"
        case 25..<30: return "Overweight"
        default: return "Obese"
        }
    }
    
    private var bmiColor: Color {
        switch bmi {
        case ..<18.5: return .orange
        case 18.5..<25: return .green
        case 25..<30: return .orange
        default: return .red
        }
    }
    
    private var heightDisplay: String {
        let feet = Int(userProfile.height / 12)
        let inches = Int(userProfile.height.truncatingRemainder(dividingBy: 12))
        return "\(feet)'\(inches)\""
    }
    
    private var weightDisplay: String {
        return "\(Int(userProfile.weight)) lbs"
    }
    
    var body: some View {
        VStack(spacing: Spacing.md) {
            Text("Your BMI")
                .font(AppTypography.body(.semibold))
                .foregroundColor(AppColors.text)
            
            HStack(spacing: Spacing.lg) {
                VStack {
                    Text(String(format: "%.1f", bmi))
                        .font(AppTypography.display())
                        .foregroundColor(bmiColor)
                    
                    Text(bmiCategory)
                        .font(AppTypography.caption())
                        .foregroundColor(AppColors.textSecondary)
                }
                
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Height: \(heightDisplay)")
                    Text("Weight: \(weightDisplay)")
                    Text("Age: \(userProfile.age) years")
                }
                .font(AppTypography.caption())
                .foregroundColor(AppColors.textSecondary)
            }
        }
        .padding(Spacing.lg)
        .background(AppColors.background)
        .cornerRadius(CornerRadius.medium)
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.medium)
                .stroke(AppColors.primary.opacity(0.2), lineWidth: 1)
        )
    }
}

#Preview {
    BasicInfoStepView(userProfile: .constant(UserProfile()))
}
