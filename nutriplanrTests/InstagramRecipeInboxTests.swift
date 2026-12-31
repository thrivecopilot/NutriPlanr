import Foundation
import XCTest
@testable import nutriplanr

final class InstagramRecipeInboxTests: XCTestCase {
    private typealias Row = [String: Any]
    private let link = "https://www.instagram.com/reel/Synthetic_28/"
    private func bytes(_ json: Any) throws -> Data { try JSONSerialization.data(withJSONObject: json) }
    private func fields(_ url: String, caption: String = "") -> [Row] {
        [["label":"URL","href":url], ["label":"Caption","value":caption],
         ["title":"Owner","dict":[["dict":[["label":"URL","value":"https://instagram.com/p/NotTheSource/"]]]]]]
    }
    private func collection(_ name: String, members: [[Row]]) -> Row {
        ["label_values":[["label":"Name","value":name],["title":"Media","dict":members.map { ["dict":$0] }]]]
    }
    func testCopiedLinkIsCanonicalAndDiscardsTracking() throws {
        let draft = try XCTUnwrap(InstagramRecipeImport.copied(" \nhttps://instagram.com/reel/Synthetic_28?igsh=token#fragment ").first?.entries.first)
        XCTAssertEqual(draft.source.absoluteString, link)
        XCTAssertEqual(draft.id, "Synthetic_28")
        XCTAssertTrue(draft.folders.isEmpty)
        XCTAssertEqual(draft.ingredients, "")
    }
    func testOnlyUnambiguousPermalinksAreAccepted() {
        for text in ["http://instagram.com/p/A/", "https://instagram.com.example/p/A/", "https://user@instagram.com/p/A/",
                     "https://instagram.com:444/p/A/", "https://instagram.com/account/", "https://instagram.com/share/reel/A/",
                     "https://instagram.com/p/A/extra", "https://instagram.com//p/A/", "https://instagram.com/p/a%2Fb/",
                     "https://instagram.com/p/a.b/", "https://example.com/p/A/"] {
            XCTAssertNil(InstagramRecipeImport.permalink(text), text)
        }
    }
    func testModernFolderMembershipIsExplicitAndNeverCrossesOwnersOrFolders() throws {
        let one = fields(link, caption: "Original prose\nIngredients:\n1 cup rice\n½ tsp salt\n\nDirections:\n1. Mix.")
        let two = fields("https://instagram.com/p/SecondFixture/")
        let data = try bytes([collection("Weeknight", members: [one, one]),
                              collection("Weekend", members: [one, two]),
                              collection("Empty", members: [])])
        let groups = try InstagramRecipeImport.decode(data, filename: "saved_collections.json")
        XCTAssertEqual(groups.map(\.name), ["Weeknight", "Weekend", "Empty"])
        XCTAssertEqual(groups.map { $0.entries.count }, [1, 2, 0])
        XCTAssertEqual(groups[0].entries.first?.folders, ["Weeknight"])
        XCTAssertEqual(groups[0].entries.first?.ingredients, "1 cup rice\n½ tsp salt")
        XCTAssertFalse(groups.flatMap(\.entries).contains { $0.id == "NotTheSource" })
    }
    func testFlatModernSingleAndLegacySavedPostsDoNotInventFolders() throws {
        let record: Row = ["label_values":fields(link)]
        let legacy: Row = ["saved_saved_media":[["title":"Original account","string_map_data":["Saved on":["href":link]]]]]
        for data in [try bytes(record), try bytes([record]), try bytes(legacy)] {
            let groups = try InstagramRecipeImport.decode(data, filename: "saved_posts.json")
            XCTAssertEqual(groups.count, 1)
            XCTAssertEqual(groups[0].entries.first?.source.absoluteString, link)
            XCTAssertEqual(groups[0].entries.first?.folders, [])
        }
    }
    func testUnsupportedInputDoesNotWalkUnrelatedRecords() throws {
        let nested: Row = ["label_values":[["title":"Owner","dict":fields(link)]]]
        for data in [Data("{}".utf8), Data("invalid".utf8), try bytes([nested]), try bytes(["messages":[["href":link]]])] {
            XCTAssertThrowsError(try InstagramRecipeImport.decode(data, filename: "saved_posts.json"))
        }
        for filename in ["message_1.json", "archive.zip", "saved_posts.html"] {
            XCTAssertThrowsError(try InstagramRecipeImport.decode(try bytes([["label_values":fields(link)]]), filename: filename))
        }
        XCTAssertThrowsError(try InstagramRecipeImport.decode(Data(repeating: 0, count: InstagramRecipeImport.maxBytes + 1), filename: "saved_posts.json"))
    }
    func testPartialFileReportsUnsupportedRowsInsteadOfInventingDrafts() throws {
        let groups = try InstagramRecipeImport.decode(try bytes([["label_values":fields(link)], ["unknown":1]]),
                                                      filename: "saved_posts.json")
        XCTAssertEqual(groups[0].entries.count, 1); XCTAssertEqual(groups[0].skipped, 1)
    }
    func testSuggestionsDoNotGuessOrTreatNumberedStepsAsIngredients() {
        XCTAssertEqual(InstagramRecipeImport.ingredientSuggestions("Ingredients:\r\n- 1 tbsp oil\r\n* 2 cups oats"), "1 tbsp oil\n2 cups oats")
        XCTAssertEqual(InstagramRecipeImport.ingredientSuggestions("Ingredients:\n-1 cup beans"), "")
        XCTAssertEqual(InstagramRecipeImport.ingredientSuggestions("A recipe uses 2 eggs."), "")
        XCTAssertEqual(InstagramRecipeImport.ingredientSuggestions("Ingredients:\n• 1 1/2 cups beans\n2. Stir gently."), "1 1/2 cups beans")
        XCTAssertEqual(InstagramRecipeImport.ingredientSuggestions("Ingredients:\nSee full recipe at https://example.org"), "")
    }
    func testSelectedFileEntryReadsAnActualCollectionJSONFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("saved_collections.json")
        try bytes([collection("Batch cook", members: [fields(link)])]).write(to: file)
        let batch = try InstagramRecipeImport.readFile(file)
        XCTAssertEqual(batch.first?.name, "Batch cook")
        XCTAssertEqual(batch.first?.entries.first?.source.absoluteString, link)
    }
    func testSelectionPersistenceIsolationEditsAndDeletion() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let a = InstagramDraftStore(directory: root, profileID: UUID())
        let b = InstagramDraftStore(directory: root, profileID: UUID())
        let batch = try InstagramRecipeImport.decode(try bytes([collection("A", members: [fields(link),fields("https://instagram.com/p/NotSelected/")])]), filename: "saved_collections.json")
        XCTAssertTrue(try a.load().isEmpty)
        let selected = batch[0].entries[0]
        try a.add([selected])
        var edited = selected; edited.title = "Personal bowl"; edited.ingredients = "1 cup cooked beans"
        try a.edit(selected, to: edited)
        var repeatSave = selected; repeatSave.folders = ["B"]
        try a.add([repeatSave, repeatSave])
        let saved = try XCTUnwrap(a.load().first)
        XCTAssertEqual(try a.load().count, 1); XCTAssertEqual(saved.folders, ["A", "B"])
        XCTAssertEqual(saved.title, edited.title); XCTAssertEqual(saved.ingredients, edited.ingredients)
        XCTAssertTrue(try b.load().isEmpty)
        XCTAssertThrowsError(try a.edit(selected, to: nil))
        try a.edit(saved, to: nil); XCTAssertTrue(try a.load().isEmpty)
    }
    func testEditedTextErrorsIdentifyFieldsAndPreserveOriginalAtUTF8ByteLimits() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let store = InstagramDraftStore(directory: root, profileID: UUID())
        let original = try XCTUnwrap(InstagramRecipeImport.copied(link).first?.entries.first)
        try store.add([original])
        let file = root.appendingPathComponent(store.profileID.uuidString + ".json")
        let originalBytes = try Data(contentsOf: file)

        let invalid: [(WritableKeyPath<InstagramDraft, String>, String, InstagramInboxError, String)] = [
            (\.title, String(repeating: "a", count: 301), .nameTooLong, "Recipe name"),
            (\.title, String(repeating: "🍎", count: 76), .nameTooLong, "Recipe name"),
            (\.ingredients, String(repeating: "é", count: 3001), .ingredientsTooLong, "Ingredients and amounts"),
            (\.method, String(repeating: "🍎", count: 1501), .notesTooLong, "Preparation notes")
        ]
        for (field, value, expected, fieldName) in invalid {
            var proposed = original
            proposed[keyPath: field] = value
            XCTAssertFalse(proposed.valid)
            XCTAssertThrowsError(try store.edit(original, to: proposed)) { error in
                XCTAssertEqual(error as? InstagramInboxError, expected)
                XCTAssertTrue(error.localizedDescription.contains(fieldName))
                XCTAssertTrue(error.localizedDescription.contains("UTF-8 bytes"))
                XCTAssertFalse(error.localizedDescription.contains("remove drafts"))
            }
            XCTAssertEqual(try store.load(), [original])
            XCTAssertEqual(try Data(contentsOf: file), originalBytes)
        }

        var corrected = original
        corrected.title = String(repeating: "🍎", count: 75)
        corrected.ingredients = String(repeating: "é", count: 3000)
        corrected.method = String(repeating: "🍎", count: 1500)
        XCTAssertEqual(corrected.title.utf8.count, 300)
        XCTAssertEqual(corrected.ingredients.utf8.count, 6000)
        XCTAssertEqual(corrected.method.utf8.count, 6000)
        XCTAssertTrue(corrected.valid)
        try store.edit(original, to: corrected)
        XCTAssertEqual(try store.load(), [corrected])
    }

    func testCorruptStoreIsNotOverwrittenAndWrongOwnerIsNotLoaded() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let a = InstagramDraftStore(directory: root, profileID: UUID()), b = InstagramDraftStore(directory: root, profileID: UUID())
        try a.add(InstagramRecipeImport.copied(link)[0].entries)
        let p = root.appendingPathComponent(a.profileID.uuidString + ".json"), q = root.appendingPathComponent(b.profileID.uuidString + ".json")
        try fm.copyItem(at: p, to: q); XCTAssertThrowsError(try b.load())
        let bad = Data("unreadable".utf8); try bad.write(to: p)
        XCTAssertThrowsError(try a.add([])); XCTAssertEqual(try Data(contentsOf: p), bad)
    }
}
