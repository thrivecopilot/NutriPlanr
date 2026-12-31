#if DEBUG
import Foundation
import Testing
@testable import nutriplanr

struct ShoppingDraftTests {
    private func makeDraft(_ names: [String] = ["Chickpeas", "Rice"]) -> ShoppingDraft {
        ShoppingDraft(rows: names.map {
            .init(id: .init(ingredientID: UUID(), note: "private prep note", unknownRecipeID: nil, unknownLineID: nil),
                  name: $0, preparationState: "Drained", note: "private prep note", recipeGrams: 275)
        })
    }

    @Test func noConsentOrAllPantryProducesNoExport() {
        let draft = makeDraft()
        #expect(throws: ShoppingDraft.Failure.empty) { try draft.reviewed() }
    }
    @Test func selectingAndRenamingExportsOnlyReviewedFieldsAndNoInferredAmount() throws {
        var draft = makeDraft()
        draft.candidates[0].selected = true
        draft.candidates[0].shoppingName = "  Canned chickpeas  "
        let reviewed = try draft.reviewed()
        #expect(reviewed.items == [.init(name: "Canned chickpeas", amount: nil)])
        let data = try JSONEncoder().encode(reviewed)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(root.keys) == ["version", "source", "items"])
        #expect(root["source"] as? String == "sample")
        let items = try #require(root["items"] as? [[String: String]])
        #expect(items == [["name": "Canned chickpeas"]])
        #expect(reviewed.text.contains("amount not set"))
        for privateField in ["Rice", "275", "Drained", "private prep note"] {
            #expect(!reviewed.text.contains(privateField))
            #expect(!String(decoding: data, as: UTF8.self).contains(privateField))
        }
    }
    @Test func exactPurchaseCountAndFrozenPreview() throws {
        var draft = makeDraft()
        draft.candidates[0].selected = true
        draft.candidates[0].countText = "2"
        draft.candidates[0].unit = .package
        let first = try draft.reviewed()
        #expect(first.items[0].amount == .init(quantity: 2, unit: .package))
        #expect(first.text.contains("2 packages"))
        draft.candidates[0].selected = false
        draft.candidates[1].selected = true
        #expect(try draft.reviewed().items.map(\.name) == ["Rice"])
        #expect(first.items.map(\.name) == ["Chickpeas"])
    }
    @Test func invalidInputCannotTurnIntoOneEachOrAPartialList() {
        var draft = makeDraft()
        draft.candidates[0].selected = true
        draft.candidates[1].selected = true
        for bad in ["0", "-1", "1.5", "1e2", "2 cans", "1000", "9999999999999999999999"] {
            draft.candidates[1].countText = bad
            #expect(throws: ShoppingDraft.Failure.invalidCount) { try draft.reviewed() }
        }
    }
    @Test func duplicateUnknownFormsRequireShopperDecision() throws {
        var draft = makeDraft(["Black beans", " BLACK   BEANS "])
        for i in draft.candidates.indices { draft.candidates[i].selected = true }
        #expect(throws: ShoppingDraft.Failure.duplicateName) { try draft.reviewed() }
        draft.candidates[1].shoppingName = "Dry black beans"
        #expect(try draft.reviewed().items.count == 2)
    }
    @Test func emptyInvalidAndExcessiveNamesAreRejected() {
        var draft = makeDraft()
        draft.candidates[0].selected = true
        for bad in ["  ", "one\ntwo", "one\u{0000}two", String(repeating: "a", count: 121)] {
            draft.candidates[0].shoppingName = bad
            #expect(throws: ShoppingDraft.Failure.invalidName) { try draft.reviewed() }
        }
        var many = makeDraft((0..<101).map { "Item \($0)" })
        for i in many.candidates.indices { many.candidates[i].selected = true }
        #expect(throws: ShoppingDraft.Failure.tooMany) { try many.reviewed() }
    }
}
#endif
