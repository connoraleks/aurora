import Foundation

// "Get a copy" on the book page: where a book can be had as a file the reader owns. The
// website builds the whole card (src/domain/get-a-copy.ts, GET /api/v1/books/:id/copies), so
// stores and wording change without an app release; the app decides only what it may show.

/// The card as the website sends it.
struct GetACopy: Decodable, Equatable {
    /// Green for a copy that will open here, amber for "check first", grey for a plain fact.
    enum Tone: Equatable {
        case good, warn, plain

        init(_ name: String?, default fallback: Tone) {
            switch name {
            case "good": self = .good
            case "warn": self = .warn
            case "plain": self = .plain
            default: self = fallback
            }
        }
    }

    struct Note: Decodable, Equatable {
        /// "good", "warn" or "plain".
        let tone: String
        /// The bold opening words, when the note has them.
        let lead: String?
        let text: String
        /// True when the note is about buying. Missing counts as true, so it hides with the shops.
        let purchase: Bool?

        var isAboutBuying: Bool { purchase ?? true }
        var look: Tone { Tone(tone, default: .plain) }
    }

    struct Link: Decodable, Equatable, Identifiable {
        let id: String
        let name: String
        /// One or two letters for the store's tile; no store logos.
        let monogram: String
        let detail: String
        let url: String
        /// "free", "drm_free", "usually_drm_free", "check" or "locked".
        let tag: String
        let tagLabel: String
        /// "good", "warn" or "plain". Missing counts as plain: an unknown label promises nothing.
        let tagTone: String?
        /// Apple's own store, which every App Store lets an app link to. Missing counts as false.
        let allowedEverywhere: Bool?

        /// Only web links open; anything else the server sent is ignored.
        var destination: URL? {
            guard let parsed = URL(string: url), parsed.scheme == "https", parsed.host() != nil else { return nil }
            return parsed
        }

        var look: Tone { Tone(tagTone, default: .plain) }
        var showsEverywhere: Bool { allowedEverywhere ?? false }
    }

    struct Group: Decodable, Equatable, Identifiable {
        /// "free", "library", "ebook", "audiobook" or "apps".
        let key: String
        let title: String
        /// True when the links lead to a shop.
        let purchase: Bool
        let note: Note?
        let links: [Link]

        var id: String { key }
        /// Apps that lend books with a library card (Libby, hoopla).
        var isLibrary: Bool { key == "library" }

        /// The group as a phone outside the US App Store may show it: all of a free group, and
        /// of a shop group only the links every App Store allows, without its note on buying.
        var outsideTheUS: Group? {
            guard purchase else { return self }
            let kept = links.filter(\.showsEverywhere)
            guard !kept.isEmpty else { return nil }
            return Group(key: key, title: title, purchase: false, note: note.flatMap { $0.isAboutBuying ? nil : $0 }, links: kept)
        }
    }

    struct FreeEbook: Decodable, Equatable {
        let source: String
        let name: String
        let pageUrl: String
        /// The book's entry in the source's catalog for reading apps, which says where its EPUB is.
        /// This phone reads it, and then fetches the EPUB, straight from the source.
        let catalogUrl: String
    }

    let note: Note?
    let freeEbook: FreeEbook?
    let groups: [Group]
    /// A free ebook exists, so the shops sit behind "Buy another edition".
    let foldPurchases: Bool
    let purchaseFootnote: String

    var freeGroups: [Group] { groups.filter { !$0.purchase } }
    var shops: [Group] { groups.filter(\.purchase) }
    var shopCount: Int { shops.reduce(0) { $0 + $1.links.count } }

    /// What this phone may show. Apple allows links to other places that sell digital books
    /// only in apps on the US App Store, so everywhere else the shops and anything said about
    /// buying go. The free public-domain copies stay, and so does Apple's own store. Nil when
    /// nothing is left.
    func shown(purchaseLinks: Bool) -> GetACopy? {
        let card = purchaseLinks
            ? self
            : GetACopy(
                note: note.flatMap { $0.isAboutBuying ? nil : $0 },
                freeEbook: freeEbook,
                groups: groups.compactMap { $0.outsideTheUS },
                foldPurchases: false,
                purchaseFootnote: ""
            )
        return card.freeEbook == nil && card.groups.allSatisfy(\.links.isEmpty) ? nil : card
    }

    /// For a book whose file is already on this phone: the free download isn't offered again,
    /// so the stores come out from behind "Buy another edition" (a copy to keep or to give).
    /// Nil when nothing is left.
    func withoutFreeEbook() -> GetACopy? {
        guard freeEbook != nil else { return self }
        let card = GetACopy(note: note, freeEbook: nil, groups: groups, foldPurchases: false, purchaseFootnote: purchaseFootnote)
        return card.groups.allSatisfy(\.links.isEmpty) ? nil : card
    }
}

/// Which App Store the reader's account belongs to decides whether the shops show.
enum CopyStorefront {
    /// Guideline 3.1.1(a): apps on the United States storefront may link out to other ways
    /// to buy digital books. An unknown storefront counts as "not the US".
    static func allowsPurchaseLinks(countryCode: String?) -> Bool {
        countryCode == "USA"
    }
}

/// Where the app will fetch a free ebook from: Project Gutenberg, nowhere else, whatever address the
/// server sends. Gutenberg keeps a catalog for reading apps (OPDS) and says how to use it: name the
/// app and a contact address, and ask no more than a person browsing would
/// (https://gutenberg.org/policy/terms_of_use.html). So one tap reads the book's own entry there,
/// once, and then the file the entry points to.
///
/// Gutenberg expects to replace this XML catalog with a JSON one in 2027. Until the app reads that,
/// the button then says to get the book from their site.
enum FreeEbookSource {
    static let hosts: Set<String> = ["www.gutenberg.org"]
    private static let sites = ["gutenberg.org"]

    /// "BookWorms/1.4.0 (+https://bookworms.live; support@bookworms.live)". Gutenberg blocks apps
    /// that don't say how to reach their makers.
    static func userAgent(version: String?) -> String {
        "BookWorms/\(version ?? "1") (+https://bookworms.live; support@bookworms.live)"
    }

    /// The best EPUB a book's catalog entry offers: EPUB 3 with pictures, then the older EPUB with
    /// pictures, then whichever is left. Nil when it has none (a recording, say), or when what
    /// came back isn't a catalog.
    static func epub(inCatalog data: Data, at base: URL) -> URL? {
        let found = CatalogLinks.read(data).filter {
            $0.type.lowercased().hasPrefix("application/epub+zip") && $0.rel.hasPrefix("http://opds-spec.org/acquisition")
        }
        func rank(_ href: String) -> Int {
            if href.contains(".epub3") { return href.contains("noimages") ? 2 : 0 }
            return href.contains("noimages") ? 3 : 1
        }
        guard let best = found.min(by: { rank($0.href) < rank($1.href) }),
              let url = URL(string: best.href, relativeTo: base)?.absoluteURL, canDownload(url) else { return nil }
        return url
    }

    /// The address to ask: https on that host.
    static func canDownload(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return hosts.contains(host)
    }

    /// The address that answered, after any redirect: still that site.
    static func isTrusted(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return sites.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    /// EPUBs are zip files, which start "PK". A web page saying "not found" doesn't.
    static func looksLikeEPUB(_ start: Data) -> Bool {
        start.starts(with: [0x50, 0x4B])
    }

    /// The `<link>`s of an Atom feed.
    private final class CatalogLinks: NSObject, XMLParserDelegate {
        struct Link {
            let type: String
            let rel: String
            let href: String
        }

        private var links: [Link] = []

        static func read(_ data: Data) -> [Link] {
            let reader = CatalogLinks()
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            parser.delegate = reader
            return parser.parse() ? reader.links : []
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            guard elementName == "link", let href = attributes["href"] else { return }
            links.append(Link(type: attributes["type"] ?? "", rel: attributes["rel"] ?? "", href: href))
        }
    }
}
