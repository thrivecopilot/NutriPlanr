import SwiftUI

/// Local only. The system share sheet is reachable only after showing the exact text.
struct ShoppingReviewView: View {
    @State private var draft: ShoppingDraft
    private struct Preview: Identifiable {
        let id = UUID()
        let list: ShoppingDraft.Reviewed
    }
    @State private var snapshot: Preview?
    @State private var failure: String?
    @FocusState private var editing: Bool

    #if DEBUG
    init(rows: [WeeklyGroceryList.Row]) {
        _draft = State(initialValue: ShoppingDraft(rows: rows))
    }
    #endif

    init(recipe: InstagramDraft) {
        _draft = State(initialValue: ShoppingDraft(recipe: recipe))
    }

    var body: some View {
        Form {
            Section {
                if draft.origin == .recipe {
                    Text("Choose what you need from the saved recipe. Review the original lines and confirm shopping names and purchase forms. Servings and yields are not known, so no scaling or purchase amounts are inferred.")
                    if draft.exceedsRecipeLimit {
                        Text("This recipe has more than 100 ingredient lines. Return to the draft and reduce the lines before reviewing.").foregroundStyle(.secondary)
                    } else if draft.candidates.isEmpty {
                        Text("No ingredient lines saved. Add an item below, or return to the draft and enter the ingredients.").foregroundStyle(.secondary)
                    }
                } else {
                    Text("Choose the items you need. Skip anything in your pantry. Recipe weights below are for preparation, not amounts to buy.")
                }
            }
            ForEach($draft.candidates) { $row in
                Section {
                    Button {
                        row.selected.toggle()
                    } label: {
                        HStack {
                            Image(systemName: row.selected ? "checkmark.circle.fill" : "circle")
                            Text(row.localTitle)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Include \(row.localTitle)")
                    .accessibilityAddTraits(row.selected ? .isSelected : [])
                    if let detail = row.localDetail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                    if let note = row.localNote { Text(note).font(.subheadline) }
                    if row.selected {
                        if draft.origin == .recipe {
                            Text(row.shoppingName.isEmpty ? "Enter a shopping name and purchase form." : "Confirm the shopping name and purchase form.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        TextField("Shopping name", text: $row.shoppingName).focused($editing)
                        TextField("Purchase count (optional)", text: $row.countText)
                            .keyboardType(.numberPad).focused($editing)
                        Picker("Purchase unit", selection: $row.unit) {
                            if draft.origin == .recipe { Text("Choose unit").tag(nil as ShoppingDraft.CountUnit?) }
                            Text("Each").tag(ShoppingDraft.CountUnit.each as ShoppingDraft.CountUnit?)
                            Text("Package").tag(ShoppingDraft.CountUnit.package as ShoppingDraft.CountUnit?)
                        }
                        .accessibilityIdentifier("shoppingPurchaseUnit")
                    }
                }
            }
            if draft.origin == .recipe {
                Section {
                    Button("Add shopping item") { draft.addItem() }
                        .disabled(!draft.canAddItem)
                        .accessibilityIdentifier("addRecipeShoppingItem")
                }
            }
            Section {
                Button("Preview shopping list") {
                    editing = false
                    do { snapshot = Preview(list: try draft.reviewed()) }
                    catch { failure = error.localizedDescription }
                }
                .disabled(!draft.candidates.contains(where: { $0.selected }))
                .accessibilityIdentifier("previewShoppingDraft")
            } footer: {
                Text("Nothing is sent to a store. Blank purchase counts stay unspecified. Confirm all amounts before buying.")
            }
        }
        .navigationTitle("Review shopping list")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { editing = false } }
        }
        .alert("Check shopping items", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .sheet(item: $snapshot) { preview in
            NavigationStack {
                    List {
                        Section("What you will share") { Text(preview.list.text).accessibilityIdentifier("shoppingShareContents") }
                        if preview.list.items.contains(where: { $0.amount == nil }) {
                            Text("Some purchase amounts are not set. This list can be shared as text, but cannot be sent to a shopping provider.").font(.footnote).foregroundStyle(.secondary)
                        }
                        #if DEBUG
                        Section("Retailer preview") {
                            NavigationLink {
                                KrogerDemoReviewView(list: preview.list)
                            } label: {
                                Label("Kroger / Ralphs (offline demo)", systemImage: "cart")
                            }
                            .accessibilityIdentifier("krogerDemo")
                            Text("Instacart connection not configured.").font(.caption).foregroundStyle(.secondary)
                        }
                        #endif
                        Section {
                            ShareLink(item: preview.list.text) { Label("Share selected list", systemImage: "square.and.arrow.up") }
                                .accessibilityIdentifier("shareReviewedShoppingList")
                        } footer: {
                            Text("Choose a destination in the next step. No retailer cart is created and no order is placed.")
                        }
                    }
                    .navigationTitle("Shopping preview")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Edit") { snapshot = nil } } }
            }
        }
    }
}
