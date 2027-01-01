#if DEBUG
import XCTest
@testable import nutriplanr

final class RecipeDiscoveryTests: XCTestCase {
    private let bowl = DemoRecipeSources.rows[0]
    private let riceSoup = DemoRecipeSources.rows[1]
    private let ginger = DemoRecipeSources.rows[2]
    private func query(_ k: String = "", _ i: String = "") throws -> DiscoveryQuery {
        try XCTUnwrap(DiscoveryQuery(keyword: k, ingredient: i))
    }

    func testQueryValidationAndMinimalRequest() async throws {
        XCTAssertNil(DiscoveryQuery(keyword: " ", ingredient: ""))
        XCTAssertNil(DiscoveryQuery(keyword: "?", ingredient: ""))
        XCTAssertNil(DiscoveryQuery(keyword: "rice\nbeans", ingredient: ""))
        XCTAssertNil(DiscoveryQuery(keyword: String(repeating: "é", count: 81), ingredient: ""))
        let q = try query("  Lemon   rice  ", " chIckpeas ")
        let transport = InspectTransport(rows: [bowl])
        let result = try await RecipeDiscoveryProvider(transport: transport).search(q)
        XCTAssertEqual(result, [bowl])
        let packet = await transport.packet
        let fields = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(packet))
        XCTAssertEqual(fields, ["keyword": "Lemon rice", "ingredient": "chIckpeas"])
    }

    func testTitleIngredientIntersectionNormalizationAndNoMatch() async throws {
        let provider = RecipeDiscoveryProvider(transport: DemoDiscoveryBackend(delay: 0))
        let trials = [("sOúp", "", [riceSoup, ginger]), ("", "rice", [bowl, riceSoup]),
                      ("soup", "rice", [riceSoup]), ("", "onion ginger", [ginger]),
                      ("ginger", "rice", []), ("", "ice", [])]
        for (k, i, expected) in trials {
            let r = try await provider.search(query(k, i))
            XCTAssertEqual(r, expected)
        }
    }

    func testBackendRejectsExtraOrInvalidFields() async throws {
        let backend = DemoDiscoveryBackend(delay: 0)
        let payloads = [
            #"{"keyword":"rice","ingredient":"","profile":"synthetic"}"#,
            #"{"keyword":"","ingredient":""}"#, #"{"keyword":"rice"}"#,
            #"{"keyword":true,"ingredient":"rice"}"#]
        for p in payloads {
            do { _ = try await backend.send(Data(p.utf8)); XCTFail("Unexpected accepted packet") }
            catch DiscoveryFailure.invalidRequest {}
        }
    }

    func testUnrecognizedSourceIsRejectedAndDuplicateCannotCreateExtraResult() async throws {
        let bad = DiscoveryHit(id: bowl.id, title: bowl.title, ingredients: bowl.ingredients,
                               attribution: bowl.attribution, source: "https://invalid.example/")
        let good = try await RecipeDiscoveryProvider(transport: InspectTransport(rows: [bad, bowl, bowl]))
            .search(query("bowl"))
        XCTAssertEqual(good, [bowl])
        do {
            _ = try await RecipeDiscoveryProvider(transport: InspectTransport(rows: [bad])).search(query("bowl"))
            XCTFail("Invalid-only packet should not look like an empty search")
        } catch DiscoveryFailure.invalidResponse {}
    }

    @MainActor func testExplicitSubmitLoadingRetryEmptyAndReset() async throws {
        let search = RecipeDiscoverySearch(transport: DemoDiscoveryBackend(failNext: true, delay: 0))
        XCTAssertEqual(search.phase, .idle)
        XCTAssertNil(search.retry())
        let first = search.submit(try query("bowl"))
        XCTAssertEqual(search.phase, .loading)
        await first.value
        XCTAssertEqual(search.phase, .failed)
        let retry = try XCTUnwrap(search.retry())
        await retry.value
        XCTAssertEqual(search.phase, .results([bowl]))
        await search.submit(try query("missing")).value
        XCTAssertEqual(search.phase, .empty)
        search.reset()
        XCTAssertEqual(search.phase, .idle)
        XCTAssertNil(search.retry())
    }

    @MainActor func testLateReplyCannotReplaceNewSearchOrUndoCancellation() async throws {
        let transport = DeferredTransport()
        let search = RecipeDiscoverySearch(transport: transport)
        let old = search.submit(try query("lemon"))
        await transport.waitForArrival()
        let newer = search.submit(try query("ginger"))
        await transport.waitForArrival()
        try await transport.reply("ginger", [ginger])
        await newer.value
        try await transport.reply("lemon", [bowl])
        await old.value
        XCTAssertEqual(search.phase, .results([ginger]))

        let cancelled = search.submit(try query("rice"))
        await transport.waitForArrival()
        search.reset()
        try await transport.reply("rice", [riceSoup])
        await cancelled.value
        XCTAssertEqual(search.phase, .idle)
    }
}

private actor InspectTransport: DiscoveryTransport {
    let rows: [DiscoveryHit]
    var packet: Data?
    init(rows: [DiscoveryHit]) { self.rows = rows }
    func send(_ request: Data) async throws -> Data {
        packet = request
        return try JSONEncoder().encode(rows)
    }
}

private actor DeferredTransport: DiscoveryTransport {
    private var waiting: [String: CheckedContinuation<Data, Error>] = [:]
    private var arrival: CheckedContinuation<Void, Never>?
    private var arrived = 0
    func send(_ request: Data) async throws -> Data {
        let fields = try JSONDecoder().decode([String: String].self, from: request)
        return try await withCheckedThrowingContinuation { continuation in
            waiting[fields["keyword"]!] = continuation
            if let arrival { self.arrival = nil; arrival.resume() } else { arrived += 1 }
        }
    }
    func waitForArrival() async {
        if arrived > 0 { arrived -= 1; return }
        await withCheckedContinuation { arrival = $0 }
    }
    func reply(_ keyword: String, _ rows: [DiscoveryHit]) throws {
        let continuation = try XCTUnwrap(waiting.removeValue(forKey: keyword))
        continuation.resume(returning: try JSONEncoder().encode(rows))
    }
}
#endif
