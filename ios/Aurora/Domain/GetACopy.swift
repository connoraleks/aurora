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
        /// The EPUB itself, which this phone fetches straight from the source.
        let downloadUrl: String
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

/// Where the app will fetch a free ebook from: Standard Ebooks, nowhere else, whatever address the
/// server sends. Project Gutenberg asks apps to link to a book's page there, not to its files, so
/// its books open in the browser.
enum FreeEbookSource {
    static let hosts: Set<String> = ["standardebooks.org"]

    /// The address to ask: https on that host.
    static func canDownload(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return hosts.contains(host)
    }

    /// The address that answered, after any redirect: still that site.
    static func isTrusted(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    /// EPUBs are zip files, which start "PK". A web page saying "not found" doesn't.
    static func looksLikeEPUB(_ start: Data) -> Bool {
        start.starts(with: [0x50, 0x4B])
    }
}
