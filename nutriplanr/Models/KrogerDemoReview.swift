#if DEBUG
import Foundation

/// A local, deliberately synthetic preview. No merchant account, location
/// services, product API, credentials or network code exists in this model.
struct KrogerDemoReview {
    struct Product: Identifiable, Equatable {
        let id: String
        let title: String
        let package: String
        let available: Bool
    }
    struct Row: Identifiable {
        let id: Int
        let requested: ShoppingDraft.Item
        var chosen: String?
        var count = ""
        var skip = false
    }
    struct Entry: Equatable {
        let product: Product
        let count: Int
    }
    enum Store: String, CaseIterable {
        case first = "Ralphs demo store A"
        case second = "Ralphs demo store B"
    }

    private(set) var store: Store?
    var rows: [Row]
    private(set) var submitted = false

    init(reviewed: ShoppingDraft.Reviewed) {
        rows = reviewed.items.enumerated().map { Row(id: $0.offset, requested: $0.element, chosen: nil) }
    }

    mutating func chooseStore(_ store: Store?) {
        guard !submitted, self.store != store else { return }
        self.store = store
        // A product confirmed against another store is no longer a match.
        rows = rows.map { Row(id: $0.id, requested: $0.requested, chosen: nil) }
    }
    func matches(for row: Row) -> [Product] {
        guard let store else { return [] }
        let words = row.requested.name.lowercased()
            .split(whereSeparator: { !$0.isLetter })
        if words.contains("beans") || words.contains("chickpeas") {
            return [.init(id: "DEMO-101", title: "Demo canned beans", package: "15 oz can",
                          available: store == .first),
                    .init(id: "DEMO-102", title: "Demo dry beans", package: "1 lb bag", available: true)]
        }
        if words.contains("rice") || words.contains("grain") {
            return [.init(id: "DEMO-201", title: "Demo rice", package: "2 lb bag", available: store == .second)]
        }
        return []
    }
    func entries() -> [Entry]? {
        guard store != nil, !submitted else { return nil }
        var entries: [Entry] = []
        var used = Set<String>()
        for row in rows where !row.skip {
            guard let product = matches(for: row).first(where: { $0.id == row.chosen && $0.available }),
                  row.count.utf8.allSatisfy({ (48...57).contains($0) }),
                  let count = Int(row.count), (1...999).contains(count),
                  used.insert(product.id).inserted else { return nil }
            entries.append(.init(product: product, count: count))
        }
        return entries.isEmpty ? nil : entries
    }
    mutating func simulateAdd() -> Bool {
        guard entries() != nil else { return false }
        submitted = true
        return true
    }
}
#endif
