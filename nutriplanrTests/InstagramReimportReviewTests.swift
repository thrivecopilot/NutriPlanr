import Foundation
import XCTest
@testable import nutriplanr

final class InstagramReimportReviewTests: XCTestCase {
    private func incoming(_ code: String, folder: String?, ingredients: String) throws -> InstagramDraft {
        let source = try XCTUnwrap(InstagramRecipeImport.permalink("https://instagram.com/p/\(code)/"))
        return InstagramDraft(source: source, folders: folder.map { [$0] } ?? [], ingredients: ingredients)
    }

    private func withStore(_ body: (InstagramDraftStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(.init(directory: directory, profileID: UUID()))
    }

    func testFirstImportShowsCandidateAndShoppingUsesItsSavedLines() throws {
        try withStore { store in
            let item = try incoming("NewRecipe", folder: "Weeknight", ingredients: "1 cup rice")
            let row = InstagramDraftImportPreview(item, existing: nil)
            XCTAssertFalse(row.alreadySaved); XCTAssertTrue(row.changesInbox)
            XCTAssertEqual(row.result, item)
            try store.add([item], expecting: [:])
            let saved = try XCTUnwrap(store.load().first)
            XCTAssertEqual(saved, row.result)
            XCTAssertEqual(ShoppingDraft(recipe: saved).candidates.map(\.shoppingName), ["rice"])
        }
    }

    func testRepeatedLinkOnlyPostAddsOnlySelectedFolderNotIncomingSuggestions() throws {
        try withStore { store in
            let original = try incoming("SamePost", folder: nil, ingredients: "")
            try store.add([original])
            let later = try incoming("SamePost", folder: "Favorites", ingredients: "1 cup rice")
            let row = InstagramDraftImportPreview(later, existing: original)
            XCTAssertTrue(row.alreadySaved); XCTAssertTrue(row.changesInbox)
            XCTAssertEqual(row.addedFolders, ["Favorites"]); XCTAssertEqual(row.result.ingredients, "")
            try store.add([later], expecting: [original.id: original])
            let saved = try XCTUnwrap(store.load().first)
            XCTAssertEqual(saved, row.result)
            XCTAssertTrue(ShoppingDraft(recipe: saved).candidates.isEmpty)
        }
    }

    func testEditedPostAndUnchangedReimportUseSavedTextAndDoNotDuplicate() throws {
        try withStore { store in
            var original = try incoming("EditedPost", folder: "Lunch", ingredients: "2 eggs")
            original.title = "My lunch"; original.method = "My notes"
            try store.add([original])
            let later = try incoming("EditedPost", folder: "Lunch", ingredients: "1 cup flour")
            let row = InstagramDraftImportPreview(later, existing: original)
            XCTAssertTrue(row.alreadySaved); XCTAssertFalse(row.changesInbox)
            XCTAssertEqual(row.addedFolders, []); XCTAssertEqual(row.result, original)
            try store.add([later], expecting: [original.id: original])
            XCTAssertEqual(try store.load(), [original])
            XCTAssertEqual(ShoppingDraft(recipe: row.result).candidates.map(\.shoppingName), ["eggs"])
        }
    }

    func testMixedSelectionPredictsEachPersistedResult() throws {
        try withStore { store in
            let kept = try incoming("Keep", folder: "Breakfast", ingredients: "1 apple")
            let updated = try incoming("Update", folder: "Lunch", ingredients: "")
            try store.add([kept, updated])
            let existing = [kept.id: kept, updated.id: updated]
            let selection = [try incoming("Keep", folder: nil, ingredients: ""),
                             try incoming("Update", folder: "Dinner", ingredients: "1 tsp salt"),
                             try incoming("New", folder: "Dinner", ingredients: "3 pears")]
            let rows = selection.map { InstagramDraftImportPreview($0, existing: existing[$0.id]) }
            XCTAssertEqual(rows.map(\.changesInbox), [false, true, true])
            let changed = zip(selection, rows).filter { $0.1.changesInbox }.map(\.0)
            try store.add(changed, expecting: existing)
            XCTAssertEqual(try store.load(), rows.map(\.result))
        }
    }

    func testStaleSelectionCannotApplyUnreviewedChange() throws {
        try withStore { store in
            let incoming = try incoming("Race", folder: "Lunch", ingredients: "2 eggs")
            // The post was absent at review, then another window saved it.
            try store.add([incoming]); XCTAssertThrowsError(try store.add([incoming], expecting: [:]))
            var edited = incoming; edited.ingredients = "1 pear"
            try store.edit(incoming, to: edited)
            XCTAssertThrowsError(try store.add([incoming], expecting: [incoming.id: incoming])) {
                guard case InstagramInboxError.stale = $0 else { return XCTFail("Unexpected error: \($0)") }
            }
            XCTAssertEqual(try store.load(), [edited])
        }
    }
}
