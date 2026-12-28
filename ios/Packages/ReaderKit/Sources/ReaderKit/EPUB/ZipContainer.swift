import Foundation
import ZIPFoundation

public enum ZipContainerError: Error, Equatable {
    case cannotOpen
    case missingEntry(String)
}

/// Read-only access to the entries of an EPUB's zip file, by normalised path.
public final class ZipContainer: @unchecked Sendable {
    private enum Backing {
        case file(Archive, [String: Entry])
        case source(ZipDirectory, [String: ZipDirectory.Entry])
    }

    private let backing: Backing
    private let lock = NSLock()

    public init(url: URL) throws {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw ZipContainerError.cannotOpen
        }
        var map: [String: Entry] = [:]
        for entry in archive where entry.type == .file {
            map[Self.normalize(entry.path)] = entry
        }
        backing = .file(archive, map)
    }

    /// A zip that isn't a file here.
    public init(source: any ByteSource) throws {
        let directory = try ZipDirectory(source)
        backing = .source(directory, Dictionary(directory.entries.map { (Self.normalize($0.path), $0) }, uniquingKeysWith: { _, last in last }))
    }

    public var paths: [String] {
        switch backing {
        case .file(_, let entries): entries.keys.sorted()
        case .source(_, let entries): entries.keys.sorted()
        }
    }

    public func contains(_ path: String) -> Bool {
        switch backing {
        case .file(_, let entries): entries[Self.normalize(path)] != nil
        case .source(_, let entries): entries[Self.normalize(path)] != nil
        }
    }

    public func data(at path: String) throws -> Data {
        switch backing {
        case .file(let archive, let entries):
            guard let entry = entries[Self.normalize(path)] else { throw ZipContainerError.missingEntry(path) }
            // ZIPFoundation's Archive isn't safe to read from two threads at once.
            lock.lock()
            defer { lock.unlock() }
            var data = Data()
            _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
            return data
        case .source(let directory, let entries):
            guard let entry = entries[Self.normalize(path)] else { throw ZipContainerError.missingEntry(path) }
            return try directory.data(of: entry)
        }
    }

    /// The first bytes of an entry, where reading all of it means fetching all of it. Nil for a
    /// file on this device, which is read whole as quickly.
    func start(of path: String) -> Data? {
        guard case .source(let directory, let entries) = backing, let entry = entries[Self.normalize(path)] else { return nil }
        return try? directory.start(of: entry)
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
