import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A bookmark and the few fields a person actually reviewed. No HTML, method, picture, or nutrition.
struct WebRecipeDraft: Identifiable, Equatable, Codable {
    let id: UUID
    let source: String
    let originalName: String
    let attribution: String
    var title: String
    var yieldText: String
    var ingredients: String
    var notes: String

    init(source: String, name: String = "", attribution: String = "", yield: String = "", ingredients: [String] = []) {
        id = UUID(); self.source = source; originalName = name; self.attribution = attribution
        title = name; yieldText = yield; self.ingredients = ingredients.joined(separator: "\n"); notes = ""
    }

    var valid: Bool {
        WebRecipeImport.source(source) == source && !source.isEmpty && title.utf8.count <= 300 &&
        originalName.utf8.count <= 300 && attribution.utf8.count <= 500 && yieldText.utf8.count <= 300 &&
        ingredients.utf8.count <= 6000 && notes.utf8.count <= 6000
    }

    func matchesSource(_ other: Self) -> Bool { source == other.source && originalName == other.originalName }
    var displayName: String { title.isEmpty ? source : title }
}

enum WebRecipeFailure: Error, LocalizedError {
    case source, large, unsupported, stale, duplicate, invalid, unreadable
    var errorDescription: String? {
        switch self {
        case .source: return "Enter the public HTTPS source page without login details, tracking parameters, or a fragment."
        case .large: return "This page is too large to import. Use manual entry instead."
        case .unsupported: return "No supported recipe metadata was found. You can enter a draft manually."
        case .stale: return "This draft changed. Return to the saved list and reopen it."
        case .duplicate: return "This recipe is already saved. Open the existing draft; your edits have not changed."
        case .invalid: return "Use a name and yield under 301 bytes, and ingredients and notes under 6,001 bytes each."
        case .unreadable: return "Could not read the local recipe drafts. No drafts were replaced."
        }
    }
}

enum WebRecipeImport {
    static let maxBytes = 512 * 1024

    // This value is provenance, never a request target. Do not save query tokens from shared links.
    static func source(_ text: String) -> String? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.count <= 2048, !input.contains(where: { $0.isWhitespace || $0 == "\\" }),
              let parts = URLComponents(string: input), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil,
              let host = parts.host?.lowercased(), host.contains("."), !host.hasSuffix(".local"),
              !host.hasSuffix(".localhost"), !host.hasSuffix(".internal"),
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0.first != "-" && $0.last != "-" && $0.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 } }),
              let last = host.split(separator: ".").last, last.utf8.allSatisfy({ (97...122).contains($0) }),
              var normalized = URLComponents(string: input) else { return nil }
        normalized.scheme = "https"; normalized.host = host
        return normalized.string
    }

    static func file(_ url: URL, page: String) throws -> [WebRecipeDraft] {
        #if os(iOS) || os(macOS)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        return try parse(data, page: page)
    }

    static func parse(_ data: Data, page: String) throws -> [WebRecipeDraft] {
        let supplied = page.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedPage = source(supplied)
        guard supplied.isEmpty || selectedPage != nil else { throw WebRecipeFailure.source }
        guard data.count <= maxBytes else { throw WebRecipeFailure.large }
        guard let raw = String(data: data, encoding: .utf8) else { throw WebRecipeFailure.unsupported }
        var docs: [Any] = []
        if let json = try? JSONSerialization.jsonObject(with: data) { docs = [json] }
        else {
            // Ignore comments and non-JSON scripts. Never execute HTML or follow embedded URLs.
            let scripts = try NSRegularExpression(pattern: #"<!--[\s\S]*?-->|<script\b([^>]{0,4096})>([\s\S]*?)</script\s*>"#, options: .caseInsensitive)
            let type = try NSRegularExpression(pattern: #"(?:^|\s)type\s*=\s*(?:"application/ld\+json"|'application/ld\+json'|application/ld\+json(?=\s|$))"#, options: .caseInsensitive)
            let ns = raw as NSString
            var excess = false
            scripts.enumerateMatches(in: raw, range: NSRange(location: 0, length: ns.length)) { match, _, stop in
                guard let match, match.range(at: 1).location != NSNotFound else { return }
                let attrs = ns.substring(with: match.range(at: 1))
                guard type.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)) != nil else { return }
                if docs.count >= 64 { excess = true; stop.pointee = true; return }
                if let json = try? JSONSerialization.jsonObject(with: Data(ns.substring(with: match.range(at: 2)).utf8)) { docs.append(json) }
            }
            if excess { throw WebRecipeFailure.large }
        }
        var output: [WebRecipeDraft] = [], count = 0
        func trimmed(_ value: Any?, _ max: Int) -> String? {
            guard let value = value as? String else { return nil }
            let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return !s.isEmpty && s.utf8.count <= max && !s.contains(where: { $0.isNewline }) ? s : nil
        }
        func visit(_ node: Any, depth: Int) throws {
            count += 1
            guard count <= 4096, depth <= 24, output.count <= 80 else { throw WebRecipeFailure.large }
            if let array = node as? [Any] { for item in array { try visit(item, depth: depth+1) }; return }
            guard let obj = node as? [String: Any] else { return }
            let types = (obj["@type"] as? [String]) ?? [obj["@type"] as? String ?? ""]
            if types.contains(where: { ["Recipe", "https://schema.org/Recipe", "http://schema.org/Recipe"].contains($0) }),
               let name = trimmed(obj["name"], 300) {
                let array = obj["recipeIngredient"] as? [Any] ?? []
                // Never silently truncate. A malformed ingredient field becomes manual-entry-only.
                let lines = array.compactMap { trimmed($0, 1000) }
                let ingredients = lines.count == array.count && lines.count <= 100 && lines.joined(separator: "\n").utf8.count <= 6000 ? lines : []
                let authors = (obj["author"] as? [Any]) ?? [obj["author"] as Any]
                let names = authors.compactMap { value in trimmed((value as? [String: Any])?["name"] ?? value, 500) }
                let by = names.joined(separator: ", ")
                let yields = obj["recipeYield"] as? [Any]
                let y = yields?.count == 1 ? yields?.first : obj["recipeYield"]
                let metadataURL = obj["url"] as? String ?? obj["mainEntityOfPage"] as? String ?? (obj["mainEntityOfPage"] as? [String: Any])?["@id"] as? String
                guard let address = selectedPage ?? metadataURL.flatMap(source) else { throw WebRecipeFailure.source }
                let draft = WebRecipeDraft(source: address, name: name, attribution: by.utf8.count <= 500 ? by : "",
                                           yield: trimmed(y, 300) ?? "", ingredients: ingredients)
                if output.contains(where: { $0.matchesSource(draft) }) { throw WebRecipeFailure.unsupported }
                output.append(draft)
            }
            // JSON-LD graph, plus schema.org ItemList/ListItem and WebPage wrappers.
            for key in ["@graph", "mainEntity", "itemListElement", "item"] {
                if let child = obj[key] { try visit(child, depth: depth+1) }
            }
        }
        for doc in docs { try visit(doc, depth: 0) }
        guard !output.isEmpty else { throw WebRecipeFailure.unsupported }
        return output
    }
}

struct WebRecipeDraftStore {
    let directory: URL
    let owner: UUID
    private var file: URL { directory.appendingPathComponent(owner.uuidString + ".json") }
    private struct Envelope: Codable { var version = 1; let owner: UUID; let drafts: [WebRecipeDraft] }
    static func local(owner: UUID) -> Self {
        .init(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("WebRecipeInbox-v1", isDirectory: true), owner: owner)
    }
    func load() throws -> [WebRecipeDraft] {
        let fd = open(file.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return [] }
            throw WebRecipeFailure.unreadable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let raw = try handle.read(upToCount: 4_000_001) ?? Data()
        guard raw.count <= 4_000_000, let env = try? JSONDecoder().decode(Envelope.self, from: raw),
              env.version == 1, env.owner == owner, env.drafts.count <= 250, env.drafts.allSatisfy(\.valid),
              Set(env.drafts.map(\.id)).count == env.drafts.count else { throw WebRecipeFailure.unreadable }
        return env.drafts
    }
    func save(_ value: WebRecipeDraft?, replacing original: WebRecipeDraft?) throws {
        var all = try load()
        if let value, !value.valid { throw WebRecipeFailure.invalid }
        if let original {
            guard let index = all.firstIndex(of: original) else { throw WebRecipeFailure.stale }
            if let value {
                guard value.id == original.id, value.matchesSource(original), value.attribution == original.attribution else { throw WebRecipeFailure.stale }
                all[index] = value
            } else { all.remove(at: index) }
        } else if let value {
            guard !all.contains(where: { $0.matchesSource(value) || $0.id == value.id }) else { throw WebRecipeFailure.duplicate }
            all.append(value)
        } else { throw WebRecipeFailure.stale }
        let data = try JSONEncoder().encode(Envelope(owner: owner, drafts: all))
        guard all.count <= 250, data.count <= 4_000_000 else { throw WebRecipeFailure.large }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if canImport(Darwin)
        var root = directory, attrs = URLResourceValues()
        attrs.isExcludedFromBackup = true
        try root.setResourceValues(attrs)
        #endif
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }
}
