import Foundation

/// Ephemeral edits to the displayed grocery list. Recipe amounts stay on-device and
/// are never initial purchase quantities. A new review starts with no selections.
struct ShoppingDraft {
    struct Candidate: Identifiable {
        let id = UUID()
        let localTitle: String
        let localDetail: String?
        let localNote: String?
        var selected = false
        var shoppingName: String
        var countText = ""
        var unit: CountUnit? = nil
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
    enum Origin: String { case sample, recipe }
    /// Only this allowlist may be shared. Origin is generic, never a recipe identifier.
    struct Reviewed: Encodable, Equatable {
        let version = 1
        let source: String
        let items: [Item]
        var text: String {
            ([source == "sample" ? "NutriPlanr sample shopping list" : "NutriPlanr shopping list",
              "Review products and quantities before buying."] +
                items.map { item in
                    guard let amount = item.amount else { return "• \(item.name) — amount not set" }
                    let unit = amount.unit == .package && amount.quantity != 1 ? "packages" : amount.unit.rawValue
                    return "• \(item.name) — \(amount.quantity) \(unit)"
                }).joined(separator: "\n")
        }
    }
    enum Failure: Error, LocalizedError, Equatable {
        case empty, tooMany, invalidName, duplicateName, invalidCount, missingUnit
        var errorDescription: String? {
            switch self {
            case .empty: return "Select at least one item."
            case .tooMany: return "Review at most 100 items at a time."
            case .invalidName: return "Use a single-line shopping name, 1–120 bytes long, for each selected item."
            case .duplicateName: return "Two selected items have the same shopping name. Name their different purchase forms, or select one and enter the combined count yourself."
            case .invalidCount: return "Enter a whole number from 1 to 999 for each purchase count, or leave it blank."
            case .missingUnit: return "Choose each or package for every entered purchase count."
            }
        }
    }

    let origin: Origin
    let exceedsRecipeLimit: Bool
    var candidates: [Candidate]

    #if DEBUG
    init(rows: [WeeklyGroceryList.Row]) {
        origin = .sample
        exceedsRecipeLimit = false
        candidates = rows.map {
            Candidate(localTitle: $0.name,
                      localDetail: "Recipe uses \($0.recipeGrams.formatted()) g · \($0.preparationState ?? "Preparation not specified")",
                      localNote: $0.note, shoppingName: $0.name, unit: .each)
        }
    }
    #endif

    init(recipe: InstagramDraft) { self.init(recipeIngredients: recipe.ingredients) }

    init(recipeIngredients: String) {
        origin = .recipe
        // Never interpret an unstructured line as a purchase amount or a yield.
        // The full saved source stays visible on-device; no hidden truncation.
        let lines = recipeIngredients.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        exceedsRecipeLimit = lines.count > 100
        candidates = exceedsRecipeLimit ? [] : lines.map {
            Candidate(localTitle: $0, localDetail: "Recipe line · purchase amount unknown",
                      localNote: nil, shoppingName: Self.suggestName($0) ?? "")
        }
    }

    var canAddItem: Bool { origin == .recipe && !exceedsRecipeLimit && candidates.count < 100 }
    mutating func addItem() {
        guard canAddItem else { return }
        candidates.append(.init(localTitle: "Added item", localDetail: nil, localNote: nil,
                                selected: true, shoppingName: ""))
    }

    // Strip a recognizable leading recipe quantity and unit only as an editable
    // hint. Ambiguous text (e.g. "to taste", "2 cans", ranges, URLs) stays blank.
    // Even a recognized food name does not supply a purchase form or amount.
    static func suggestName(_ line: String) -> String? {
        let quantity = #"(?:[0-9]+(?:\.[0-9]+)?(?: [0-9]+/[0-9]+|/[0-9]+)?|[0-9]*[¼½¾⅓⅔⅛⅜⅝⅞])"#
        let prefix = #"^(?:[•*-]\s+)?"# + quantity + #"\s+"#
        let patterns = [
            prefix + #"(?:cups?|tbsp|tablespoons?|tsp|teaspoons?|g|grams?|kg|kilograms?|oz|ounces?|lb|pounds?|ml|milliliters?|l|liters?)\s+(?:of\s+)?([\p{L}]+(?: [\p{L}]+){0,5})$"#,
            prefix + #"([\p{L}]+)$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line) else { continue }
            let name = String(line[range])
            let incomplete = ["cup", "cups", "tbsp", "tablespoon", "tablespoons", "tsp", "teaspoon", "teaspoons",
                              "g", "gram", "grams", "kg", "kilogram", "kilograms", "oz", "ounce", "ounces",
                              "lb", "lbs", "pound", "pounds", "ml", "milliliter", "milliliters", "l", "liter", "liters",
                              "can", "cans", "package", "packages", "pack", "packs", "serving", "servings",
                              "pinch", "pinches", "handful", "handfuls", "piece", "pieces", "clove", "cloves"]
            guard name.utf8.count <= 120, !incomplete.contains(name.lowercased()) else { return nil }
            return name
        }
        return nil
    }

    func reviewed() throws -> Reviewed {
        guard !exceedsRecipeLimit else { throw Failure.tooMany }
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
                guard let unit = row.unit else { throw Failure.missingUnit }
                amount = Amount(quantity: count, unit: unit)
            }
            return Item(name: name, amount: amount)
        }
        return Reviewed(source: origin.rawValue, items: items)
    }
}
