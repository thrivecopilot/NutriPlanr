import SwiftUI

struct ProfileRecoveryView: View {
    @EnvironmentObject private var state: AppStateManager
    @State private var editing = false

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Label("Repair your profile", systemImage: "person.crop.circle.badge.exclamationmark")
                .font(AppTypography.headline())
                .accessibilityAddTraits(.isHeader)
            Text("Your saved profile is missing or could not be used. Review your details to return to the app. Nothing changes until you save.")
            Button("Review profile") { editing = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("repairProfile")
        }
        .padding(Spacing.xl)
        .sheet(isPresented: $editing) { ProfileRevisionView(original: state.user) }
    }
}

struct ProfileRevisionView: View {
    @EnvironmentObject private var state: AppStateManager
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProfileRevision
    @State private var showError = false
    private let original: User?

    init(original: User?) {
        self.original = original
        _draft = State(initialValue: ProfileRevision(original))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Your details") {
                    field("Height (in)", text: $draft.height, id: "profileHeight")
                    field("Weight (lb)", text: $draft.weight, id: "profileWeight")
                    field("Age (years)", text: $draft.age, id: "profileAge", keyboard: .numberPad)
                    choice("Gender", $draft.gender, Gender.allCases, \.displayName)
                    choice("Activity", $draft.activity, ActivityLevel.allCases, \.displayName)
                }
                Section("Goals and budget") {
                    choice("Goal", $draft.goal, PrimaryGoal.allCases, \.displayName)
                    choice("Goal intensity", $draft.intensity, GoalIntensity.allCases, \.displayName)
                    field("Target weight (lb, optional)", text: $draft.targetWeight, id: "profileTarget")
                    field("Weekly budget ($)", text: $draft.budget, id: "profileBudget")
                }
                Section("Meal preferences") {
                    NavigationLink("Dietary restrictions") {
                        List(DietaryRestriction.allCases, id: \.self) { value in
                            Toggle(value.displayName, isOn: Binding(
                                get: { draft.restrictions.contains(value) },
                                set: { enabled in
                                    if enabled { draft.restrictions.insert(value) }
                                    else { draft.restrictions.remove(value) }
                                }))
                                .accessibilityIdentifier("restriction-" + value.rawValue)
                        }
                        .navigationTitle("Dietary restrictions")
                    }
                    Text(draft.restrictions.isEmpty ? "No restrictions selected" :
                            draft.restrictions.map(\.displayName).sorted().joined(separator: ", "))
                        .font(.footnote)
                    if draft.timing.preset == .omad {
                        Picker("Single meal", selection: Binding(
                            get: { draft.timing.enabledSlots.first },
                            set: { if let slot = $0 { draft.timing.selectSingleSlot(slot) } }
                        )) {
                            ForEach(MealTiming.Slot.allCases, id: \.self) { slot in
                                Text(slot.rawValue.capitalized).tag(Optional(slot))
                            }
                        }
                    } else {
                        ForEach(MealTiming.Slot.allCases, id: \.self) { slot in
                            Toggle(slot.rawValue.capitalized, isOn: Binding(
                                get: { draft.timing.isIncluded(slot) },
                                set: { draft.timing.setIncluded(slot, $0) }))
                                .accessibilityIdentifier("include-" + slot.rawValue)
                        }
                    }
                }
                Text("Enter positive measurements and age, select each profile choice and at least one meal, and enter a nonnegative budget. The target weight is optional. Saving a changed planner input hides your previous week until you generate again.")
                    .font(.footnote)
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(original == nil ? "Repair profile" : "Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if state.saveRevision(draft) { dismiss() }
                        else { showError = true }
                    }
                    .accessibilityIdentifier("saveProfile")
                    .disabled(draft.validated(updating: original) == nil)
                }
            }
            .alert("Profile could not be saved", isPresented: $showError) {
                Button("Close editor", role: .cancel) { dismiss() }
            } message: { Text("Close the editor, reopen it, and review the current details.") }
        }
    }

    private func field(_ label: String, text: Binding<String>, id: String,
                       keyboard: UIKeyboardType = .decimalPad) -> some View {
        LabeledContent {
            TextField(label, text: text, prompt: Text(id == "profileTarget" ? "Optional" : "Required"))
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label)
                .accessibilityIdentifier(id)
        } label: { Text(label) }
    }

    private func choice<T: Hashable>(_ label: String, _ selected: Binding<T?>,
                                     _ values: [T], _ name: KeyPath<T, String>) -> some View {
        Picker(label, selection: selected) {
            Text("Select").tag(nil as T?)
            ForEach(values, id: \.self) { value in
                Text(value[keyPath: name]).tag(Optional(value))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("profile-" + label)
    }
}
