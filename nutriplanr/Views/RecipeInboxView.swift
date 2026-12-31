import SwiftUI
import UniformTypeIdentifiers

struct RecipeInboxView: View {
    let profileID: UUID
    private var store: InstagramDraftStore { .local(profileID: profileID) }
    @State private var drafts: [InstagramDraft] = []
    @State private var copied = ""
    @State private var picking = false
    @State private var loading = false
    @State private var review: Review?
    @State private var editing: InstagramDraft?
    @State private var error: String?
    @State private var readable = true
    private struct Review: Identifiable {
        let id = UUID()
        let groups: [InstagramReviewGroup]
        let savedByID: [String: InstagramDraft]
    }

    private func beginReview(_ groups: [InstagramReviewGroup]) throws {
        let saved = try store.load()
        drafts = saved
        review = Review(groups: groups, savedByID: Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) }))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Paste Instagram post or reel URL", text: $copied)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .accessibilityIdentifier("inboxURL")
                    Button("Review link") {
                        attempt { try beginReview(InstagramRecipeImport.copied(copied)) }
                    }.disabled(copied.isEmpty)
                    Button("Choose Saved JSON file") { picking = true }
                    if loading { ProgressView("Reading file…") }
                    DisclosureGroup("How to import a folder") {
                        Text("In Instagram, export your information to your device. Choose Saved only, in JSON format. Unzip it in Files. Pick saved_collections.json to choose a folder, or saved_posts.json for a flat list.")
                        Link("Instagram export instructions", destination: URL(string: "https://help.instagram.com/181231772500920/")!)
                    }
                } header: { Text("Import") } footer: {
                    Text("Import only material you can use. No sign-in or download of creator media. A link does not grant access to private posts.")
                }.disabled(loading || !readable)
                Section {
                    if !readable { Button("Retry reading drafts") { refresh() } }
                    else if drafts.isEmpty { Text("No saved drafts yet.").foregroundStyle(.secondary) }
                    ForEach(drafts) { draft in
                        Button { editing = draft } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(draft.displayName)
                                if !draft.folders.isEmpty { Text(draft.folders.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                            }
                        }.accessibilityIdentifier("inboxDraft-\(draft.id)")
                    }
                } header: { Text("Your drafts") } footer: {
                    Text("Drafts stay on this device for this profile. They do not change your plan, nutrition totals or grocery list.")
                }
            }
            .navigationTitle("Recipe inbox")
            .onAppear { refresh() }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
                switch result {
                case .failure(let e):
                    if (e as NSError).code != NSUserCancelledError { error = "Could not open the selected file." }
                case .success(let url):
                    loading = true
                    Task {
                        defer { loading = false }
                        do {
                            let groups = try await Task.detached(priority: .userInitiated) {
                                try InstagramRecipeImport.readFile(url)
                            }.value
                            try beginReview(groups)
                        } catch let e { error = message(e) }
                    }
                }
            }
            .sheet(item: $review) { batch in
                InboxReviewView(groups: batch.groups, savedByID: batch.savedByID) { selected in
                    try store.add(selected, expecting: batch.savedByID)
                    drafts = try store.load()
                    copied = ""
                }
            }
            .sheet(item: $editing) { original in
                InboxDraftEditor(original: original) { updated in
                    try store.edit(original, to: updated)
                    drafts = try store.load()
                }
            }
            .alert("Recipe inbox", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }
    private func refresh() {
        do { drafts = try store.load(); readable = true }
        catch let e { drafts = []; readable = false; error = message(e) }
    }
    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch let e { error = message(e) }
    }
}
private func message(_ e: Error) -> String {
    (e as? InstagramInboxError)?.localizedDescription ?? "Could not read or save this file. Please try again."
}

private struct InboxReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let groups: [InstagramReviewGroup]
    let savedByID: [String: InstagramDraft]
    let onSave: ([InstagramDraft]) throws -> Void
    @State private var groupIndex = 0
    @State private var selected = Set<String>()
    @State private var error: String?
    private var group: InstagramReviewGroup { groups[groupIndex] }
    private func preview(_ post: InstagramDraft) -> InstagramDraftImportPreview {
        InstagramDraftImportPreview(post, existing: savedByID[post.id])
    }

    var body: some View {
        let changed = group.entries.filter { selected.contains($0.id) && preview($0).changesInbox }
        NavigationStack {
            List {
                if groups.count > 1 {
                    Picker("Folder", selection: $groupIndex) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { index, folder in
                            Text(folder.name).tag(index)
                        }
                    }.onChange(of: groupIndex) { _, _ in selected = [] }
                } else { Text(group.name).font(.headline) }
                Section {
                    if !group.entries.isEmpty {
                        Button(selected.count == group.entries.count ? "Deselect all" : "Select all in this list") {
                            selected = selected.count == group.entries.count ? [] : Set(group.entries.map(\.id))
                        }
                    }
                    ForEach(group.entries) { draft in
                        let outcome = preview(draft)
                        HStack {
                            Button {
                                if !selected.insert(draft.id).inserted { selected.remove(draft.id) }
                            } label: {
                                HStack {
                                    Image(systemName: selected.contains(draft.id) ? "checkmark.circle.fill" : "circle")
                                    VStack(alignment: .leading) {
                                        Text(outcome.result.displayName)
                                        if outcome.alreadySaved {
                                            Text("Already saved. Your ingredients and notes stay unchanged.").font(.caption)
                                            Text(outcome.addedFolders.isEmpty ? "No changes." : "Add to: \(outcome.addedFolders.joined(separator: ", ")).")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        if !outcome.result.ingredients.isEmpty {
                                            Text(outcome.result.ingredients).font(.caption).foregroundStyle(.secondary)
                                        } else {
                                            Text(outcome.alreadySaved ? "No saved ingredients." : "Link only")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(draft.id) ? .isSelected : [])
                            .accessibilityIdentifier("reviewPost-\(draft.id)")
                            Link(destination: draft.source) {
                                Image(systemName: "arrow.up.right.square").frame(width: 44, height: 44)
                            }.buttonStyle(.borderless)
                            .accessibilityLabel("Open original Instagram post \(draft.id)")
                        }
                    }
                    if group.entries.isEmpty { Text("No supported post links in this list.") }
                    if group.skipped > 0 { Text("Unsupported records skipped: \(group.skipped)") }
                } footer: {
                    Text("Select only the posts you want. Ingredient lines, when present, are unverified suggestions from an explicit Ingredients section. Other caption text and media are not saved.")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Review import")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(changed.isEmpty && !selected.isEmpty ? "Done" : "Save (\(changed.count))") {
                        if changed.isEmpty { dismiss(); return }
                        do { try onSave(changed); dismiss() }
                        catch let e { error = message(e) }
                    }.disabled(selected.isEmpty).accessibilityIdentifier("saveInboxSelection")
                }
            }
        }
    }
}

private struct InboxDraftEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: InstagramDraft
    private let original: InstagramDraft
    @State private var confirmRemoval = false
    @State private var error: String?
    let onUpdate: (InstagramDraft?) throws -> Void
    init(original: InstagramDraft, onUpdate: @escaping (InstagramDraft?) throws -> Void) {
        _draft = State(initialValue: original); self.original = original; self.onUpdate = onUpdate
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Source") {
                    Link("Open original Instagram post", destination: draft.source)
                    Text(draft.source.absoluteString).font(.caption)
                    if !draft.folders.isEmpty { Text(draft.folders.joined(separator: " · ")) }
                }
                Section("Personal draft") {
                    TextField("Recipe name", text: $draft.title).accessibilityIdentifier("draftTitle")
                    TextField("Ingredients and amounts", text: $draft.ingredients, axis: .vertical).lineLimit(3...12)
                        .accessibilityIdentifier("inboxDraftIngredients")
                    TextField("Your preparation notes", text: $draft.method, axis: .vertical).lineLimit(2...10)
                }
                Section {
                    NavigationLink {
                        ShoppingReviewView(recipe: original)
                    } label: {
                        Label("Review shopping list", systemImage: "cart")
                    }
                    .disabled(draft != original)
                    .accessibilityIdentifier("recipeShoppingReview")
                } footer: {
                    Text(draft == original
                         ? "Use one line per ingredient. Choose items and review actual purchase counts before sharing. Your saved draft and weekly plan will not change."
                         : "Save your edits and reopen this recipe before reviewing its shopping list.")
                }
                Text("Check the ingredients against the original. No nutrient estimates, dietary claims or cart items are generated.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Remove draft", role: .destructive) { confirmRemoval = true }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Recipe draft")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { commit(draft) }
                    .accessibilityIdentifier("saveInboxDraft") }
            }
            .confirmationDialog("Remove this draft from this profile?", isPresented: $confirmRemoval) {
                Button("Remove draft", role: .destructive) { commit(nil) }
            }
        }
    }
    private func commit(_ draft: InstagramDraft?) {
        do { try onUpdate(draft); dismiss() } catch let e { error = message(e) }
    }
}
