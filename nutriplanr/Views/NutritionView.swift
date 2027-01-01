import SwiftUI

struct NutritionView: View {
    @EnvironmentObject private var appStateManager: AppStateManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var errorMessage: String?
    @State private var showingConfirmation = false
    @Binding var path: [PlannerRoute]
    @Binding var revision: Int
    let state: WeeklyPlanStore.State
    let catalog: RecipeCatalog?
    @State private var dayNumber = 1
    #if DEBUG
    @State private var editing: MealEditContext?
    #endif

    init(path: Binding<[PlannerRoute]>, revision: Binding<Int>, state: WeeklyPlanStore.State, catalog: RecipeCatalog?) {
        self._path = path
        self._revision = revision
        self.state = state
        self.catalog = catalog
    }

    var body: some View {
        let store = appStateManager.weeklyPlanStore
        let current = appStateManager.user
        let completed = appStateManager.isOnboardingComplete
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    ViewThatFits(in: .horizontal) {
                        HStack { planTitle; Spacer(minLength: 12); groceryLink }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { planTitle; groceryLink }
                    }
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
                    case .storageUnavailable:
                        message("Could not update saved week", "Your original week is kept. Try opening it again.")
                        Button("Try again") { revision += 1 }
                    case .ready(let saved):
                        if let catalog {
                            weekContent(saved, catalog: catalog)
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
                .padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
            }
            .foregroundStyle(PlannerStyle.ink).background(PlannerStyle.page)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PlannerRoute.self) { _ in
                #if DEBUG
                if case .ready(let saved) = state, let catalog {
                    GroceryListView(week: saved.week, catalog: catalog)
                } else {
                    Text("The grocery list requires a current saved week.").padding()
                }
                #else
                Text("A reviewed recipe catalog is not available yet.").padding()
                #endif
            }
            #if DEBUG
            .sheet(item: $editing, onDismiss: { revision += 1 }) { draft in
                if let catalog, let profile = appStateManager.user, profile.id == draft.snapshot.owner,
                   profile.dietaryRestrictions == draft.snapshot.restrictions,
                   case let .ready(saved) = state, saved.week == draft.snapshot.week, saved.generation == draft.snapshot.generation {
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
                    Text("Age: \(profile.age). Height: \(profile.height.formatted()) in. Weight: \(profile.weight.formatted()) lb. Activity: \(profile.activityLevel.displayName). Goal: \(profile.primaryGoal.displayName). Restrictions: \(profile.dietaryRestrictions.isEmpty ? "None selected" : profile.dietaryRestrictions.map(\.displayName).sorted().joined(separator: ", ")). Included meals: \(MealTiming.Slot.allCases.filter(profile.mealTiming.isIncluded).map { $0.rawValue.capitalized }.joined(separator: ", ")). Generating replaces any saved week, including your meal edits and confirmations. Sample data is not dietary advice.")
                } else {
                    Text("Complete and save your profile first.")
                }
            }
        }
    }

    private var planTitle: some View {
        Text("Weekly plan").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            .modifier(PlannerPreviewTraitProbe(identifier: "plannerTitle"))
    }

    @ViewBuilder private var groceryLink: some View {
        #if DEBUG
        if case .ready = state {
            NavigationLink(value: PlannerRoute.groceries) {
                Label("Groceries", systemImage: "cart").font(.subheadline.bold())
                    .padding(.horizontal, 12).frame(minHeight: 44).plannerCard()
            }.accessibilityLabel("Weekly grocery list").accessibilityIdentifier("weeklyGroceryList")
        }
        #endif
    }

    private var generateButton: some View {
        Button {
            showingConfirmation = true
        } label: {
            Label("Generate sample week", systemImage: "fork.knife")
        }
        .buttonStyle(PlannerActionStyle())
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
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(detail).foregroundStyle(PlannerStyle.muted)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).plannerCard()
    }

    private func weekContent(_ saved: WeeklyPlanStore.Snapshot, catalog: RecipeCatalog) -> some View {
        let week = saved.week
        return VStack(alignment: .leading, spacing: 16) {
            Text("Your saved seven-day sample").font(.subheadline).foregroundStyle(PlannerStyle.muted)
                .accessibilityIdentifier("weeklyPlanSaved")
            Text("Self-reported: \(saved.marks.count) of \(saved.plannedCount) planned meals confirmed")
                .font(.subheadline.bold()).accessibilityIdentifier("weeklyConfirmationCount")
            Text("Unconfirmed meals are unknown. Nutrition totals show the plan, not what you ate.")
                .font(.footnote).foregroundStyle(PlannerStyle.muted)
            daySelector(week.days)
            if let day = week.days.first(where: { $0.number == dayNumber }) {
                dayTotals(day)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Meals").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(day.meals, id: \.slot) { meal in
                            if let recipe = catalog.recipes.first(where: { $0.id == meal.recipeID }) {
                                if meal.slot != day.meals.first?.slot { Divider() }
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(meal.slot.rawValue.capitalized).font(.caption.bold())
                                            .foregroundStyle(PlannerStyle.muted)
                                        Text(recipe.name).font(.headline)
                                        Text("\(meal.portions.formatted()) \(meal.portions == 1 ? "serving" : "servings") · \((meal.portions * recipe.calories).formatted(.number.precision(.fractionLength(0...1)))) kcal")
                                            .font(.subheadline).foregroundStyle(PlannerStyle.muted)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("meal-\(day.number)-\(meal.slot.rawValue)")
                                    #if DEBUG
                                    if appStateManager.user != nil {
                                        Button {
                                            editing = MealEditContext(snapshot: saved,
                                                                       day: day.number, meal: meal)
                                        } label: {
                                            Image(systemName: "pencil").font(.body.weight(.semibold)).foregroundStyle(PlannerStyle.accent)
                                                .frame(minWidth: 44, minHeight: 44)
                                        }
                                        .accessibilityLabel("Edit day \(day.number) \(meal.slot.rawValue), \(recipe.name)")
                                        .accessibilityIdentifier("editMeal-\(day.number)-\(meal.slot.rawValue)")
                                    }
                                    #endif
                                }.padding(.horizontal, 14).padding(.vertical, 8)
                                #if DEBUG
                                confirmationButton(saved, day: day.number, meal: meal, catalog: catalog)
                                #endif
                            }
                        }
                    }.plannerCard()
                }
            }
            Text("Sample recipes and nutrition values are synthetic, not nutrition advice. Macro targets, budget, cuisines and fasting times are not evaluated.")
                .font(.footnote).foregroundStyle(PlannerStyle.muted)
        }
    }

    #if DEBUG
    private func confirmationButton(_ saved: WeeklyPlanStore.Snapshot, day: Int,
                                    meal: WeeklyPlanner.Meal, catalog: RecipeCatalog) -> some View {
        let isConfirmed = saved.marks.contains(.init(day: day, meal: meal))
        return Button {
            do {
                try appStateManager.weeklyPlanStore.setConfirmation(!isConfirmed, expected: saved,
                    day: day, meal: meal, current: appStateManager.user,
                    completed: appStateManager.isOnboardingComplete, catalog: catalog)
                errorMessage = nil
            } catch { errorMessage = error.localizedDescription }
            revision += 1
        } label: {
            Label(isConfirmed ? "Undo confirmation" : "Confirm I followed this meal",
                  systemImage: isConfirmed ? "checkmark.circle.fill" : "circle")
                .font(.subheadline).frame(minHeight: 44)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14)
        .accessibilityLabel("\(isConfirmed ? "Undo confirmation for" : "Confirm") day \(day) \(meal.slot.rawValue)")
        .accessibilityIdentifier("confirmMeal-\(day)-\(meal.slot.rawValue)")
    }
    #endif

    // Keep the same single-row appearance when it fits. At narrow widths or
    // accessibility text sizes, wrap into the existing vertical scroll instead
    // of requiring an off-screen horizontal target.
    private func daySelector(_ days: [WeeklyPlanner.Day]) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                dayGrid(days)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(days, id: \.number) { day in dayButton(day.number) }
                    }.fixedSize(horizontal: true, vertical: false)
                    dayGrid(days)
                }
            }
        }
    }

    private func dayGrid(_ days: [WeeklyPlanner.Day]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 110 : 60),
                                    spacing: 6)], spacing: 6) {
            ForEach(days, id: \.number) { day in dayButton(day.number).frame(maxWidth: .infinity) }
        }
    }

    private func dayButton(_ number: Int) -> some View {
        let selected = number == dayNumber
        return Button {
            dayNumber = number
        } label: {
            VStack(spacing: 2) {
                Text("Day").font(.caption2)
                Text(number.formatted()).font(.headline)
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(selected ? PlannerStyle.onAccent : PlannerStyle.ink)
            .background(selected ? PlannerStyle.accent : PlannerStyle.panel,
                        in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Day \(number)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("chooseDay\(number)")
    }

    private func dayTotals(_ day: WeeklyPlanner.Day) -> some View {
        let amount: (Double) -> String = { $0.formatted(.number.precision(.fractionLength(0...1))) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Day \(day.number) · Planned total").font(.headline)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("weeklyPlanDay\(day.number)")
            Text("\(amount(day.totals.calories)) kcal").font(.largeTitle.bold())
                .accessibilityIdentifier("plannedEnergy")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { macros(day.totals) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) { macros(day.totals) }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).plannerCard(PlannerStyle.hero)
    }

    @ViewBuilder private func macros(_ totals: WeeklyPlanner.Nutrition) -> some View {
        macro("Protein", totals.protein)
        macro("Carbs", totals.carbohydrates)
        macro("Fat", totals.fat)
    }

    private func macro(_ title: String, _ grams: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(PlannerStyle.muted)
            Text("\(grams.formatted(.number.precision(.fractionLength(0...1)))) g").font(.subheadline.bold())
        }.accessibilityElement(children: .combine)
    }
}

#if DEBUG
private struct MealEditContext: Identifiable {
    let id = UUID()
    let snapshot: WeeklyPlanStore.Snapshot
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
