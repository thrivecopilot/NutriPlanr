import Foundation

// A personal research inbox, not RecipeCatalog input. No network calls or media.
enum InstagramInboxError: LocalizedError {
    case badLink, unsupportedFile, unsupportedLayout, tooLarge, unreadable, stale
    var errorDescription: String? {
        switch self {
        case .badLink: return "Use a full https Instagram post or reel link, not a profile, collection or shortened share link."
        case .unsupportedFile: return "Unzip the Saved export first. Choose only saved_collections.json or saved_posts.json."
        case .unsupportedLayout: return "No supported saved-post records were found. Try Copy link on the original post."
        case .tooLarge: return "This file or inbox exceeds its limit. Choose a smaller export date range or remove drafts."
        case .unreadable: return "The inbox could not be read or saved. Your existing drafts were not replaced."
        case .stale: return "This draft changed. Close it and reopen the current copy."
        }
    }
}

struct InstagramDraft: Codable, Identifiable, Equatable {
    let source: URL
    var id: String { source.lastPathComponent }
    var folders: [String]
    var title = ""
    var ingredients: String
    var method = ""
    var displayName: String { title.isEmpty ? "Instagram post · \(id)" : title }
    var valid: Bool {
        InstagramRecipeImport.permalink(source.absoluteString) == source &&
        folders.count <= 100 && folders.allSatisfy { !$0.isEmpty && $0.utf8.count <= 256 } &&
        title.utf8.count <= 300 && ingredients.utf8.count <= 6000 && method.utf8.count <= 6000
    }
}

/// Predict exactly what a selected post can change; the import sheet and store use
/// the same merge rule. An empty field in an existing draft may be intentional.
struct InstagramDraftImportPreview {
    let result: InstagramDraft
    let alreadySaved: Bool
    let addedFolders: [String]
    var changesInbox: Bool { !alreadySaved || !addedFolders.isEmpty }

    init(_ incoming: InstagramDraft, existing: InstagramDraft?) {
        alreadySaved = existing != nil
        guard var kept = existing else {
            result = incoming
            addedFolders = incoming.folders
            return
        }
        addedFolders = Set(incoming.folders).subtracting(kept.folders).sorted()
        if !addedFolders.isEmpty { kept.folders = Array(Set(kept.folders + addedFolders)).sorted() }
        result = kept
    }
}

struct InstagramReviewGroup: Identifiable {
    // Index, not the displayed folder name, distinguishes same-named collections.
    let id: Int
    let name: String
    let entries: [InstagramDraft]
    let skipped: Int
}

enum InstagramRecipeImport {
    static let maxBytes = 8 * 1024 * 1024
    static let maxRecords = 10_000
    static let allowedFiles = ["saved_posts.json", "saved_collections.json"]

    static func permalink(_ input: String) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.utf8.count <= 2048, let c = URLComponents(string: raw),
              c.scheme?.lowercased() == "https",
              ["instagram.com", "www.instagram.com"].contains(c.host?.lowercased() ?? ""),
              c.port == nil, c.user == nil, c.password == nil else { return nil }
        let path = c.percentEncodedPath
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, ["p", "reel", "tv"].contains(parts[0]), (1...64).contains(parts[1].utf8.count),
              parts[1].utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        let canonical = "/\(parts[0])/\(parts[1])"
        guard path == canonical || path == canonical + "/" else { return nil }
        return URL(string: "https://www.instagram.com\(canonical)/")
    }

    // English, explicitly marked, quantity-led ingredient lines only. Don't
    // silently infer an ingredient, serving, missing unit, step or nutrient.
    static func ingredientSuggestions(_ caption: String?) -> String {
        guard let caption, caption.utf8.count <= 24_000 else { return "" }
        var lines: [String] = [], inside = false
        for line in caption.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines) {
            let cleaned = line.trimmingCharacters(in: .whitespaces)
            if !inside {
                inside = ["ingredients", "ingredients:"].contains(cleaned.lowercased())
                continue
            }
            if cleaned.isEmpty { if !lines.isEmpty { break }; continue }
            let bullet = ["•", "- ", "* "].first { cleaned.hasPrefix($0) }
            let item = bullet.map { String(cleaned.dropFirst($0.count)).trimmingCharacters(in: .whitespaces) } ?? cleaned
            guard item.utf8.count <= 130, item.range(of: #"^(?:[0-9]+(?:\.[0-9]+)?(?: [0-9]+/[0-9]+|/[0-9]+)?|[0-9]*[¼½¾⅓⅔⅛⅜⅝⅞])\s+\p{L}"#, options: .regularExpression) != nil,
                  !item.contains("://"), !item.contains("@"), !item.contains("#"), !item.contains("!") else { break }
            lines.append(item)
            if lines.count == 30 { break }
        }
        return lines.joined(separator: "\n")
    }

    static func copied(_ input: String) throws -> [InstagramReviewGroup] {
        guard let url = permalink(input) else { throw InstagramInboxError.badLink }
        return [.init(id: 0, name: "Copied link", entries: [.init(source: url, folders: [], ingredients: "")], skipped: 0)]
    }

    static func readFile(_ url: URL) throws -> [InstagramReviewGroup] {
        guard allowedFiles.contains(url.lastPathComponent.lowercased()) else { throw InstagramInboxError.unsupportedFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65_536, maxBytes + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maxBytes else { throw InstagramInboxError.tooLarge }
        }
        return try decode(data, filename: url.lastPathComponent)
    }

    static func decode(_ data: Data, filename: String) throws -> [InstagramReviewGroup] {
        typealias Row = [String: Any]
        let file = filename.lowercased()
        guard allowedFiles.contains(file) else { throw InstagramInboxError.unsupportedFile }
        guard data.count <= maxBytes else { throw InstagramInboxError.tooLarge }
        guard let root = try? JSONSerialization.jsonObject(with: data) else { throw InstagramInboxError.unsupportedLayout }
        let isCollection = file == "saved_collections.json"
        let wrapper = root as? Row
        let wrapped = wrapper?[isCollection ? "saved_saved_collections" : "saved_saved_media"] as? [Any]
        guard let rows = (root as? [Any]) ?? wrapped ?? (wrapper?["label_values"] is [Any] ? wrapper.map { [$0] } : nil)
        else { throw InstagramInboxError.unsupportedLayout }
        guard rows.count <= maxRecords else { throw InstagramInboxError.tooLarge }

        func text(_ rows: [Row], _ label: String) -> String? {
            rows.first { $0["label"] as? String == label }?["value"] as? String
        }
        func draft(_ row: Row, folder: String?, member: Bool) -> InstagramDraft? {
            var link: String?, ingredients = ""
            if let fields = row[member ? "dict" : "label_values"] as? [Row] {
                // Never search the rest of the record (e.g. unrelated Owner bio URL).
                if let field = fields.first(where: { $0["label"] as? String == "URL" }) {
                    link = (field["href"] as? String) ?? (field["value"] as? String)
                }
                ingredients = ingredientSuggestions(text(fields, "Caption"))
            } else if !member, let fields = row["string_map_data"] as? Row,
                       let saved = fields["Saved on"] as? Row {
                link = saved["href"] as? String
            }
            guard let link, let url = permalink(link) else { return nil }
            return InstagramDraft(source: url, folders: folder.map { [$0] } ?? [], ingredients: ingredients)
        }
        var total = 0
        func group(_ records: [Any], name: String?, id: Int) throws -> InstagramReviewGroup {
            total += records.count
            guard total <= maxRecords else { throw InstagramInboxError.tooLarge }
            var unique = Set<String>(), entries: [InstagramDraft] = [], skipped = 0
            for r in records {
                guard let row = r as? Row, let d = draft(row, folder: name, member: isCollection) else { skipped += 1; continue }
                if unique.insert(d.id).inserted { entries.append(d) }
            }
            return .init(id: id, name: name ?? "Saved posts", entries: entries, skipped: skipped)
        }
        if !isCollection {
            let result = try group(rows, name: nil, id: 0)
            guard !result.entries.isEmpty || rows.isEmpty else { throw InstagramInboxError.unsupportedLayout }
            return [result]
        }
        var out: [InstagramReviewGroup] = []
        for (index, object) in rows.enumerated() {
            guard let fields = (object as? Row)?["label_values"] as? [Row],
                  let name = text(fields, "Name")?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty, name.utf8.count <= 256,
                  let members = fields.first(where: { $0["title"] as? String == "Media" })?["dict"] as? [Any]
            else { throw InstagramInboxError.unsupportedLayout }
            out.append(try group(members, name: name, id: index))
        }
        guard !out.isEmpty else { throw InstagramInboxError.unsupportedLayout }
        return out
    }
}

struct InstagramDraftStore {
    let directory: URL
    let profileID: UUID
    private var file: URL { directory.appendingPathComponent(profileID.uuidString + ".json") }
    private struct Envelope: Codable { let version: Int; let owner: UUID; let drafts: [InstagramDraft] }
    static func local(profileID: UUID) -> Self {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return .init(directory: root.appendingPathComponent("RecipeInbox-v1", isDirectory: true), profileID: profileID)
    }

    func load() throws -> [InstagramDraft] {
        let raw: Data
        do { raw = try Data(contentsOf: file) }
        catch let e as NSError where e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError { return [] }
        catch { throw InstagramInboxError.unreadable }
        guard raw.count <= 16 * 1024 * 1024, let env = try? JSONDecoder().decode(Envelope.self, from: raw),
              env.version == 1, env.owner == profileID, env.drafts.count <= 2000,
              env.drafts.allSatisfy(\.valid), Set(env.drafts.map(\.id)).count == env.drafts.count else {
            throw InstagramInboxError.unreadable
        }
        return env.drafts
    }
    private func write(_ updated: [InstagramDraft]) throws {
        guard updated.count <= 2000, updated.allSatisfy(\.valid) else { throw InstagramInboxError.tooLarge }
        let raw = try JSONEncoder().encode(Envelope(version: 1, owner: profileID, drafts: updated))
        guard raw.count <= 16 * 1024 * 1024 else { throw InstagramInboxError.tooLarge }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var dir = directory, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try raw.write(to: file, options: [.atomic, .completeFileProtection])
    }
    func add(_ selected: [InstagramDraft], expecting savedAtReview: [String: InstagramDraft]? = nil) throws {
        var drafts = try load()
        if let savedAtReview {
            let current = Dictionary(uniqueKeysWithValues: drafts.map { ($0.id, $0) })
            // If another window changed a selected post, never apply a different
            // result than the one reviewed. Unrelated posts do not block this import.
            guard selected.allSatisfy({ current[$0.id] == savedAtReview[$0.id] }) else {
                throw InstagramInboxError.stale
            }
        }
        var changed = false
        var indices = Dictionary(uniqueKeysWithValues: drafts.enumerated().map { ($1.id, $0) })
        for draft in selected {
            guard draft.valid else { throw InstagramInboxError.unreadable }
            if let i = indices[draft.id] {
                let preview = InstagramDraftImportPreview(draft, existing: drafts[i])
                if preview.changesInbox { drafts[i] = preview.result; changed = true }
            } else {
                indices[draft.id] = drafts.count; drafts.append(draft); changed = true
            }
        }
        if changed { try write(drafts) }
    }
    func edit(_ original: InstagramDraft, to value: InstagramDraft?) throws {
        var drafts = try load()
        guard let i = drafts.firstIndex(of: original) else { throw InstagramInboxError.stale }
        if let value {
            guard value.source == original.source, value.folders == original.folders else { throw InstagramInboxError.stale }
            drafts[i] = value
        } else { drafts.remove(at: i) }
        try write(drafts)
    }
}
