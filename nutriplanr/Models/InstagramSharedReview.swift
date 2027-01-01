import Foundation

enum InstagramSharedReviewError: LocalizedError, Equatable {
    case draftChanged
    var errorDescription: String? {
        "The saved draft changed. Refresh the review and confirm again."
    }
}

// Host-only: the extension target must not read or write the profile store.
// Both reviewed presence and reviewed absence matter. Even a no-op
// consumes a receipt, so it must check the same snapshot as a new save.
extension SharedRecipeQueue {
    func finishInstagramReview(_ receipt: PendingRecipeLink,
                               in store: InstagramDraftStore,
                               reviewed: InstagramDraft?) throws {
        try finish(receipt) {
            let selected = try InstagramRecipeImport.copied(receipt.source.absoluteString)[0].entries
            let current = try store.load().first { $0.id == receipt.source.lastPathComponent }
            guard current == reviewed else { throw InstagramSharedReviewError.draftChanged }
            if current == nil { try store.add(selected) }
        }
    }
}
