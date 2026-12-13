import Foundation

public struct EPUBMetadata: Hashable, Codable {
    public var title: String?
    public var authors: [String]
    public var identifier: String?
    public var language: String?
    public var publisher: String?

    public init(title: String? = nil, authors: [String] = [], identifier: String? = nil, language: String? = nil, publisher: String? = nil) {
        self.title = title
        self.authors = authors
        self.identifier = identifier
        self.language = language
        self.publisher = publisher
    }
}

public struct ManifestItem: Hashable {
    public let id: String
    /// Zip path.
    public let href: String
    public let mediaType: String
    public let properties: Set<String>
}

public struct SpineItem: Hashable {
    public let idref: String
    public let linear: Bool
}

public struct OPFPackage {
    public let metadata: EPUBMetadata
    public let manifest: [String: ManifestItem]
    public let spine: [SpineItem]
    public let navPath: String?
    public let ncxPath: String?
    public let coverImagePath: String?
    public let uniqueIdentifier: String?
    /// The EPUB 2 `<guide>` references.
    public var guide: [Landmark] = []
}

public enum OPFParser {
    public static func parse(_ data: Data, packagePath: String) throws -> OPFPackage {
        let root = try XMLDocumentParser.parseLenient(data)
        let all = root.descendants().filter(\.isElement)
        func clean(_ s: String) -> String? {
            let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return t.isEmpty ? nil : t
        }

        let metadataNode = all.first { $0.name == "metadata" }
        let metaChildren = metadataNode?.descendants().filter(\.isElement) ?? []
        let identifiers = metaChildren.filter { $0.name == "identifier" }
        let uniqueId = root.attribute("unique-identifier")
        let unique = identifiers.first { uniqueId != nil && $0.id == uniqueId } ?? identifiers.first
        let creators = metaChildren.filter { $0.name == "creator" }.compactMap { clean($0.textContent) }
        let metadata = EPUBMetadata(
            title: metaChildren.first { $0.name == "title" }.flatMap { clean($0.textContent) },
            authors: creators,
            identifier: unique.flatMap { clean($0.textContent) },
            language: metaChildren.first { $0.name == "language" }.flatMap { clean($0.textContent) },
            publisher: metaChildren.first { $0.name == "publisher" }.flatMap { clean($0.textContent) }
        )

        var manifest: [String: ManifestItem] = [:]
        for item in all where item.name == "item" {
            guard let id = item.attribute("id"), let href = item.attribute("href") else { continue }
            let properties = Set((item.attribute("properties") ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
            manifest[id] = ManifestItem(
                id: id,
                href: ZipContainer.resolve(href: href, relativeTo: packagePath),
                mediaType: item.attribute("media-type") ?? "",
                properties: properties
            )
        }

        let spineNode = all.first { $0.name == "spine" }
        let spine = (spineNode?.elementChildren ?? []).filter { $0.name == "itemref" }.compactMap { ref -> SpineItem? in
            guard let idref = ref.attribute("idref") else { return nil }
            return SpineItem(idref: idref, linear: ref.attribute("linear")?.lowercased() != "no")
        }

        let navPath = manifest.values.first { $0.properties.contains("nav") }?.href
        let ncxPath = spineNode?.attribute("toc").flatMap { manifest[$0]?.href }
            ?? manifest.values.sorted { $0.id < $1.id }.first { $0.mediaType == "application/x-dtbncx+xml" }?.href

        var cover = manifest.values.first { $0.properties.contains("cover-image") }?.href
        if cover == nil,
           let coverId = metaChildren.first(where: { $0.name == "meta" && $0.attribute("name") == "cover" })?.attribute("content")
        {
            cover = manifest[coverId]?.href
        }

        let guideNode = all.first { $0.name == "guide" }
        let guide = (guideNode?.elementChildren ?? []).filter { $0.name == "reference" }.compactMap { ref -> Landmark? in
            guard let type = ref.attribute("type")?.trimmingCharacters(in: .whitespaces).lowercased(), !type.isEmpty,
                  let raw = ref.attribute("href")
            else { return nil }
            return Landmark(type: type, href: ZipContainer.resolve(href: raw, relativeTo: packagePath), fragment: ZipContainer.fragment(of: raw))
        }

        return OPFPackage(
            metadata: metadata,
            manifest: manifest,
            spine: spine,
            navPath: navPath,
            ncxPath: ncxPath,
            coverImagePath: cover,
            uniqueIdentifier: metadata.identifier,
            guide: guide
        )
    }
}
