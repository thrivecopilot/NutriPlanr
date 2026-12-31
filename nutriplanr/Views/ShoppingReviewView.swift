#if DEBUG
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

    init(rows: [WeeklyGroceryList.Row]) {
        _draft = State(initialValue: ShoppingDraft(rows: rows))
    }

    var body: some View {
        Form {
            Section {
                Text("Choose the items you need. Skip anything in your pantry. Recipe weights below are for preparation, not amounts to buy.")
            }
            ForEach($draft.candidates) { $row in
                Section {
                    Button {
                        row.selected.toggle()
                    } label: {
                        HStack {
                            Image(systemName: row.selected ? "checkmark.circle.fill" : "circle")
                            Text(row.source.name)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Include \(row.source.name)")
                    .accessibilityAddTraits(row.selected ? .isSelected : [])
                    Text("Recipe uses \(row.source.recipeGrams.formatted()) g · \(row.source.preparationState ?? "Preparation not specified")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let note = row.source.note { Text(note).font(.subheadline) }
                    if row.selected {
                        TextField("Shopping name", text: $row.shoppingName).focused($editing)
                        TextField("Purchase count (optional)", text: $row.countText)
                            .keyboardType(.numberPad).focused($editing)
                        Picker("Purchase unit", selection: $row.unit) {
                            Text("Each").tag(ShoppingDraft.CountUnit.each)
                            Text("Package").tag(ShoppingDraft.CountUnit.package)
                        }
                    }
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
                Text("Nothing is sent to a store. Blank purchase counts stay unspecified.")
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
#endif
