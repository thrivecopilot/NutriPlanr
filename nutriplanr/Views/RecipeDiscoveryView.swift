#if DEBUG
import SwiftUI

struct RecipeDiscoveryView: View {
    @State private var keyword = ""
    @State private var ingredient = ""
    @State private var search = RecipeDiscoverySearch(transport: DemoDiscoveryBackend(
        failNext: ProcessInfo.processInfo.arguments.contains("-discoveryFailFirstUITest")))
    private enum Field { case keyword, ingredient }
    @FocusState private var editing: Field?
    private var query: DiscoveryQuery? { DiscoveryQuery(keyword: keyword, ingredient: ingredient) }

    var body: some View {
        List {
            Section {
                TextField("Recipe keyword (e.g. soup)", text: $keyword)
                    .focused($editing, equals: .keyword)
                    .accessibilityIdentifier("discoveryKeyword")
                TextField("Ingredient (e.g. rice)", text: $ingredient)
                    .focused($editing, equals: .ingredient)
                    .accessibilityIdentifier("discoveryIngredient")
                if query == nil && (!keyword.isEmpty || !ingredient.isEmpty) {
                    Text("Use a short title or ingredient with letters or numbers.").font(.caption)
                }
                Button("Search") { submit() }.disabled(query == nil)
                    .accessibilityIdentifier("submitDiscovery")
            } header: { Text("Offline demo") } footer: {
                Text("Search original sample recipes by title, ingredient, or both. Nothing leaves this device.")
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { submit() }

            switch search.phase {
            case .idle: EmptyView()
            case .loading:
                Section { ProgressView("Searching samples…"); Button("Cancel search") { search.reset() } }
            case .failed:
                Section { Text("Could not load sample recipes."); Button("Retry search") { search.retry() } }
            case .empty:
                Section { Text("No sample recipes match. Try a different title or ingredient.") }
            case let .results(rows):
                Section("Sample results") {
                    ForEach(rows) { row in
                        NavigationLink {
                            DiscoveryResultDetail(row: row)
                        } label: {
                            VStack(alignment: .leading) { Text(row.title); Text(row.attribution).font(.caption) }
                        }.accessibilityIdentifier("discoveryResult-" + row.id)
                    }
                }
            }
        }
        .navigationTitle("Find recipes")
        .onChange(of: keyword) { search.reset() }
        .onChange(of: ingredient) { search.reset() }
        .onDisappear { if search.phase == .loading { search.reset() } }
    }

    private func submit() {
        guard let query else { return }
        editing = nil
        search.submit(query)
    }
}

private struct DiscoveryResultDetail: View {
    let row: DiscoveryHit
    var body: some View {
        List {
            Section("Original sample") { Text(row.title).font(.headline); Text(row.attribution) }
            Section("Example ingredients") { ForEach(row.ingredients, id: \.self) { Text($0) } }
            Section {
                NavigationLink("Read sample source") {
                    List {
                        Section("Source") { Text(row.attribution); Text(row.title) }
                        Section("Demo source reference") { Text(row.source).font(.caption).textSelection(.enabled) }
                        Text("This example was created for NutriPlanr. No external recipe was retrieved.")
                    }.navigationTitle("Sample source")
                }
            } footer: { Text("Preview only. Nothing is added to your recipes, plan or grocery list.") }
        }.navigationTitle("Recipe preview")
    }
}
#endif
