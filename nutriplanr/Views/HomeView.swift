import SwiftUI

enum PlannerRoute: Hashable { case groceries }

struct HomeView: View {
    @EnvironmentObject private var appStateManager: AppStateManager
    @State private var selectedTab = 0
    @State private var path: [PlannerRoute] = []
    // The store writes synchronously to defaults. Notify both tabs after generation or editing.
    @State private var revision = 0

    var body: some View {
        let catalog = try? WeeklyPlanStore.developmentCatalog()
        let state = savedPlan(catalog: catalog, revision: revision)
        TabView(selection: $selectedTab) {
            DashboardView(state: state, onMealPlan: {
                path = []
                selectedTab = 1
            }, onGroceries: {
                path = [.groceries]
                selectedTab = 1
            }, onProfile: { selectedTab = 2 })
                .tabItem { Label("Home", systemImage: "house") }.tag(0)
            NutritionView(path: $path, revision: $revision, state: state, catalog: catalog)
                .tabItem { Label("Plan", systemImage: "book") }.tag(1)
            if let profileID = appStateManager.user?.id {
                RecipeInboxView(profileID: profileID).id(profileID)
                    .tabItem { Label("Recipes", systemImage: "tray") }.tag(3)
            }
            ProfileView().tabItem { Label("Profile", systemImage: "person") }.tag(2)
        }
        .tint(PlannerStyle.accent)
        #if DEBUG
        // XCUITest may reset simulator appearance when launching. Only the
        // isolated synthetic preview fixture can request a capture override.
        .preferredColorScheme(previewScheme)
        #endif
    }

    #if DEBUG
    private var previewScheme: ColorScheme? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-weeklyPlanUITest") else { return nil }
        if args.contains("-plannerPreviewDark") { return .dark }
        if args.contains("-plannerPreviewLight") { return .light }
        return nil
    }
    #endif

    private func savedPlan(catalog: RecipeCatalog?, revision _: Int) -> WeeklyPlanStore.State {
        appStateManager.weeklyPlanStore.load(current: appStateManager.user,
            completed: appStateManager.isOnboardingComplete, catalog: catalog)
    }
}

private struct DashboardView: View {
    let state: WeeklyPlanStore.State
    let onMealPlan: () -> Void
    let onGroceries: () -> Void
    let onProfile: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Label("NutriPlanr", systemImage: "leaf")
                        .font(.headline).foregroundStyle(PlannerStyle.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your week.").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                            .modifier(PlannerPreviewTraitProbe(identifier: "homeTitle"))
                        Text("A simple plan for what to eat and prepare.").foregroundStyle(PlannerStyle.muted)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if case .ready = state {
                            Text("SAVED SAMPLE PLAN").font(.caption.bold()).foregroundStyle(PlannerStyle.muted)
                        }
                        Text("Your weekly plan").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(description).foregroundStyle(PlannerStyle.muted)
                        if case .ready(let saved) = state, let first = saved.week.days.first {
                            let week = saved.week
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 16) { weekFacts(week, first: first) }.fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading, spacing: 4) { weekFacts(week, first: first) }
                            }.font(.subheadline.weight(.semibold)).foregroundStyle(PlannerStyle.muted)
                        }
                        if case .profileRequired = state {
                            Button("Review profile", action: onProfile).buttonStyle(PlannerActionStyle())
                        } else if state != .catalogUnavailable {
                            Button(action: onMealPlan) {
                                HStack { Text(actionTitle); Spacer(minLength: 8); Image(systemName: "arrow.right").accessibilityHidden(true) }
                            }
                            .buttonStyle(PlannerActionStyle()).accessibilityIdentifier("dashboardMealPlan")
                        }
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading).plannerCard(PlannerStyle.hero)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Make it yours").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            if case .ready = state {
                                Button(action: onGroceries) {
                                    PlannerLinkRow(title: "Grocery list", detail: "Preparation amounts for your week", symbol: "cart")
                                }.accessibilityIdentifier("dashboardGroceries")
                                Divider()
                            }
                            Button(action: onProfile) {
                                PlannerLinkRow(title: "Profile & preferences", detail: "Goals, schedule and dietary choices", symbol: "person")
                            }.accessibilityIdentifier("dashboardProfile")
                        }.buttonStyle(.plain).plannerCard()
                    }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .foregroundStyle(PlannerStyle.ink).background(PlannerStyle.page)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder private func weekFacts(_ week: WeeklyPlanner.Week, first: WeeklyPlanner.Day) -> some View {
        Text("\(week.days.count) days")
        if week.days.allSatisfy({ $0.meals.count == first.meals.count }) {
            Text("\(first.meals.count) \(first.meals.count == 1 ? "meal" : "meals") per day")
        } else {
            Text("\(week.days.reduce(0) { $0 + $1.meals.count }) planned meals")
        }
    }

    private var description: String {
        switch state {
        case .ready: return "All your planned meals, in one place."
        case .catalogUnavailable: return "Meal planning is not available yet. A reviewed recipe catalog is needed."
        case .profileRequired: return "Review and save your profile before making a plan."
        case .empty: return "No saved week yet. Build a sample plan from your saved profile."
        case .changedPreferences: return "Your preferences changed. Review the plan before replacing your saved week."
        case .storageUnavailable: return "Your saved week could not be updated. Open Plan to retry."
        case .unreadable: return "The saved week could not be opened. Review your options in Plan."
        }
    }

    private var actionTitle: String {
        switch state {
        case .ready: return "Open weekly plan"
        case .empty: return "Plan your first week"
        default: return "Review weekly plan"
        }
    }
}

struct ProfileView: View {
    @State private var isEditing = false
    @EnvironmentObject var appStateManager: AppStateManager
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: Spacing.lg) {
                    if let user = appStateManager.user {
                        // Profile Header
                        VStack(spacing: Spacing.md) {
                            Circle()
                                .fill(AppColors.forestGreen.opacity(0.2))
                                .frame(width: 80, height: 80)
                                .overlay(
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 40))
                                        .foregroundColor(AppColors.forestGreen)
                                )
                            
                            Text("Your Profile")
                                .font(AppTypography.headline())
                                .foregroundColor(AppColors.text)
                        }
                        .padding(.top, Spacing.lg)
                        
                        Button("Edit profile") { isEditing = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("editProfile")

                        // Profile Details
                        VStack(spacing: Spacing.md) {
                            ProfileDetailRow(title: "Height", value: user.heightInFeetAndInches)
                            ProfileDetailRow(title: "Weight", value: user.weightInPounds)
                            ProfileDetailRow(title: "Age", value: "\(user.age) years")
                            ProfileDetailRow(title: "Gender", value: user.gender.displayName)
                            ProfileDetailRow(title: "Activity Level", value: user.activityLevel.displayName)
                            
                            if let targetWeight = user.targetWeightInPounds {
                                ProfileDetailRow(title: "Target Weight", value: targetWeight)
                            }
                            
                            ProfileDetailRow(title: "Weekly Budget", value: "$\(Int(user.weeklyBudget))")
                            
                            if user.healthKitData != nil {
                                ProfileDetailRow(title: "HealthKit", value: "Connected", isConnected: true)
                            }
                        }
                        .padding(Spacing.lg)
                        .background(AppColors.cardBackground)
                        .cornerRadius(CornerRadius.medium)
                        .shadow(color: AppShadows.small, radius: 2, x: 0, y: 1)
                        .padding(.horizontal, Spacing.lg)
                        
                        // Dietary Preferences
                        if !user.dietaryRestrictions.isEmpty {
                            VStack(alignment: .leading, spacing: Spacing.md) {
                                Text("Dietary Restrictions")
                                    .font(AppTypography.body(.semibold))
                                    .foregroundColor(AppColors.text)
                                
                                LazyVGrid(columns: [
                                    GridItem(.flexible()),
                                    GridItem(.flexible())
                                ], spacing: Spacing.sm) {
                                    ForEach(Array(user.dietaryRestrictions), id: \.self) { restriction in
                                        Text(restriction.displayName)
                                            .font(AppTypography.caption())
                                            .foregroundColor(AppColors.forestGreen)
                                            .padding(.horizontal, Spacing.sm)
                                            .padding(.vertical, Spacing.xs)
                                            .background(AppColors.forestGreen.opacity(0.1))
                                            .cornerRadius(CornerRadius.small)
                                    }
                                }
                            }
                            .padding(Spacing.lg)
                            .background(AppColors.cardBackground)
                            .cornerRadius(CornerRadius.medium)
                            .shadow(color: AppShadows.small, radius: 2, x: 0, y: 1)
                            .padding(.horizontal, Spacing.lg)
                        }
                    }
                    
                    Spacer(minLength: 100) // Space for tab bar
                }
            }
            .background(AppColors.lightGreenTint)
            .navigationBarHidden(true)
            .sheet(isPresented: $isEditing) {
                ProfileRevisionView(original: appStateManager.user)
            }
        }
    }
}

struct ProfileDetailRow: View {
    let title: String
    let value: String
    var isConnected: Bool = false
    
    var body: some View {
        HStack {
            Text(title)
                .font(AppTypography.body())
                .foregroundColor(AppColors.text)
            
            Spacer()
            
            Text(value)
                .font(AppTypography.body())
                .foregroundColor(isConnected ? .green : AppColors.textSecondary)
        }
    }
}

#Preview {
    HomeView()
        .environmentObject(AppStateManager())
}
