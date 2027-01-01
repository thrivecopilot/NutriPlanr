#if DEBUG
import Foundation
import Observation

// No networking, account, profile, persistence or logging dependency. This is not a planner Recipe.
struct DiscoveryQuery: Equatable, Sendable, Encodable {
    let keyword: String
    let ingredient: String

    init?(keyword: String, ingredient: String) {
        guard let k = Self.clean(keyword), let i = Self.clean(ingredient),
              (!k.isEmpty || !i.isEmpty),
              (k.isEmpty || !Self.terms(k).isEmpty),
              (i.isEmpty || !Self.terms(i).isEmpty) else { return nil }
        self.keyword = k
        self.ingredient = i
    }

    private static func clean(_ value: String) -> String? {
        guard value.utf8.count <= 160,
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    fileprivate static func terms(_ value: String) -> [String] {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}

enum DiscoveryFailure: Error { case invalidRequest, invalidResponse, unavailable }

// An app-local source identifier identifies an ORIGINAL bundled demo source, not a web destination.
// Resolve it locally. No mock source URL is sent to the production URL importer.
struct DiscoveryHit: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let ingredients: [String]
    let attribution: String
    let source: String
}

protocol DiscoveryTransport: Sendable {
    func send(_ request: Data) async throws -> Data
}

struct RecipeDiscoveryProvider: Sendable {
    let transport: any DiscoveryTransport
    func search(_ query: DiscoveryQuery) async throws -> [DiscoveryHit] {
        let data = try await transport.send(JSONEncoder().encode(query))
        try Task.checkCancellation()
        guard data.count <= 64_000,
              let rows = try? JSONDecoder().decode([DiscoveryHit].self, from: data),
              rows.count <= 40 else { throw DiscoveryFailure.invalidResponse }
        var seen = Set<String>()
        let hits = rows.filter { row in
            // A demo backend must never supply an external link or substitute a source.
            guard let original = DemoRecipeSources.rows.first(where: { $0.id == row.id }),
                  row == original else { return false }
            return seen.insert(row.source).inserted
        }
        if !rows.isEmpty && hits.isEmpty { throw DiscoveryFailure.invalidResponse }
        return hits
    }
}

enum DemoRecipeSources {
    private static func make(_ id: String, _ title: String, _ ingredients: [String]) -> DiscoveryHit {
        .init(id: id, title: title, ingredients: ingredients, attribution: "NutriPlanr demo kitchen",
              source: "nutriplanr-demo://recipes/" + id)
    }
    static let rows = [
        make("lemon-rice-bowl", "Lemon rice bowl", ["rice", "chickpeas", "lemon"]),
        make("tomato-rice-soup", "Tomato rice soup", ["rice", "tomato", "onion"]),
        make("ginger-carrot-soup", "Ginger carrot soup", ["carrot", "ginger", "onion"])
    ]
}

// In-process stand-in for a future server: accepts the actual serialized two-field request.
// No fallback to an external provider. Failure injection is only for an explicit test launch.
actor DemoDiscoveryBackend: DiscoveryTransport {
    private var failNext: Bool
    private let delay: UInt64
    init(failNext: Bool = false, delay: UInt64 = 180_000_000) {
        self.failNext = failNext
        self.delay = delay
    }

    func send(_ request: Data) async throws -> Data {
        guard request.count <= 1024,
              let fields = try? JSONDecoder().decode([String: String].self, from: request),
              Set(fields.keys) == ["keyword", "ingredient"],
              let keyword = fields["keyword"], let ingredient = fields["ingredient"],
              let query = DiscoveryQuery(keyword: keyword, ingredient: ingredient)
        else { throw DiscoveryFailure.invalidRequest }
        try await Task.sleep(nanoseconds: delay)
        if failNext { failNext = false; throw DiscoveryFailure.unavailable }
        func includes(_ value: String, _ needle: String) -> Bool {
            let words = DiscoveryQuery.terms(value)
            return DiscoveryQuery.terms(needle).allSatisfy(words.contains)
        }
        let matches = DemoRecipeSources.rows.filter {
            includes($0.title, query.keyword) && includes($0.ingredients.joined(separator: " "), query.ingredient)
        }
        return try JSONEncoder().encode(matches)
    }
}

@MainActor @Observable
final class RecipeDiscoverySearch {
    enum Phase: Equatable { case idle, loading, results([DiscoveryHit]), empty, failed }
    private(set) var phase: Phase = .idle
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var lastQuery: DiscoveryQuery?
    private let provider: RecipeDiscoveryProvider

    init(transport: any DiscoveryTransport = DemoDiscoveryBackend()) { provider = .init(transport: transport) }

    @discardableResult func submit(_ query: DiscoveryQuery) -> Task<Void, Never> {
        reset()
        lastQuery = query
        phase = .loading
        let token = generation
        let task = Task { [provider, weak self] in
            do {
                let hits = try await provider.search(query)
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.phase = hits.isEmpty ? .empty : .results(hits)
            } catch {
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.phase = .failed
            }
        }
        pending = task
        return task
    }

    @discardableResult func retry() -> Task<Void, Never>? {
        guard phase == .failed, let lastQuery else { return nil }
        return submit(lastQuery)
    }

    func reset() { generation = UUID(); pending?.cancel(); pending = nil; lastQuery = nil; phase = .idle }
}
#endif
