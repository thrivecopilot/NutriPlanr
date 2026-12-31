#if DEBUG
import SwiftUI

struct GroceryListView: View {
    let week: WeeklyPlanner.Week
    let catalog: RecipeCatalog

    var body: some View {
        List {
            Section {
                Text("Sample quantities for the saved week. These weights are what the recipes use, not what to buy. No prices or budget estimate are available.")
            }
            if let rows = try? WeeklyGroceryList.rows(for: week, catalog: catalog) {
                Section {
                    NavigationLink {
                        ShoppingReviewView(rows: rows)
                    } label: {
                        Label("Review shopping list", systemImage: "cart")
                    }
                    .accessibilityIdentifier("reviewShoppingList")
                }
                Section("Recipe preparation amounts") {
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text(row.name).font(AppTypography.body(.semibold))
                            Text("Recipe amount: \(row.recipeGrams.formatted()) g")
                            Text("Preparation: \(row.preparationState ?? "Not specified")")
                            if let note = row.note { Text(note) }
                            Text("Amount to buy: not verified")
                                .font(AppTypography.caption())
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Text("A complete list could not be calculated for this week. No partial amounts are shown.")
            }
        }
        .navigationTitle("Grocery list")
        .navigationBarHidden(false)
    }
}
#endif
