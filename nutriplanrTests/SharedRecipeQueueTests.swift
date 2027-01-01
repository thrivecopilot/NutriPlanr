import XCTest
@testable import nutriplanr

final class SharedRecipeQueueTests: XCTestCase {
    private var root: URL!
    private var queue: SharedRecipeQueue { .init(directory: root.appendingPathComponent("shared")) }
    private let url = "https://instagram.com/p/Queue_A-1/?tracking=omitted#unused"
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    func testQueuePersistsOnlyCanonicalLinkAndReceiptNoProfileWrite() throws {
        XCTAssertTrue(try queue.enqueue(url))
        let fresh = SharedRecipeQueue(directory: queue.directory)
        let rows = try fresh.pending()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.source.absoluteString, "https://www.instagram.com/p/Queue_A-1/")
        let bytes = try Data(contentsOf: fresh.directory.appendingPathComponent("links-v1.json"))
        let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let links = try XCTUnwrap(envelope["links"] as? [[String: Any]])
        XCTAssertEqual(Set(links[0].keys), ["id", "source"])
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("tracking"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("profiles").path))
        XCTAssertEqual(try fresh.pending(), rows) // viewing/dismissing never consumes
    }

    func testOnlyExplicitSingleSupportedLink() throws {
        for value in ["", "https://instagram.com/collection/X", "https://instagram.com/share/reel/abc",
                      "http://instagram.com/p/abc", "file:///tmp/a", "https://instagram.com.example/p/abc",
                      "https://instagram.com@host.test/p/abc", "https://www.instagram.com:8443/p/abc",
                      "https://instagram.com/p/a%2Fb", "https://instagram.com/p/abc?x=1 https://instagram.com/p/def",
                      "recipe: https://instagram.com/p/a", "https://instagram.com/p/" + String(repeating:"a", count:65),
                      url + String(repeating: "x", count: 2100)] {
            XCTAssertThrowsError(try queue.enqueue(value), value)
        }
        XCTAssertEqual(try queue.pending(), [])
        for type in ["p", "reel", "tv"] {
            let raw = " \nhttps://instagram.com/\(type)/CaseX1/?tracking=1 \n"
            XCTAssertEqual(SharedRecipeLink.canonical(raw), InstagramRecipeImport.permalink(raw))
            XCTAssertNotNil(SharedRecipeLink.canonical(raw))
        }
    }

    func testGenericWebReceiptUsesFullSourceAndExplicitCommit() throws {
        let first = "https://recipes.example/bowl"
        let second = "https://another.example/bowl"
        XCTAssertTrue(try queue.enqueue(first))
        XCTAssertTrue(try queue.enqueue(second))
        XCTAssertFalse(try queue.enqueue(first))
        let receipt = try XCTUnwrap(queue.pending().first)
        let profile = WebRecipeDraftStore(directory: root.appendingPathComponent("web"), owner: UUID())
        let other = WebRecipeDraftStore(directory: profile.directory, owner: UUID())
        XCTAssertTrue(try profile.load().isEmpty)
        XCTAssertThrowsError(try queue.finish(receipt) { throw WebRecipeFailure.invalid })
        XCTAssertEqual(try queue.pending().count, 2)
        var draft = WebRecipeDraft(source: first, name: "", ingredients: ["1 cup beans"])
        draft.title = "Owner's bowl"
        try queue.finish(receipt) { try profile.save(draft, replacing: nil) }
        XCTAssertEqual(try profile.load(), [draft])
        XCTAssertEqual(try other.load(), [])
        XCTAssertEqual(try queue.pending().map(\.source.absoluteString), [second])
        XCTAssertThrowsError(try queue.finish(receipt) { XCTFail("Stale receipt") })
    }

    func testUntrustedGenericLinkShapesRejected() {
        for raw in ["https://127.0.0.1/foo", "https://router.local/recipe", "https://a.internal/recipe", "https://bit.ly/abc",
                    "https://recipes.example/redirect/somewhere", "https://recipes.example/login", "https://recipes.example/a?token=123",
                    "https://recipes.example/a#private", "https://recipes.example/a%2Fb", "https://u:p@recipes.example/a",
                    "https://recipes.example:443/a", "https://recipes.example/../a"] {
            XCTAssertNil(SharedRecipeLink.canonical(raw), raw)
        }
        XCTAssertEqual(SharedRecipeLink.canonical("HTTPS://RECIPES.EXAMPLE/bowl")?.absoluteString, "https://recipes.example/bowl")
    }

    func testCapacityDeduplicationAndStaleReceipts() throws {
        XCTAssertTrue(try queue.enqueue(url))
        let old = try XCTUnwrap(queue.pending().first)
        XCTAssertFalse(try queue.enqueue("https://instagram.com/reel/Queue_A-1"))
        XCTAssertEqual(try queue.pending(), [old])
        for n in 1..<SharedRecipeQueue.capacity { try queue.enqueue("https://instagram.com/p/Capacity\(n)") }
        XCTAssertThrowsError(try queue.enqueue("https://instagram.com/p/Over"))
        XCTAssertFalse(try queue.enqueue(url)) // idempotent even while full
        try queue.finish(old)
        try queue.enqueue(url)
        let replacement = try XCTUnwrap(queue.pending().last)
        XCTAssertNotEqual(old.id, replacement.id)
        XCTAssertThrowsError(try queue.finish(old) { XCTFail("Stale receipt reached profile write") })
        XCTAssertEqual(try queue.pending().last, replacement)
    }

    func testCorruptOrOversizedQueueIsNotOverwritten() throws {
        try queue.enqueue(url)
        let file = queue.directory.appendingPathComponent("links-v1.json")
        for raw in [Data("broken".utf8), Data(repeating: 0, count: 17_000)] {
            try raw.write(to: file)
            XCTAssertThrowsError(try queue.pending())
            XCTAssertThrowsError(try queue.enqueue(url))
            XCTAssertEqual(try Data(contentsOf: file), raw)
        }
    }

    func testFailedProfileCommitDoesNotAcknowledgeAndConcurrentAccessIsRetryable() throws {
        try queue.enqueue(url)
        let receipt = try XCTUnwrap(queue.pending().first)
        let peer = SharedRecipeQueue(directory: queue.directory)
        XCTAssertThrowsError(try queue.finish(receipt) {
            XCTAssertThrowsError(try peer.enqueue("https://instagram.com/p/Peer")) { error in
                guard case SharedRecipeError.busy = error else { return XCTFail("Not a retryable lock") }
            }
            throw SharedRecipeError.unavailable
        })
        XCTAssertEqual(try peer.pending(), [receipt])
        XCTAssertTrue(try peer.enqueue("https://instagram.com/p/Peer"))
        try queue.finish(receipt)
        XCTAssertEqual(try peer.pending().map(\.source.lastPathComponent), ["Peer"])
    }

    func testInterruptedAcknowledgeRetryRetainsEditedProfileAndOtherProfileIsEmpty() throws {
        let store = InstagramDraftStore(directory: root.appendingPathComponent("profiles"), profileID: UUID())
        let other = InstagramDraftStore(directory: store.directory, profileID: UUID())
        try queue.enqueue(url)
        let receipt = try XCTUnwrap(queue.pending().first)
        let imported = try InstagramRecipeImport.copied(receipt.source.absoluteString)[0].entries
        // Simulate app killed after profile save but before acknowledgment.
        try store.add(imported)
        var edited = try XCTUnwrap(store.load().first)
        edited.title = "Synthetic meal"; edited.ingredients = "1 cup beans"; edited.method = "Owner note"
        try store.edit(imported[0], to: edited)
        try queue.finish(receipt) { try store.add(imported) }
        XCTAssertEqual(try store.load(), [edited])
        XCTAssertEqual(try other.load(), [])
        XCTAssertEqual(try queue.pending(), [])
    }
}
