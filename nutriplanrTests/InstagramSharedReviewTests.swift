import XCTest
@testable import nutriplanr

final class InstagramSharedReviewTests: XCTestCase {
    private var root: URL!
    private var queue: SharedRecipeQueue { .init(directory: root.appendingPathComponent("pending")) }
    private var owner = UUID()
    private var store: InstagramDraftStore { .init(directory: root.appendingPathComponent("drafts"), profileID: owner) }
    private let link = "https://www.instagram.com/p/SyntheticStaleShare/"
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        owner = UUID()
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func receipt() throws -> PendingRecipeLink {
        try queue.enqueue(link)
        return try XCTUnwrap(queue.pending().first)
    }

    private func edited() throws -> InstagramDraft {
        var draft = try InstagramRecipeImport.copied(link)[0].entries[0]
        draft.title = "Synthetic beans"; draft.ingredients = "1 cup beans"; draft.method = "Owner note"
        try store.add([draft])
        return draft
    }

    private func assertStale(_ item: PendingRecipeLink, reviewed: InstagramDraft?, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertThrowsError(try queue.finishInstagramReview(item, in: store, reviewed: reviewed), file: file, line: line) { error in
            XCTAssertEqual(error as? InstagramSharedReviewError, .draftChanged, file: file, line: line)
        }
        XCTAssertEqual(try queue.pending(), [item], file: file, line: line)
    }

    func testReviewedExistingDeletedKeepsReceiptAndDoesNotRecreate() throws {
        let previous = try edited()
        let item = try receipt()
        try store.edit(previous, to: nil)
        try assertStale(item, reviewed: previous)
        XCTAssertEqual(try store.load(), [])
        // Explicitly refreshed absence is a different user choice.
        try queue.finishInstagramReview(item, in: store, reviewed: nil)
        let draft = try XCTUnwrap(store.load().first)
        XCTAssertEqual(draft.id, previous.id)
        XCTAssertEqual(draft.ingredients, "")
        XCTAssertEqual(try store.load().count, 1)
        XCTAssertEqual(try queue.pending(), [])
    }

    func testReviewedExistingEditedKeepsUpdatedDraftAndReceiptUntilRefreshed() throws {
        let previous = try edited()
        let item = try receipt()
        var updated = previous; updated.ingredients = "2 cups rice"; updated.method = "New note"
        try store.edit(previous, to: updated)
        try assertStale(item, reviewed: previous)
        XCTAssertEqual(try store.load(), [updated])
        try queue.finishInstagramReview(item, in: store, reviewed: updated)
        XCTAssertEqual(try store.load(), [updated])
        XCTAssertEqual(try queue.pending(), [])
    }

    func testReviewedAbsentThenAnotherPathSavesDraftRequiresFreshReview() throws {
        let item = try receipt()
        XCTAssertEqual(try store.load(), [])
        let saved = try edited()
        try assertStale(item, reviewed: nil)
        XCTAssertEqual(try store.load(), [saved])
        try queue.finishInstagramReview(item, in: store, reviewed: saved)
        XCTAssertEqual(try store.load(), [saved])
        XCTAssertEqual(try queue.pending(), [])
    }

    func testUnchangedExistingNoOpAndOtherProfileUnchanged() throws {
        let previous = try edited()
        let other = InstagramDraftStore(directory: store.directory, profileID: UUID())
        let item = try receipt()
        let before = try Data(contentsOf: store.directory.appendingPathComponent(owner.uuidString + ".json"))
        XCTAssertEqual(try queue.pending(), [item]) // cancellation/viewing is read-only
        try queue.finishInstagramReview(item, in: store, reviewed: previous)
        XCTAssertEqual(try Data(contentsOf: store.directory.appendingPathComponent(owner.uuidString + ".json")), before)
        XCTAssertEqual(try store.load(), [previous])
        XCTAssertEqual(try other.load(), [])
        XCTAssertEqual(try queue.pending(), [])
    }

    func testGenuineNewReceiptSavesOnceAndStaleReceiptCannotWrite() throws {
        let item = try receipt()
        try queue.finishInstagramReview(item, in: store, reviewed: nil)
        let draft = try XCTUnwrap(store.load().first)
        XCTAssertEqual(draft.source.absoluteString, link)
        XCTAssertEqual(draft.ingredients, "")
        XCTAssertEqual(try store.load(), [draft])
        XCTAssertEqual(try queue.pending(), [])
        try store.edit(draft, to: nil)
        XCTAssertThrowsError(try queue.finishInstagramReview(item, in: store, reviewed: nil))
        XCTAssertEqual(try store.load(), [])
    }

    func testExplicitDiscardAfterStaleReviewDoesNotMutateDrafts() throws {
        let item = try receipt()
        let saved = try edited()
        try assertStale(item, reviewed: nil)
        try queue.finish(item) // explicit discard, unlike cancellation
        XCTAssertEqual(try store.load(), [saved])
        XCTAssertEqual(try queue.pending(), [])
    }

    func testUnreadableStorePreventsAcknowledgingAndLeavesBytesIntact() throws {
        _ = try edited()
        let item = try receipt()
        let file = store.directory.appendingPathComponent(owner.uuidString + ".json")
        let broken = Data("invalid synthetic store".utf8)
        try broken.write(to: file)
        XCTAssertThrowsError(try queue.finishInstagramReview(item, in: store, reviewed: nil))
        XCTAssertEqual(try Data(contentsOf: file), broken)
        XCTAssertEqual(try queue.pending(), [item])
    }
}
