import SwiftUI
import UniformTypeIdentifiers

struct WebRecipeImportView: View {
    let profileID: UUID
    private let finishReceipt: ((() throws -> Void) throws -> Void)?
    private var store: WebRecipeDraftStore { .local(owner: profileID) }
    @State private var page = ""
    @State private var picking = false
    @State private var busy = false
    @State private var saved: [WebRecipeDraft] = []
    @State private var choices: [WebRecipeDraft] = []
    @State private var active: Edit?
    @State private var problem: String?
    private struct Edit: Identifiable {
        let draft: WebRecipeDraft
        let original: WebRecipeDraft?
        var id: UUID { draft.id }
    }

    init(profileID: UUID, sourcePage: String = "", finishReceipt: ((() throws -> Void) throws -> Void)? = nil) {
        self.profileID = profileID; self.finishReceipt = finishReceipt; _page = State(initialValue: sourcePage)
    }

    var body: some View {
        List {
            Section {
                TextField("Source page (optional for files)", text: $page)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("webRecipeSource").disabled(finishReceipt != nil)
                Button("Choose saved webpage") { picking = true }
                Button("Enter a link manually") {
                    guard let source = WebRecipeImport.source(page) else { problem = WebRecipeFailure.source.localizedDescription; return }
                    choose(WebRecipeDraft(source: source))
                }
                #if DEBUG
                if finishReceipt == nil && ProcessInfo.processInfo.arguments.contains("-webRecipeUITestPage") {
                    Button("Review test webpage") {
                        do {
                            let json = #"[{"@type":"Recipe","name":"Demo beans","url":"https://recipes.example/beans","recipeIngredient":["1 cup beans"]},{"@type":"Recipe","name":"Demo rice","url":"https://recipes.example/rice","recipeIngredient":["1 cup rice"]}]"#
                            show(try WebRecipeImport.parse(Data(json.utf8), page: ""))
                        } catch { problem = error.localizedDescription }
                    }
                }
                #endif
                if busy { ProgressView("Reading selected file…") }
            } header: { Text("From a webpage") } footer: {
                Text("Choose a saved HTML page or Recipe JSON file you have permission to use. No site is contacted. If the file has no source URL, enter its public HTTPS address above and choose it again.")
            }.disabled(busy)
            if !choices.isEmpty {
                Section("Choose one recipe") {
                    ForEach(choices) { draft in
                        Button(draft.displayName) { choose(draft) }
                    }
                    Button("Discard choices", role: .cancel) { choices = [] }
                }
            }
            if finishReceipt == nil {
                Section("Saved web drafts") {
                    if saved.isEmpty { Text("No saved web recipes.").foregroundStyle(.secondary) }
                    ForEach(saved) { item in Button(item.displayName) { active = Edit(draft: item, original: item) } }
                }
            }
        }
        .navigationTitle("Web recipes")
        .onAppear { reload() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.html, .json]) { result in
            switch result {
            case .success(let url):
                let selectedPage = page
                busy = true; choices = []
                Task {
                    defer { busy = false }
                    do {
                        let items = try await Task.detached(priority: .userInitiated) {
                            try WebRecipeImport.file(url, page: selectedPage)
                        }.value
                        show(items)
                    } catch { problem = error.localizedDescription }
                }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { problem = "The file could not be opened." }
            }
        }
        .sheet(item: $active) { edit in
            WebRecipeEditor(original: edit.original, draft: edit.draft, pending: finishReceipt != nil) { value in
                if let finishReceipt {
                    try finishReceipt {
                        try store.save(value, replacing: edit.original)
                    }
                } else {
                    try store.save(value, replacing: edit.original)
                    saved = try store.load(); choices = []
                }
            }
        }
        .alert("Web recipes", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }
    private func reload() {
        do { saved = try store.load() } catch { saved = []; problem = error.localizedDescription }
    }
    private func show(_ items: [WebRecipeDraft]) {
        if items.count == 1, let first = items.first { choose(first) } else { choices = items }
    }
    private func choose(_ item: WebRecipeDraft) {
        do {
            saved = try store.load()
            if let existing = saved.first(where: { $0.matchesSource(item) }) {
                active = Edit(draft: existing, original: existing)
            } else { active = Edit(draft: item, original: nil) }
        } catch { problem = error.localizedDescription }
    }
}

private struct WebRecipeEditor: View {
    @Environment(\.dismiss) private var dismiss
    let original: WebRecipeDraft?
    let pending: Bool
    @State var draft: WebRecipeDraft
    let save: (WebRecipeDraft?) throws -> Void
    @State private var error: String?
    @State private var confirmDelete = false
    init(original: WebRecipeDraft?, draft: WebRecipeDraft, pending: Bool = false, save: @escaping (WebRecipeDraft?) throws -> Void) {
        self.original = original; self.pending = pending; _draft = State(initialValue: draft); self.save = save
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Source") {
                    Text(draft.source).font(.footnote).textSelection(.enabled)
                    if !draft.attribution.isEmpty { Text("Credit: \(draft.attribution)") }
                }
                Section {
                    TextField("Recipe name", text: $draft.title).accessibilityIdentifier("webRecipeTitle")
                    TextField("Yield as written (optional)", text: $draft.yieldText)
                    TextField("Ingredients, one per line", text: $draft.ingredients, axis: .vertical)
                        .lineLimit(3...12).accessibilityIdentifier("webRecipeIngredients")
                    TextField("My notes", text: $draft.notes, axis: .vertical)
                } header: { Text("Review your draft") } footer: {
                    Text("Amounts and yield are unverified. Correct or remove any ingredient. Missing fields stay blank. Only this draft is saved, not images, instructions, or nutrition.")
                }
                if let original, !pending {
                    Section {
                        NavigationLink("Review shopping items") { ShoppingReviewView(recipeIngredients: original.ingredients) }
                            .disabled(original != draft).accessibilityIdentifier("webRecipeShopping")
                        Button("Delete saved draft", role: .destructive) { confirmDelete = true }
                    } footer: {
                        if draft != original { Text("Save your changes before reviewing shopping items.") }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(original == nil ? "Review webpage" : "Saved web recipe")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { commit(draft) } }
            }
            .confirmationDialog("Delete this saved draft?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { commit(nil) }
                Button("Keep", role: .cancel) {}
            }
        }
    }
    private func commit(_ value: WebRecipeDraft?) {
        do { try save(value); dismiss() } catch { self.error = error.localizedDescription }
    }
}
