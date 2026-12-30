import SwiftUI

struct NutritionView: View {
    @EnvironmentObject private var appStateManager: AppStateManager
    @State private var errorMessage: String?
    @State private var showingConfirmation = false
    @State private var revision = 0

    var body: some View {
        let store = appStateManager.weeklyPlanStore
        let catalog = try? WeeklyPlanStore.developmentCatalog()
        let current = appStateManager.user
        let completed = appStateManager.isOnboardingComplete
        let state = store.load(current: current, completed: completed, catalog: catalog)
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    Text("Weekly Meal Plan")
                        .font(AppTypography.headline())
                        .accessibilityAddTraits(.isHeader)
                    #if DEBUG
                    Text("Development preview: sample recipes and nutrition values are synthetic, not nutrition advice.")
                        .font(AppTypography.body())
                        .foregroundColor(AppColors.textSecondary)
                    #endif
                    switch state {
                    case .catalogUnavailable:
                        message("Recipe catalog unavailable", "A reviewed recipe catalog is not available yet.")
                    case .profileRequired:
                        message("Profile required", "Complete and save your profile before generating a week.")
                    case .empty:
                        message("No saved week", "Generate a sample week using your saved profile.")
                        generateButton
                    case .changedPreferences:
                        message("Saved week needs review", "Your planner inputs or recipe data changed. The previous week is kept but hidden. Generate again to replace it.")
                        generateButton
                    case .unreadable:
                        message("Saved week could not be opened", "Generate again to replace it, if your profile and catalog are available.")
                        generateButton
                    case .ready(let week):
                        if let catalog {
                            weekContent(week, catalog: catalog)
                        }
                        generateButton
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .accessibilityIdentifier("weeklyPlanError")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.lg)
                .id(revision)
            }
            .background(AppColors.lightGreenTint)
            .navigationBarHidden(true)
            .alert("Review saved profile", isPresented: $showingConfirmation) {
                Button("Generate sample week") { generate() }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let profile = store.confirmedSavedProfile(current: current, completed: completed) {
                    Text("Age: \(profile.age). Height: \(profile.height.formatted()) in. Weight: \(profile.weight.formatted()) lb. Activity: \(profile.activityLevel.displayName). Goal: \(profile.primaryGoal.displayName). Restrictions: \(profile.dietaryRestrictions.isEmpty ? "None selected" : profile.dietaryRestrictions.map(\.displayName).sorted().joined(separator: ", ")). Included meals: \(MealTiming.Slot.allCases.filter(profile.mealTiming.isIncluded).map { $0.rawValue.capitalized }.joined(separator: ", ")). Confirm these details before generating. Sample data is not dietary advice.")
                } else {
                    Text("Complete and save your profile first.")
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var generateButton: some View {
        Button {
            showingConfirmation = true
        } label: {
            Label("Generate sample week", systemImage: "fork.knife")
                .font(AppTypography.body(.semibold))
                .padding(Spacing.md)
                .frame(maxWidth: .infinity)
                .foregroundColor(.white)
                .background(AppColors.forestGreen)
                .cornerRadius(CornerRadius.medium)
        }
        .accessibilityIdentifier("weeklyPlanGenerate")
    }

    private func generate() {
        do {
            try appStateManager.weeklyPlanStore.generateAndSave(
                current: appStateManager.user, completed: appStateManager.isOnboardingComplete,
                catalog: WeeklyPlanStore.developmentCatalog())
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        revision += 1
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(title).font(AppTypography.body(.semibold))
            Text(detail).font(AppTypography.body()).foregroundColor(AppColors.textSecondary)
        }
    }

    private func weekContent(_ week: WeeklyPlanner.Week, catalog: RecipeCatalog) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Text("Saved seven-day sample")
                .font(AppTypography.body(.semibold))
                .accessibilityIdentifier("weeklyPlanSaved")
            Text("Daily calorie target: \(week.targets.calories.formatted(.number.precision(.fractionLength(0)))) kcal")
                .font(AppTypography.body())
            Text("Macro totals are shown, but macro targets, grocery budget, cuisine preferences and fasting schedule are not evaluated in this preview.")
                .font(AppTypography.caption())
                .foregroundColor(AppColors.textSecondary)
            #if DEBUG
            NavigationLink(destination: GroceryListView(week: week, catalog: catalog)) {
                Label("View grocery list", systemImage: "cart")
            }
            .accessibilityIdentifier("weeklyGroceryList")
            #endif
            ForEach(week.days, id: \.number) { day in
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text("Day \(day.number)")
                        .font(AppTypography.body(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("weeklyPlanDay\(day.number)")
                    ForEach(day.meals, id: \.slot) { meal in
                        if let recipe = catalog.recipes.first(where: { $0.id == meal.recipeID }) {
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text(meal.slot.rawValue.capitalized).font(AppTypography.caption(.semibold))
                                Text(recipe.name).font(AppTypography.body())
                                Text("\(meal.portions.formatted()) serving(s)")
                                    .font(AppTypography.caption())
                                    .foregroundColor(AppColors.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Text("Total: \(day.totals.calories.formatted(.number.precision(.fractionLength(0...1)))) kcal")
                        .font(AppTypography.body(.semibold))
                    Text("Protein \(day.totals.protein.formatted(.number.precision(.fractionLength(0...1)))) g · Carbs \(day.totals.carbohydrates.formatted(.number.precision(.fractionLength(0...1)))) g · Fat \(day.totals.fat.formatted(.number.precision(.fractionLength(0...1)))) g")
                        .font(AppTypography.caption())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.md)
                .background(AppColors.cardBackground)
                .cornerRadius(CornerRadius.medium)
            }
        }
    }
}
