import XCTest
@testable import nutriplanr

final class WebRecipeImportTests: XCTestCase {
    private let page = "https://recipes.example/test"
    private func parse(_ text: String, page: String? = nil) throws -> [WebRecipeDraft] {
        try WebRecipeImport.parse(Data(text.utf8), page: page ?? self.page)
    }
    private func withStores(_ body: (WebRecipeDraftStore, WebRecipeDraftStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(.init(directory: directory, owner: UUID()), .init(directory: directory, owner: UUID()))
    }

    func testOnlyRecipeScriptsAndAllowlistedFieldsAreKept() throws {
        let html = #"""
        <!-- <script type="application/ld+json">{"@type":"Recipe","name":"Comment"}</script> -->
        <script type="text/javascript">{"@type":"Recipe","name":"JS"}</script>
        <SCRIPT TYPE='application/ld+json'>{"@graph":[{"@type":"Person","name":"Skip"},{"@type":["Thing","Recipe"],"name":"Beans","recipeIngredient":["1 cup beans","salt to taste"],"recipeYield":"4 bowls","author":[{"name":"Example Author"},"Test Kitchen"],"nutrition":{"calories":"555"},"recipeInstructions":"Unstored instructions","image":"https://example.test/image.jpg"}]}</SCRIPT>
        """#
        let items = try parse(html)
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.source, page); XCTAssertEqual(item.title, "Beans"); XCTAssertEqual(item.yieldText,"4 bowls")
        XCTAssertEqual(item.attribution, "Example Author, Test Kitchen"); XCTAssertEqual(item.ingredients,"1 cup beans\nsalt to taste")
        let encoded = String(decoding: try JSONEncoder().encode(item), as: UTF8.self)
        for excluded in ["Unstored instructions", "image.jpg", "555", "Comment"] { XCTAssertFalse(encoded.contains(excluded)) }
    }

    func testExplicitMultiRecipeChoiceAndSourceWithoutTyping() throws {
        let raw = #"{"@type":"ItemList","itemListElement":[{"item":{"@type":"https://schema.org/Recipe","name":"Rice","url":"https://recipes.example/one","recipeYield":["2 bowls"]}},{"item":{"@type":"Recipe","name":"Bean","mainEntityOfPage":{"@id":"https://recipes.example/two"},"recipeYield":["4","cups"]}}]}"#
        let list = try parse(raw, page: "")
        XCTAssertEqual(list.map(\.title), ["Rice", "Bean"])
        XCTAssertEqual(list.map(\.source), ["https://recipes.example/one","https://recipes.example/two"])
        XCTAssertEqual(list.map(\.yieldText), ["2 bowls",""])
    }

    func testMalformedMissingAndAmbiguousMetadataOfferManualOnly() throws {
        for raw in ["{", "<p>No structured data</p>", #"{"@type":"Recipe","name":["A","B"]}"#,
                    #"[{"@type":"Recipe","name":"A"},{"@type":"Recipe","name":"A"}]"#] {
            XCTAssertThrowsError(try parse(raw))
        }
        let d = try XCTUnwrap(parse(#"{"@type":"Recipe","name":"Rice","recipeIngredient":["1 cup rice",{"text":"2 cups beans"}]}"#).first)
        XCTAssertTrue(d.ingredients.isEmpty); XCTAssertTrue(d.yieldText.isEmpty)
        XCTAssertThrowsError(try parse(#"{"@type":"Recipe","name":"Rice"}"#, page:""))
        XCTAssertThrowsError(try WebRecipeImport.parse(Data(repeating: 32, count: WebRecipeImport.maxBytes + 1), page: page))
        let manual = WebRecipeDraft(source: page)
        XCTAssertTrue(manual.valid); XCTAssertTrue(manual.ingredients.isEmpty)
    }

    func testOnlyHTTPSSourceWithoutLoginOrTrackingIsPersisted() {
        for bad in ["file:///tmp/data", "http://site.example/r", "https://u:p@site.example/r", "https://127.0.0.1/r",
                    "https://site.example/r?token=private", "https://site.example/r#member", "https://localhost/r"] {
            XCTAssertNil(WebRecipeImport.source(bad), bad)
        }
        XCTAssertEqual(WebRecipeImport.source(" HTTPS://RECIPES.EXAMPLE/test "), page)
    }

    func testExplicitSaveAndCancelDoNotOverwriteEditsOrOtherProfiles() throws {
        try withStores { store, other in
            let raw = #"{"@type":"Recipe","name":"Bowl","recipeIngredient":["1 cup rice"]}"#
            let first = try XCTUnwrap(parse(raw).first); try store.save(first, replacing: nil)
            var edited = first; edited.title = "My bowl"; edited.notes = "My note"; edited.ingredients = "2 cups beans"
            try store.save(edited, replacing: first)
            var abandoned = edited; abandoned.ingredients = "Unsaved"
            XCTAssertNotEqual(abandoned, try store.load().first)
            let incoming = try XCTUnwrap(parse(raw).first); XCTAssertTrue(incoming.matchesSource(edited))
            XCTAssertThrowsError(try store.save(incoming, replacing: nil))
            XCTAssertThrowsError(try store.save(first, replacing: first))
            XCTAssertThrowsError(try store.save(nil, replacing: first))
            XCTAssertEqual(try store.load(), [edited]); XCTAssertEqual(try other.load(), [])
            try store.save(nil, replacing: edited); XCTAssertEqual(try store.load(), [])
        }
    }

    func testCorruptStoreFailsClosedAndInvalidEditLeavesSavedDraftIntact() throws {
        try withStores { store, other in
            let d = WebRecipeDraft(source:page,name:"Test"); try store.save(d, replacing:nil)
            var oversized = d; oversized.notes = String(repeating:"🚲",count:1501)
            XCTAssertThrowsError(try store.save(oversized,replacing:d)); XCTAssertEqual(try store.load(),[d])
            let originalFile = store.directory.appendingPathComponent(store.owner.uuidString + ".json")
            let wrongOwnerFile = store.directory.appendingPathComponent(other.owner.uuidString + ".json")
            try FileManager.default.copyItem(at:originalFile,to:wrongOwnerFile)
            let before = try Data(contentsOf: wrongOwnerFile)
            XCTAssertThrowsError(try other.load()); XCTAssertThrowsError(try other.save(d,replacing:nil))
            XCTAssertEqual(try Data(contentsOf:wrongOwnerFile),before)
        }
    }

    func testShoppingNeverIncludesSourceMetadataOrInfersPackageCount() throws {
        let raw = #"{"@type":"Recipe","name":"Bean bowl","recipeIngredient":["2 cups beans","salt to taste"],"recipeYield":"4 servings","author":"Example Kitchen"}"#
        let d = try XCTUnwrap(parse(raw).first)
        var draft = ShoppingDraft(recipeIngredients:d.ingredients)
        XCTAssertEqual(draft.candidates.count,2); XCTAssertFalse(draft.candidates[0].selected)
        XCTAssertEqual(draft.candidates[0].shoppingName,"beans"); XCTAssertEqual(draft.candidates[1].shoppingName,"")
        XCTAssertThrowsError(try draft.reviewed())
        draft.candidates[0].selected = true
        XCTAssertNil(try draft.reviewed().items[0].amount)
        draft.candidates[0].countText="2"; XCTAssertThrowsError(try draft.reviewed())
        draft.candidates[0].unit = .package
        let review = try draft.reviewed()
        XCTAssertEqual(review.items,[.init(name:"beans",amount:.init(quantity:2,unit:.package))])
        for excluded in [page,"4 servings","Bean bowl","Example Kitchen","salt to taste"] { XCTAssertFalse(review.text.contains(excluded)) }
    }
}
