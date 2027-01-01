#if os(iOS)
import SwiftUI

/// Queue entries are device-level. Select a link, review the destination and confirm
/// before copying anything into the current local profile. Leaving keeps it pending.
struct SharedRecipeInboxRow: View {
    let profileID: UUID
    let refreshDrafts: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var links: [PendingRecipeLink] = []
    @State private var warning: String?
    @State private var review: PendingRecipeLink?
    @State private var discardWeb = false
    private var store: InstagramDraftStore { .local(profileID: profileID) }

    private func queue() throws -> SharedRecipeQueue {
        #if DEBUG && targetEnvironment(simulator)
        if let raw = ProcessInfo.processInfo.environment["NUTRIPLANR_SYNTHETIC_SHARE_QUEUE"],
           let id = UUID(uuidString: raw) {
            // Isolated UI-test store; never accesses or clears the user's real queue.
            return .init(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("SyntheticShare-\(id.uuidString)", isDirectory: true))
        }
        #endif
        return try .local()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-syntheticRecipeShareHost") {
                ShareLink(item: URL(string: "https://www.instagram.com/reel/SyntheticSystemShare/")!,
                          preview: SharePreview("Synthetic recipe", image: Image(systemName: "fork.knife"))) {
                    Label("Share synthetic recipe link", systemImage: "square.and.arrow.up")
                }.accessibilityIdentifier("syntheticRecipeShareHost")
            }
            if ProcessInfo.processInfo.arguments.contains("-syntheticWebShareHost") {
                ShareLink(item: URL(string: "https://recipes.example/web-share-test")!,
                          preview: SharePreview("Synthetic web recipe", image: Image(systemName: "fork.knife"))) {
                    Label("Share synthetic web recipe", systemImage: "square.and.arrow.up")
                }.accessibilityIdentifier("syntheticWebShareHost")
            }
            if ProcessInfo.processInfo.arguments.contains("-syntheticRecipeBareURLHost") {
                ShareLink(item: URL(string: "https://www.instagram.com/p/SyntheticBareURL/")!) {
                    Label("Share synthetic plain URL", systemImage: "square.and.arrow.up")
                }.accessibilityIdentifier("syntheticRecipeBareURLHost")
            }
            if ProcessInfo.processInfo.arguments.contains("-syntheticRecipeShareTextHost") {
                ShareLink(item: "https://www.instagram.com/p/SyntheticTextCancel/",
                          preview: SharePreview("Synthetic recipe text", image: Image(systemName: "text.alignleft"))) {
                    Label("Share synthetic recipe text", systemImage: "square.and.arrow.up")
                }.accessibilityIdentifier("syntheticRecipeShareTextHost")
            }
            #endif
            if links.isEmpty && warning == nil {
                Text("Use Share → NutriPlanr on an Instagram post or recipe page to review it here.").font(.footnote).foregroundStyle(.secondary)
            }
            if let warning {
                Text(warning).font(.footnote)
                Button("Retry shared links") { reload() }
            }
            ForEach(links) { link in
                Button {
                    review = link
                } label: {
                    VStack(alignment: .leading) {
                        Label("Review shared link", systemImage: "square.and.arrow.down")
                        Text(link.source.absoluteString).font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.borderless).accessibilityIdentifier("pendingShare-\(link.source.lastPathComponent)")
            }
        }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if let id = ProcessInfo.processInfo.environment["NUTRIPLANR_SYNTHETIC_SHARE_QUEUE"],
               UUID(uuidString: id) != nil,
               ProcessInfo.processInfo.arguments.contains("-seedSyntheticPendingShare") {
                _ = try? queue().enqueue("https://www.instagram.com/p/SyntheticShareUI/")
            }
            #endif
            reload()
        }
        .onChange(of: phase) { _, state in if state == .active { reload() } }
        .sheet(item: $review, onDismiss: reload) { receipt in
            if SharedRecipeLink.instagram(receipt.source.absoluteString) == nil {
                NavigationStack {
                    WebRecipeImportView(profileID: profileID, sourcePage: receipt.source.absoluteString) { commit in
                        try queue().finish(receipt, after: commit)
                        reload()
                        review = nil
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Not now") { review = nil } }
                        ToolbarItem(placement: .primaryAction) {
                            Button("Discard link", role: .destructive) { discardWeb = true }
                        }
                    }
                    .confirmationDialog("Discard this pending link? Saved drafts are unchanged.", isPresented: $discardWeb) {
                        Button("Discard link", role: .destructive) {
                            do { try queue().finish(receipt); reload(); review = nil }
                            catch { warning = error.localizedDescription; review = nil }
                        }
                    }
                }.id(profileID)
            } else {
            SharedRecipeReview(receipt: receipt, store: store) { save in
                try queue().finish(receipt) {
                    if save {
                        let selected = try InstagramRecipeImport.copied(receipt.source.absoluteString)[0].entries
                        // Re-read exactly at commit. A manual rename, ingredient list or
                        // method from another window is never replaced by this link.
                        if !(try store.load()).contains(where: { $0.id == receipt.source.lastPathComponent }) {
                            try store.add(selected)
                        }
                    }
                }
                refreshDrafts()
                reload()
            }.id(profileID)
            }
        }
    }

    private func reload() {
        do { links = try queue().pending(); warning = nil }
        catch { links = []; warning = error.localizedDescription }
    }
}

private struct SharedRecipeReview: View {
    let receipt: PendingRecipeLink
    let store: InstagramDraftStore
    let finish: (Bool) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var existing: InstagramDraft?
    @State private var readable = false
    @State private var warning: String?
    @State private var discard = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Shared source") {
                    Text(receipt.source.absoluteString)
                    Text("This link is waiting on this device. No caption, video or ingredients were imported.")
                }
                Section("Destination: current profile") {
                    if let existing {
                        Text("Already saved as “\(existing.displayName)”. Your edits will stay unchanged.")
                    } else if readable {
                        Text("Save a link-only recipe draft to this profile. You can add ingredients later.")
                    }
                    Button(existing == nil ? "Save link to this profile" : "Keep existing draft and finish") {
                        complete(true)
                    }.disabled(!readable).accessibilityIdentifier("confirmPendingShare")
                    Button("Discard shared link", role: .destructive) { discard = true }
                }
                if let warning {
                    Text(warning)
                    Button("Refresh review") { load() }
                }
            }
            .navigationTitle("Review shared link")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } } }
            .onAppear { load() }
            .confirmationDialog("Discard this pending link? Saved drafts are unchanged.", isPresented: $discard) {
                Button("Discard link", role: .destructive) { complete(false) }
            }
        }
    }
    private func load() {
        do {
            existing = try store.load().first { $0.id == receipt.source.lastPathComponent }
            readable = true; warning = nil
        } catch { readable = false; warning = error.localizedDescription }
    }
    private func complete(_ save: Bool) {
        do { try finish(save); dismiss() }
        catch { warning = error.localizedDescription }
    }
}
#endif
