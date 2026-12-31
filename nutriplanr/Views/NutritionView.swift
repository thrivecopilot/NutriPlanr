import SwiftUI

struct NutritionView: View {
    @EnvironmentObject private var appStateManager: AppStateManager
    @State private var errorMessage: String?
    @State private var showingConfirmation = false
    @State private var revision = 0
    #if DEBUG
    @State private var editing: MealEditContext?
    #endif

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
            #if DEBUG
            .sheet(item: $editing, onDismiss: { revision += 1 }) { draft in
                if let catalog, let profile = appStateManager.user, profile.id == draft.snapshot.owner,
                   profile.dietaryRestrictions == draft.snapshot.restrictions,
                   case let .ready(saved) = state, saved == draft.snapshot.week {
                    MealEditSheet(draft: draft, recipes: WeeklyPlanner.eligibleRecipes(
                        in: catalog, restrictions: profile.dietaryRestrictions).filter { $0.calories > 0 }) { recipeID, portions in
                        try store.editAndSave(expected: draft.snapshot, day: draft.day,
                                              meal: .init(slot: draft.meal.slot, recipeID: recipeID, portions: portions),
                                              current: appStateManager.user, completed: appStateManager.isOnboardingComplete,
                                              catalog: catalog)
                        editing = nil
                    }
                } else {
                    VStack(spacing: Spacing.md) {
                        Text("The saved week or profile changed. Reopen the meal to edit it.")
                        Button("Close") { editing = nil }
                    }
                    .padding()
                }
            }
            #endif
            .alert("Review saved profile", isPresented: $showingConfirmation) {
                Button("Generate sample week") { generate() }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let profile = store.confirmedSavedProfile(current: current, completed: completed) {
                    Text("Age: \(profile.age). Height: \(profile.height.formatted()) in. Weight: \(profile.weight.formatted()) lb. Activity: \(profile.activityLevel.displayName). Goal: \(profile.primaryGoal.displayName). Restrictions: \(profile.dietaryRestrictions.isEmpty ? "None selected" : profile.dietaryRestrictions.map(\.displayName).sorted().joined(separator: ", ")). Included meals: \(MealTiming.Slot.allCases.filter(profile.mealTiming.isIncluded).map { $0.rawValue.capitalized }.joined(separator: ", ")). Generating replaces any saved week, including your meal edits. Sample data is not dietary advice.")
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
                            .accessibilityIdentifier("meal-\(day.number)-\(meal.slot.rawValue)")
                            #if DEBUG
                            if let profile = appStateManager.user {
                                Button("Edit meal") {
                                    editing = MealEditContext(snapshot: .init(profile: profile, week: week), day: day.number, meal: meal)
                                }
                                .accessibilityLabel("Edit day \(day.number) \(meal.slot.rawValue), \(recipe.name)")
                                .accessibilityIdentifier("editMeal-\(day.number)-\(meal.slot.rawValue)")
                            }
                            #endif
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

#if DEBUG
private struct MealEditContext: Identifiable {
    let id = UUID()
    let snapshot: WeeklyPlanStore.EditSnapshot
    let day: Int
    let meal: WeeklyPlanner.Meal
}

private struct MealEditSheet: View {
    let draft: MealEditContext
    let recipes: [Recipe]
    let save: (UUID, Double) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var recipeID: UUID
    @State private var portions: Double
    @State private var error: String?

    init(draft: MealEditContext, recipes: [Recipe], save: @escaping (UUID, Double) throws -> Void) {
        self.draft = draft
        self.recipes = recipes
        self.save = save
        _recipeID = State(initialValue: draft.meal.recipeID)
        _portions = State(initialValue: draft.meal.portions)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Recipe") {
                    if recipes.count == 1, let only = recipes.first {
                        Text(only.name)
                        Text("No eligible replacement matches all your restrictions. You can still change servings.")
                            .font(AppTypography.caption())
                            .accessibilityIdentifier("noMealReplacement")
                    } else {
                        Picker("Recipe", selection: $recipeID) {
                            ForEach(recipes, id: \.id) { recipe in Text(recipe.name).tag(recipe.id) }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("mealRecipe")
                    }
                }
                Section("Servings") {
                    Picker("Servings", selection: $portions) {
                        ForEach(WeeklyPlanner.servingCounts.sorted(), id: \.self) { count in
                            Text(count.formatted()).tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("mealServings")
                }
                if let error { Text(error).foregroundColor(.red) }
            }
            .navigationTitle("Day \(draft.day): \(draft.meal.slot.rawValue.capitalized)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do { try save(recipeID, portions) } catch { self.error = error.localizedDescription }
                    }
                    .disabled(recipeID == draft.meal.recipeID && portions == draft.meal.portions)
                }
            }
        }
    }
}
#endif
