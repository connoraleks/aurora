import Foundation

/// A place in the book: a reading-order index and an offset into that chapter's canonical
/// text. Independent of fonts, sizes and screens.
public struct Position: Hashable, Codable {
    public var index: Int
    public var offset: Int
    public var href: String?

    public init(index: Int, offset: Int, href: String? = nil) {
        self.index = index
        self.offset = offset
        self.href = href
    }
}

/// Reads and writes positions as JSON, and migrates locators saved by the old Readium reader.
public enum PositionCodec {
    private struct Stored: Codable {
        var v: Int
        var index: Int
        var offset: Int
        var href: String?
    }

    public static func encode(_ position: Position) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let stored = Stored(v: 2, index: position.index, offset: position.offset, href: position.href)
        return (try? encoder.encode(stored)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// A v2 position, checked against the book. Returns nil for anything else.
    public static func decode(_ json: String, in document: EPUBDocument) -> Position? {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(json.utf8)), stored.v == 2 else { return nil }
        var index = stored.index
        if let href = stored.href, let byHref = document.index(ofHref: href) { index = byHref }
        guard document.readingOrder.indices.contains(index) else { return nil }
        return Position(index: index, offset: max(0, stored.offset), href: document.readingOrder[index].href)
    }

    /// A Readium locator (`{"href": ..., "locations": {"progression": 0.5, ...}}`) mapped to a position.
    public static func migrateReadium(_ json: String, in document: EPUBDocument, chapterLengths: [Int]) -> Position? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              object["v"] == nil,
              var href = object["href"] as? String
        else { return nil }
        if let hash = href.firstIndex(of: "#") { href = String(href[..<hash]) }
        href = ZipContainer.normalize(href)
        guard let resource = document.readingOrder.first(where: { $0.href == href || $0.href.hasSuffix("/" + href) || href.hasSuffix("/" + $0.href) }) else {
            return nil
        }
        let locations = object["locations"] as? [String: Any]
        let progression = (locations?["progression"] as? Double) ?? (locations?["progression"] as? NSNumber)?.doubleValue ?? 0
        let length = chapterLengths.indices.contains(resource.index) ? chapterLengths[resource.index] : 0
        let offset = Int((min(1, max(0, progression)) * Double(length)).rounded(.down))
        return Position(index: resource.index, offset: offset, href: resource.href)
    }
}
