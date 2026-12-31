#if DEBUG
import Foundation

/// Ephemeral edits to the displayed grocery list. Recipe amounts stay on-device and
/// are never initial purchase quantities. A new review starts with no selections.
struct ShoppingDraft {
    struct Candidate: Identifiable {
        let source: WeeklyGroceryList.Row
        var id: WeeklyGroceryList.Key { source.id }
        var selected = false
        var shoppingName: String
        var countText = ""
        var unit: CountUnit = .each
    }

    enum CountUnit: String, Codable, CaseIterable { case each, package }
    struct Amount: Codable, Equatable {
        let quantity: Int
        let unit: CountUnit
    }
    struct Item: Codable, Equatable {
        let name: String
        let amount: Amount?
    }
    /// Only this allowlist may be shared. The source is not a release catalog.
    struct Reviewed: Encodable, Equatable {
        let version = 1
        let source = "sample"
        let items: [Item]
        var text: String {
            (["NutriPlanr sample shopping list", "Review products and quantities before buying."] +
                items.map { item in
                    guard let amount = item.amount else { return "• \(item.name) — amount not set" }
                    let unit = amount.unit == .package && amount.quantity != 1 ? "packages" : amount.unit.rawValue
                    return "• \(item.name) — \(amount.quantity) \(unit)"
                }).joined(separator: "\n")
        }
    }
    enum Failure: Error, LocalizedError, Equatable {
        case empty, tooMany, invalidName, duplicateName, invalidCount
        var errorDescription: String? {
            switch self {
            case .empty: return "Select at least one item."
            case .tooMany: return "Review at most 100 items at a time."
            case .invalidName: return "Use a single-line shopping name, 1–120 bytes long, for each selected item."
            case .duplicateName: return "Two selected items have the same shopping name. Name their different purchase forms, or select one and enter the combined count yourself."
            case .invalidCount: return "Enter a whole number from 1 to 999 for each purchase count, or leave it blank."
            }
        }
    }

    var candidates: [Candidate]
    init(rows: [WeeklyGroceryList.Row]) {
        candidates = rows.map { Candidate(source: $0, shoppingName: $0.name) }
    }

    func reviewed() throws -> Reviewed {
        let selected = candidates.filter(\.selected)
        guard !selected.isEmpty else { throw Failure.empty }
        guard selected.count <= 100 else { throw Failure.tooMany }
        var names = Set<String>()
        let items = try selected.map { row -> Item in
            let name = row.shoppingName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.utf8.count <= 120,
                  !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else {
                throw Failure.invalidName
            }
            let canonical = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
            guard names.insert(canonical).inserted else { throw Failure.duplicateName }
            let raw = row.countText.trimmingCharacters(in: .whitespacesAndNewlines)
            var amount: Amount?
            if !raw.isEmpty {
                guard raw.utf8.allSatisfy({ (48...57).contains($0) }), let count = Int(raw), (1...999).contains(count) else {
                    throw Failure.invalidCount
                }
                amount = Amount(quantity: count, unit: row.unit)
            }
            return Item(name: name, amount: amount)
        }
        return Reviewed(items: items)
    }
}
#endif
