import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Shared by two targets. Only a canonical, user-selected source and random receipt
/// enter this store; never a profile, tracking query, caption, credential or media.
enum SharedRecipeLink {
    static func instagram(_ input: String) -> URL? {
        guard input.utf8.count <= 2048 else { return nil }
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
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
    /// Generic links are provenance only: we never resolve a host or follow a redirect.
    /// Reject known indirection, credentials, query/fragment tokens and ambiguous paths.
    static func canonical(_ input: String) -> URL? {
        if let instagram = instagram(input) { return instagram }
        guard input.utf8.count <= 2048 else { return nil }
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.contains(where: { $0.isWhitespace || $0 == "\\" }),
              var c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
              c.user == nil, c.password == nil, c.port == nil, c.query == nil, c.fragment == nil,
              let host = c.host?.lowercased(), host.contains("."), !host.contains("instagram"),
              !["bit.ly", "t.co", "tinyurl.com", "linktr.ee", "goo.gl", "l.facebook.com"].contains(host),
              ![".local", ".localhost", ".internal", ".test", ".invalid", ".lan", ".home"].contains(where: { host.hasSuffix($0) }),
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0.first != "-" && $0.last != "-" && $0.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 } }),
              let last = host.split(separator: ".").last, last.utf8.allSatisfy({ (97...122).contains($0) }),
              !c.percentEncodedPath.isEmpty, c.percentEncodedPath != "/",
              c.percentEncodedPath.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 47, 95, 126].contains($0) }),
              !c.percentEncodedPath.contains("//"),
              !c.percentEncodedPath.split(separator: "/").contains(where: { [".", "..", "redirect", "redir", "out", "login", "signin", "oauth", "auth", "private", "share", "go", "away", "url"].contains($0.lowercased()) })
        else { return nil }
        c.scheme = "https"; c.host = host
        return c.url
    }

    static func identity(_ source: URL) -> String {
        if instagram(source.absoluteString) != nil { return "instagram:" + source.lastPathComponent }
        return "web:" + source.absoluteString
    }

}

enum SharedRecipeError: LocalizedError {
    case unsupported, unavailable, busy, full, unreadable, stale
    var errorDescription: String? {
        switch self {
        case .unsupported: return "Share one full Instagram post, reel, or public HTTPS recipe page without tracking or login details. Open the original page instead of a redirect."
        case .unavailable: return "Shared storage is unavailable. Try again after unlocking, or use the Recipe inbox directly."
        case .busy: return "Another share is finishing. Try again."
        case .full: return "Your shared-link queue is full. Review or remove a link in NutriPlanr first."
        case .unreadable: return "The shared-link queue could not be read or saved. Your existing links were not replaced."
        case .stale: return "This shared link is no longer pending. Refresh the list."
        }
    }
}

struct PendingRecipeLink: Codable, Equatable, Identifiable {
    let id: UUID
    let source: URL
}

struct SharedRecipeQueue {
    static let appGroup = "group.com.davemathew.nutriplanr.recipe-share"
    static let capacity = 32
    let directory: URL
    private let fileName = "links-v1.json"
    private let byteLimit = 16_384

    #if os(iOS)
    static func local() throws -> Self {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        else { throw SharedRecipeError.unavailable }
        return Self(directory: root.appendingPathComponent("PendingRecipeLinks", isDirectory: true))
    }
    #endif

    private struct Envelope: Codable { let version: Int; let links: [PendingRecipeLink] }

    // Writers in the extension and foreground app use the *same* stable lock file.
    // Nonblocking: a suspended extension cannot freeze the main app, and a process
    // that exits abandons its descriptor automatically. Never replace the lock file.
    private func locked<T>(_ body: () throws -> T) throws -> T {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            #if os(iOS)
            var dir = directory, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            #endif
        } catch { throw SharedRecipeError.unavailable }
        let fd = open(directory.appendingPathComponent("queue.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw SharedRecipeError.unavailable }
        defer { _ = close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw SharedRecipeError.busy }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
    }

    private func read() throws -> [PendingRecipeLink] {
        // FileHandle(forReadingFrom:) maps ENOENT to different Cocoa codes on
        // Darwin and Linux. Only a genuine missing file is an empty queue.
        let fd = open(directory.appendingPathComponent(fileName).path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return [] }
            throw SharedRecipeError.unreadable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var data = Data()
        do {
            while let part = try handle.read(upToCount: byteLimit + 1 - data.count), !part.isEmpty {
                data.append(part)
                guard data.count <= byteLimit else { throw SharedRecipeError.unreadable }
            }
        } catch { throw SharedRecipeError.unreadable }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data), envelope.version == 1,
              envelope.links.count <= Self.capacity, envelope.links.allSatisfy({ SharedRecipeLink.canonical($0.source.absoluteString) == $0.source }),
              Set(envelope.links.map(\.id)).count == envelope.links.count,
              Set(envelope.links.map { SharedRecipeLink.identity($0.source) }).count == envelope.links.count
        else { throw SharedRecipeError.unreadable }
        return envelope.links
    }

    private func write(_ links: [PendingRecipeLink]) throws {
        do {
            let data = try JSONEncoder().encode(Envelope(version: 1, links: links))
            guard data.count <= byteLimit else { throw SharedRecipeError.full }
            try data.write(to: directory.appendingPathComponent(fileName), options: [.atomic, .completeFileProtection])
        } catch { throw SharedRecipeError.unreadable }
    }

    func pending() throws -> [PendingRecipeLink] { try locked { try read() } }

    /// False means the existing receipt is still pending (including p/reel aliases).
    @discardableResult func enqueue(_ input: String) throws -> Bool {
        guard let source = SharedRecipeLink.canonical(input) else { throw SharedRecipeError.unsupported }
        return try locked {
            var links = try read()
            if links.contains(where: { SharedRecipeLink.identity($0.source) == SharedRecipeLink.identity(source) }) { return false }
            guard links.count < Self.capacity else { throw SharedRecipeError.full }
            links.append(.init(id: UUID(), source: source))
            try write(links)
            return true
        }
    }

    /// Commit the explicit user choice first. A failed commit keeps the receipt;
    /// if acknowledgment alone fails, a retry is safe (profile store deduplicates).
    func finish(_ receipt: PendingRecipeLink, after commit: () throws -> Void = {}) throws {
        try locked {
            var links = try read()
            guard let index = links.firstIndex(of: receipt) else { throw SharedRecipeError.stale }
            try commit()
            links.remove(at: index)
            try write(links)
        }
    }
}
