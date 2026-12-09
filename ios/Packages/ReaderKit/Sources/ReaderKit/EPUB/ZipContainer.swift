import Foundation
import ZIPFoundation

public enum ZipContainerError: Error, Equatable {
    case cannotOpen
    case missingEntry(String)
}

/// Read-only access to the entries of an EPUB's zip file, by normalised path.
public final class ZipContainer: @unchecked Sendable {
    public let url: URL
    private let archive: Archive
    private let entries: [String: Entry]
    private let lock = NSLock()

    public init(url: URL) throws {
        self.url = url
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw ZipContainerError.cannotOpen
        }
        var map: [String: Entry] = [:]
        for entry in archive where entry.type == .file {
            map[Self.normalize(entry.path)] = entry
        }
        entries = map
    }

    public var paths: [String] { entries.keys.sorted() }

    public func contains(_ path: String) -> Bool {
        entries[Self.normalize(path)] != nil
    }

    public func data(at path: String) throws -> Data {
        guard let entry = entries[Self.normalize(path)] else { throw ZipContainerError.missingEntry(path) }
        // ZIPFoundation's Archive isn't safe to read from two threads at once.
        lock.lock()
        defer { lock.unlock() }
        var data = Data()
        _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
        return data
    }

    /// Percent-decodes and resolves `.`/`..` segments: "./OEBPS//a%20b.xhtml" -> "OEBPS/a b.xhtml".
    public static func normalize(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        var parts: [Substring] = []
        for component in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." { continue }
            if component == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(component)
        }
        return parts.joined(separator: "/")
    }

    /// Resolves an href found in the file at `basePath` to a zip path, dropping any fragment or query.
    public static func resolve(href: String, relativeTo basePath: String) -> String {
        var target = href
        if let cut = target.firstIndex(where: { $0 == "#" || $0 == "?" }) {
            target = String(target[..<cut])
        }
        if target.hasPrefix("/") { return normalize(target) }
        let directory = basePath.split(separator: "/", omittingEmptySubsequences: true).dropLast().joined(separator: "/")
        return normalize(directory.isEmpty ? target : directory + "/" + target)
    }

    /// The `#fragment` of an href, if any.
    public static func fragment(of href: String) -> String? {
        guard let hash = href.firstIndex(of: "#") else { return nil }
        let fragment = String(href[href.index(after: hash)...])
        return fragment.isEmpty ? nil : (fragment.removingPercentEncoding ?? fragment)
    }
}
