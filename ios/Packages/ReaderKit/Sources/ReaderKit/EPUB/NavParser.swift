import Foundation

public struct TOCEntry: Hashable {
    public let title: String
    /// Zip path, without fragment.
    public let href: String
    public let fragment: String?
    public let children: [TOCEntry]

    public init(title: String, href: String, fragment: String?, children: [TOCEntry]) {
        self.title = title
        self.href = href
        self.fragment = fragment
        self.children = children
    }
}

/// A section the book names by its role: "toc", "copyright-page", "bodymatter".
public struct Landmark: Hashable {
    /// Lowercased.
    public let type: String
    /// Zip path, without fragment.
    public let href: String
    public let fragment: String?

    public init(type: String, href: String, fragment: String?) {
        self.type = type
        self.href = href
        self.fragment = fragment
    }
}

public enum NavParser {
    /// The `<nav epub:type="toc">` of an EPUB 3 navigation document, else its first `<nav>`.
    public static func parseNav(_ data: Data, navPath: String) throws -> [TOCEntry] {
        let root = try XMLDocumentParser.parseLenient(data)
        let navs = root.descendants().filter { $0.name == "nav" }
        guard let nav = navs.first(where: { $0.semanticTypes.contains("toc") }) ?? navs.first,
              let list = nav.first(where: { $0.name == "ol" || $0.name == "ul" })
        else { return [] }
        return entries(inList: list, basePath: navPath)
    }

    /// The links of an EPUB 3 navigation document's `<nav epub:type="landmarks">`, one per
    /// type token.
    public static func parseLandmarks(_ data: Data, navPath: String) throws -> [Landmark] {
        let root = try XMLDocumentParser.parseLenient(data)
        guard let nav = root.descendants().first(where: { $0.name == "nav" && $0.semanticTypes.contains("landmarks") }) else { return [] }
        return nav.descendants().filter { $0.name == "a" }.flatMap { link -> [Landmark] in
            guard let raw = link.attribute("href") else { return [] }
            let href = ZipContainer.resolve(href: raw, relativeTo: navPath)
            let fragment = ZipContainer.fragment(of: raw)
            return link.semanticTypes.sorted().map { Landmark(type: $0, href: href, fragment: fragment) }
        }
    }

    private static func entries(inList list: XMLNode, basePath: String) -> [TOCEntry] {
        list.elementChildren.filter { $0.name == "li" }.flatMap { item -> [TOCEntry] in
            let label = item.elementChildren.first { $0.name == "a" || $0.name == "span" }
            let sublist = item.elementChildren.first { $0.name == "ol" || $0.name == "ul" }
            let children = sublist.map { entries(inList: $0, basePath: basePath) } ?? []
            let title = collapse(label?.textContent ?? "")
            let rawHref = label?.attribute("href")
            if title.isEmpty || (rawHref == nil && children.isEmpty) { return children }
            let href = rawHref.map { ZipContainer.resolve(href: $0, relativeTo: basePath) } ?? children.first?.href ?? ""
            let fragment = rawHref.flatMap { ZipContainer.fragment(of: $0) }
            return [TOCEntry(title: title, href: href, fragment: fragment, children: children)]
        }
    }

    /// EPUB 2's toc.ncx.
    public static func parseNCX(_ data: Data, ncxPath: String) throws -> [TOCEntry] {
        let root = try XMLDocumentParser.parseLenient(data)
        guard let navMap = root.first(where: { $0.name == "navmap" }) else { return [] }
        return points(in: navMap, basePath: ncxPath)
    }

    private static func points(in node: XMLNode, basePath: String) -> [TOCEntry] {
        node.elementChildren.filter { $0.name == "navpoint" }.flatMap { point -> [TOCEntry] in
            let children = points(in: point, basePath: basePath)
            let label = point.elementChildren.first { $0.name == "navlabel" }
            let title = collapse(label?.first(where: { $0.name == "text" })?.textContent ?? label?.textContent ?? "")
            guard let src = point.elementChildren.first(where: { $0.name == "content" })?.attribute("src"), !title.isEmpty else {
                return children
            }
            return [TOCEntry(
                title: title,
                href: ZipContainer.resolve(href: src, relativeTo: basePath),
                fragment: ZipContainer.fragment(of: src),
                children: children
            )]
        }
    }

    static func collapse(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
