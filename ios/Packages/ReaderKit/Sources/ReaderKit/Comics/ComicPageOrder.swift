import Foundation

/// Which files in a comic archive are pages, and in what order.
public enum ComicPageOrder {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "heic", "avif"]

    /// Image entries in reading order. Skips folders and files that tools leave behind
    /// (macOS's `__MACOSX` copies, hidden `._` files, thumbnails databases).
    public static func pages(from paths: [String]) -> [String] {
        paths
            .filter(isPage)
            .sorted { naturalLess($0, $1) }
    }

    static func isPage(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard let name = parts.last else { return false }
        if parts.contains(where: { $0 == "__MACOSX" || $0.hasPrefix(".") }) { return false }
        if name.hasPrefix("._") { return false }
        let ext = (String(name) as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    /// "page2.jpg" before "page10.jpg", folders first by their own order: the way Finder sorts.
    public static func naturalLess(_ a: String, _ b: String) -> Bool {
        let result = a.compare(b, options: [.numeric, .caseInsensitive, .widthInsensitive, .forcedOrdering])
        return result == .orderedAscending
    }
}

/// What kind of file a comic is, from its first bytes. Many `.cbr` files are really zips
/// (and some `.cbz` files are RARs), so the name alone can't be trusted.
public enum ComicFormat: String, Codable, Sendable {
    case zip
    case rar
    case pdf

    public static func sniff(_ url: URL) -> ComicFormat? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 8)) ?? Data()
        return sniff(head)
    }

    public static func sniff(_ head: Data) -> ComicFormat? {
        let bytes = [UInt8](head.prefix(8))
        if bytes.starts(with: [0x50, 0x4B]) { return .zip } // "PK"
        if bytes.starts(with: [0x52, 0x61, 0x72, 0x21]) { return .rar } // "Rar!"
        if bytes.starts(with: [0x25, 0x50, 0x44, 0x46]) { return .pdf } // "%PDF"
        return nil
    }

    /// File extensions the importer treats as comics.
    public static let fileExtensions: Set<String> = ["cbz", "cbr", "pdf"]
}
