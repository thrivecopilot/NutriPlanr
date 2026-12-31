#if DEBUG
import Testing
@testable import nutriplanr

struct KrogerDemoReviewTests {
    private func review() -> KrogerDemoReview {
        .init(reviewed: .init(source: "recipe", items: [
            .init(name: "beans", amount: .init(quantity: 3, unit: .package)),
            .init(name: "rice", amount: nil), .init(name: "unmatched", amount: nil)]))
    }
    @Test func noSelectionOrUnresolvedBlocksAndNoCountsFromSource() {
        var model = review()
        #expect(model.entries() == nil)
        model.chooseStore(.first)
        model.rows[0].chosen = "DEMO-101"
        #expect(model.rows[0].count == "")
        model.rows[0].count = "2"
        #expect(model.entries() == nil)
        model.rows[1].skip = true
        model.rows[2].skip = true
        #expect(model.entries()?.first?.count == 2)
        let firstAdd = model.simulateAdd()
        let secondAdd = model.simulateAdd()
        #expect(firstAdd)
        #expect(!secondAdd)
    }
    @Test func unavailableCannotEnterCartAndStoreChangeRevokesDecisions() {
        var model = review()
        model.chooseStore(.first)
        model.rows[0].skip = true
        model.rows[2].skip = true
        model.rows[1].chosen = "DEMO-201"
        model.rows[1].count = "1"
        #expect(model.entries() == nil)
        model.chooseStore(.second)
        #expect(model.rows.allSatisfy { $0.chosen == nil && $0.count.isEmpty && !$0.skip })
        model.rows[0].skip = true
        model.rows[2].skip = true
        model.rows[1].chosen = "DEMO-201"
        model.rows[1].count = "1"
        #expect(model.entries()?.first?.product.id == "DEMO-201")
    }
    @Test func invalidCountsAndDuplicatesDoNotMutate() {
        var model = KrogerDemoReview(reviewed: .init(source: "recipe", items: [
            .init(name: "beans", amount: nil), .init(name: "chickpeas", amount: nil)]))
        model.chooseStore(.first)
        for i in model.rows.indices {
            model.rows[i].chosen = "DEMO-102"; model.rows[i].count = "1"
        }
        #expect(model.entries() == nil)
        model.rows[1].skip = true
        for invalid in ["", "0", "-1", "2.5", "1000", "1e2"] {
            model.rows[0].count = invalid
            let added = model.simulateAdd()
            #expect(!added)
        }
    }
}
#endif
