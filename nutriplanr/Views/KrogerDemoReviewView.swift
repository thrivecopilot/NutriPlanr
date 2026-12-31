#if DEBUG
import SwiftUI

struct KrogerDemoReviewView: View {
    @State private var review: KrogerDemoReview
    @State private var confirm = false
    @FocusState private var editing: Bool
    init(list: ShoppingDraft.Reviewed) {
        _review = State(initialValue: KrogerDemoReview(reviewed: list))
    }

    var body: some View {
        Form {
            Section {
                Text("Offline demo only. Stores, products and availability below are invented test fixtures, not real Ralphs inventory or prices. Nothing leaves this device or changes a cart.")
            }
            Section("Choose demo store") {
                Picker("Store", selection: Binding(get: { review.store }, set: { review.chooseStore($0) })) {
                    Text("Choose store").tag(nil as KrogerDemoReview.Store?)
                    ForEach(KrogerDemoReview.Store.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                .accessibilityIdentifier("krogerDemoStore")
                .disabled(review.submitted)
            }
            if review.store != nil && !review.submitted {
                ForEach($review.rows) { $row in
                    Section {
                        Text(row.requested.name).font(.headline)
                        if let amount = row.requested.amount {
                            Text("Requested: \(amount.quantity) \(amount.unit.rawValue). Confirm the product pack count separately.")
                        } else {
                            Text("Purchase amount not set.")
                        }
                        Toggle("Skip this request", isOn: $row.skip)
                        if !row.skip {
                            let matches = review.matches(for: row)
                            if matches.isEmpty {
                                Text("No demo match. Skip or go back and edit the shopping name.").foregroundStyle(.secondary)
                            } else {
                                if matches.allSatisfy({ !$0.available }) {
                                    Text("No available demo matches at this store. Skip or choose another store.").foregroundStyle(.secondary)
                                }
                                ForEach(matches) { product in
                                    Button {
                                        row.chosen = product.id
                                        row.count = ""
                                    } label: {
                                        HStack {
                                            Image(systemName: row.chosen == product.id ? "checkmark.circle.fill" : "circle")
                                            VStack(alignment: .leading) {
                                                Text(product.title)
                                                Text("\(product.package) · \(product.id)")
                                                    .font(.caption)
                                                if !product.available { Text("Unavailable").foregroundStyle(.secondary) }
                                            }
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(row.chosen == product.id ? .isSelected : [])
                                    .disabled(!product.available)
                                    .accessibilityIdentifier("krogerProduct-\(row.id)-\(product.id)")
                                }
                                if row.chosen != nil {
                                    TextField("Confirm number of packs", text: $row.count)
                                        .keyboardType(.numberPad)
                                        .focused($editing)
                                        .accessibilityIdentifier("krogerCount-\(row.id)")
                                }
                            }
                        }
                    }
                }
                Section {
                    if review.entries() == nil {
                        Text("Resolve or skip each row. Select distinct products and enter positive whole pack counts.").foregroundStyle(.secondary)
                    }
                    Button("Review simulated cart addition") { editing = false; confirm = true }
                        .disabled(review.entries() == nil)
                        .accessibilityIdentifier("krogerReviewAdd")
                }
            }
            if review.submitted {
                Section {
                    Text("Demo completed. No items added to a real cart.").accessibilityIdentifier("krogerDemoComplete")
                }
            }
        }
        .navigationTitle("Kroger / Ralphs demo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { editing = false } }
        }
        .alert("Simulate add to cart?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Simulate add") { _ = review.simulateAdd() }
        } message: {
            Text((review.entries() ?? []).map { "\($0.count) × \($0.product.title) · \($0.product.package)" }.joined(separator: "\n") +
                 "\nThis is a local demo. No real cart or checkout.")
        }
    }
}
#endif
