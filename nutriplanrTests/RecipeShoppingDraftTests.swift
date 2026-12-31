import Foundation
import XCTest
@testable import nutriplanr

final class RecipeShoppingDraftTests: XCTestCase {
    private func recipe(_ lines: String, source: String = "FixtureRecipe") throws -> InstagramDraft {
        let url = try XCTUnwrap(InstagramRecipeImport.permalink("https://instagram.com/p/\(source)/"))
        return .init(source: url, folders: ["private folder"], title: "private recipe title",
                     ingredients: lines, method: "private notes")
    }

    func testOriginalLinesStayVisibleButNoAmountOrUnitIsInferred() throws {
        let draft = try recipe("200 g cooked rice\r\n2 eggs\n½ cup dry oats\nSalt to taste\n2 cans beans\n")
        var review = ShoppingDraft(recipe: draft)
        XCTAssertEqual(review.candidates.map(\.localTitle),
                       ["200 g cooked rice", "2 eggs", "½ cup dry oats", "Salt to taste", "2 cans beans"])
        XCTAssertEqual(review.candidates.map(\.shoppingName), ["cooked rice", "eggs", "dry oats", "", ""])
        XCTAssertTrue(review.candidates.allSatisfy { !$0.selected && $0.countText.isEmpty && $0.unit == nil })
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .empty) }
        review.candidates[0].selected = true
        let unresolved = try review.reviewed()
        XCTAssertEqual(unresolved.items, [.init(name: "cooked rice", amount: nil)])
        XCTAssertTrue(unresolved.text.contains("amount not set"))
        XCTAssertFalse(unresolved.text.contains("200"))
        // The quantity and preparation form require an explicit shopper decision.
        review.candidates[0].shoppingName = "Dry rice"
        review.candidates[0].countText = "2"
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .missingUnit) }
        review.candidates[0].unit = .package
        XCTAssertEqual(try review.reviewed().items, [.init(name: "Dry rice", amount: .init(quantity: 2, unit: .package))])
        XCTAssertEqual(draft.ingredients, "200 g cooked rice\r\n2 eggs\n½ cup dry oats\nSalt to taste\n2 cans beans\n")
    }

    func testAmbiguousNamesNeedReviewAndNoImplicitOneEach() throws {
        for line in ["2 cups", "1 can", "2 cans beans", "2-3 onions", "-1 cup rice", "salt to taste",
                     "https://example.invalid/secret", "1 cup rice and 2 cups beans", "1 tbsp oil @user"] {
            XCTAssertNil(ShoppingDraft.suggestName(line), line)
        }
        var review = ShoppingDraft(recipe: try recipe("Salt to taste"))
        review.candidates[0].selected = true
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .invalidName) }
        review.candidates[0].shoppingName = "Table salt"
        for invalid in ["0", "1.5", "-1", "1 cup", "one", "1000"] {
            review.candidates[0].countText = invalid
            review.candidates[0].unit = .each
            XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .invalidCount) }
        }
        review.candidates[0].countText = ""
        XCTAssertNil(try review.reviewed().items[0].amount)
    }

    func testManualItemsAndDuplicatesRequireExplicitDisambiguation() throws {
        var review = ShoppingDraft(recipe: try recipe("1 cup rice\n200 g rice"))
        XCTAssertNotEqual(review.candidates[0].id, review.candidates[1].id)
        review.candidates[0].selected = true
        review.candidates[1].selected = true
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .duplicateName) }
        review.candidates[1].selected = false
        review.addItem()
        XCTAssertTrue(review.candidates[2].selected)
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .invalidName) }
        review.candidates[2].shoppingName = "Olive oil"
        review.candidates[2].countText = "1"
        review.candidates[2].unit = .each
        let snapshot = try review.reviewed()
        XCTAssertEqual(snapshot.items.map(\.name), ["rice", "Olive oil"])
        review.candidates[2].shoppingName = "  RICE  "
        XCTAssertThrowsError(try review.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .duplicateName) }
        // Previously reviewed text is immutable; edits must create a new preview.
        XCTAssertEqual(snapshot.items.map(\.name), ["rice", "Olive oil"])
    }

    func testPersonalRecipeExportAllowlistAndProfileIsolation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let alice = InstagramDraftStore(directory: root, profileID: UUID())
        let bob = InstagramDraftStore(directory: root, profileID: UUID())
        let draft = try recipe("200 g cooked rice\n2 eggs")
        try alice.add([draft])
        let saved = try XCTUnwrap(alice.load().first)
        var review = ShoppingDraft(recipe: saved)
        review.candidates[0].selected = true
        review.candidates[0].shoppingName = "Dry rice"
        review.candidates[0].countText = "2"
        review.candidates[0].unit = .package
        let result = try review.reviewed()
        let bytes = try JSONEncoder().encode(result)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["version", "source", "items"])
        XCTAssertEqual(json["source"] as? String, "recipe")
        let item = try XCTUnwrap((json["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(item.keys), ["name", "amount"])
        XCTAssertEqual(item["name"] as? String, "Dry rice")
        for secret in ["FixtureRecipe", "instagram", "private", "200", "cooked", "eggs", alice.profileID.uuidString] {
            XCTAssertFalse(result.text.contains(secret), secret)
            XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains(secret), secret)
        }
        XCTAssertEqual(try alice.load(), [saved])
        XCTAssertTrue(try bob.load().isEmpty)
        let retry = ShoppingDraft(recipe: try XCTUnwrap(alice.load().first))
        XCTAssertTrue(retry.candidates.allSatisfy { !$0.selected })
        XCTAssertEqual(retry.candidates[0].shoppingName, "cooked rice")
    }

    func testLinkOnlyDraftCanAddItemAndExcessLinesAreNeverSilentlyTruncated() throws {
        var empty = ShoppingDraft(recipe: try recipe(""))
        XCTAssertTrue(empty.candidates.isEmpty)
        XCTAssertTrue(empty.canAddItem)
        empty.addItem()
        empty.candidates[0].shoppingName = "Apple"
        XCTAssertEqual(try empty.reviewed().items, [.init(name: "Apple", amount: nil)])
        let tooMany = String(repeating: "1 egg\n", count: 101)
        var longReview = ShoppingDraft(recipe: try recipe(tooMany))
        XCTAssertTrue(longReview.exceedsRecipeLimit)
        XCTAssertFalse(longReview.canAddItem)
        longReview.addItem()
        XCTAssertThrowsError(try longReview.reviewed()) { XCTAssertEqual($0 as? ShoppingDraft.Failure, .tooMany) }
    }
}
