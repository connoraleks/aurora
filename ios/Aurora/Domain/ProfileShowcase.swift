import Foundation

/// Showcases and favorites: how you arrange your page (panel order, hidden panels), your
/// favorite authors and series, up to three questions you answer, and a featured review and
/// shelf. The database tidies and checks the same things (app.profile_pages_fill) and decides
/// who sees what (profile_space()); this holds the lists, the limits and the wording.
/// Mirrors src/domain/profile-showcase.ts.

/// Every panel a page can show, in the order a page starts with.
enum ProfilePanel: String, CaseIterable, Identifiable, Codable {
    case themeBook = "theme_book"
    case topBooks = "top_books"
    case favorites
    case prompts
    case reading
    case portrait
    case achievements
    case review
    case shelf
    case bookcase
    case quotes
    case guestbook

    var id: String { rawValue }

    var label: String {
        switch self {
        case .themeBook: "Theme book"
        case .topBooks: "Top 8"
        case .favorites: "Favorites"
        case .prompts: "Questions"
        case .reading: "Reading stats"
        case .portrait: "Reader portrait"
        case .achievements: "Achievements"
        case .review: "Featured review"
        case .shelf: "Featured shelf"
        case .bookcase: "Bookcase"
        case .quotes: "Quotes"
        case .guestbook: "Guestbook"
        }
    }

    /// One line under each panel's name in the editor.
    var hint: String {
        switch self {
        case .themeBook: "The one book that sums you up"
        case .topBooks: "Your all-time favorites, in order"
        case .favorites: "Authors, series and genres you love"
        case .prompts: "Your answers to up to three questions"
        case .reading: "This year, your streak and your goal"
        case .portrait: "What your reading says about you, written by the app"
        case .achievements: "Stamps you've earned, pinned ones first"
        case .review: "One review you're proud of"
        case .shelf: "One of your shelves, covers out"
        case .bookcase: "Everything in your library"
        case .quotes: "Lines you saved, pinned ones first"
        case .guestbook: "Notes from friends"
        }
    }

    /// The long panels. On a Duo half open like a book, the page's second column starts at
    /// the first of these (ProfileShowcaseRules.columns).
    var isLong: Bool { self == .bookcase || self == .quotes || self == .guestbook }
}

/// The questions to pick from. The raw value is what's stored; the label is the question.
enum ProfilePrompt: String, CaseIterable, Identifiable, Codable {
    case comfortRead = "comfort_read"
    case gift
    case changedMe = "changed_me"
    case hotTake = "hot_take"
    case underrated
    case reread
    case cried
    case upLate = "up_late"
    case character
    case whereIRead = "where"
    case snack
    case next

    var id: String { rawValue }

    var label: String {
        switch self {
        case .comfortRead: "My comfort read"
        case .gift: "The book I give everyone"
        case .changedMe: "A book that changed my mind"
        case .hotTake: "My bookish hot take"
        case .underrated: "Most underrated book"
        case .reread: "I could reread forever"
        case .cried: "Last book that made me cry"
        case .upLate: "Kept me up past midnight"
        case .character: "A character I'd befriend"
        case .whereIRead: "Where I read best"
        case .snack: "My reading snack"
        case .next: "Next on my list"
        }
    }
}

struct PromptAnswer: Codable, Equatable, Identifiable {
    let key: ProfilePrompt
    var answer: String
    var id: String { key.rawValue }
}

/// How the owner arranged the page: every panel in their order, and the ones they hid.
struct PagePanels: Equatable {
    var order: [ProfilePanel] = ProfilePanel.allCases
    var hidden: [ProfilePanel] = []

    /// The panels a page shows, top to bottom.
    var visible: [ProfilePanel] { order.filter { !hidden.contains($0) } }

    func isHidden(_ panel: ProfilePanel) -> Bool { hidden.contains(panel) }
}

struct Favorites: Equatable {
    var authors: [String] = []
    var series: [String] = []
}

/// One review the owner chose to show.
struct FeaturedReview: Equatable {
    let book: SpaceBook
    /// 1 to 10 (half stars), or nil when they wrote without rating.
    let rating: Int?
    let review: String
    let hasSpoilers: Bool
}

/// One of the owner's shelves, covers out.
struct FeaturedShelf: Equatable {
    let id: UUID
    let name: String
    let description: String?
    /// How many books are on the shelf (more than `books` when it's a long one).
    let count: Int
    let books: [SpaceBook]
}

enum ProfileShowcaseRules {
    static let favoritesMax = 5
    static let favoriteNameMax = 60
    static let promptsMax = 3
    static let promptAnswerMax = 140
    static let genresMax = 12
    /// A featured review longer than this is cut on the page, with the rest on the book's page.
    static let reviewExcerptMax = 600

    private static func fold(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// The page's arrangement from what's stored: the owner's order, with any panel they never
    /// placed (a page that was never arranged, or a panel added since) right after the panel it
    /// usually follows. So a new panel lands beside its neighbor, wherever the owner moved that,
    /// instead of at the bottom of every arranged page. The usual first panel has no neighbor to
    /// follow and goes last, which keeps the owner's own first panel first.
    static func resolvePanels(order: [String], hidden: [String]) -> PagePanels {
        func keys(_ raw: [String]) -> [ProfilePanel] {
            var out: [ProfilePanel] = []
            for key in raw {
                if let panel = ProfilePanel(rawValue: key), !out.contains(panel) { out.append(panel) }
            }
            return out
        }
        var placed = keys(order)
        let usual = ProfilePanel.allCases
        for (i, panel) in usual.enumerated() where !placed.contains(panel) {
            // By now every panel before this one in the usual order is on the page.
            if i > 0, let before = placed.firstIndex(of: usual[i - 1]) {
                placed.insert(panel, at: before + 1)
            } else {
                placed.append(panel)
            }
        }
        return PagePanels(order: placed, hidden: keys(hidden))
    }

    /// What to store: nothing when the page is in the usual order with nothing hidden.
    static func panelsToStore(_ panels: PagePanels) -> (order: [String], hidden: [String]) {
        let usual = panels.order == ProfilePanel.allCases
        return (usual ? [] : panels.order.map(\.rawValue), panels.order.filter { panels.hidden.contains($0) }.map(\.rawValue))
    }

    /// A half-open Duo shows the page as two columns. The first takes the panels before the
    /// first long one (bookcase, quotes, guestbook); the second takes the rest. With no long
    /// panel on the page, the second column takes the back half. Read down the first then the
    /// second, the order is the owner's, as it is in one column.
    static func columns(_ visible: [ProfilePanel]) -> (leading: [ProfilePanel], trailing: [ProfilePanel]) {
        let split = visible.firstIndex(where: \.isLong) ?? (visible.count + 1) / 2
        return (Array(visible[..<split]), Array(visible[split...]))
    }

    /// Names as typed, tidied: spaces folded, blanks dropped, one of each, cut to the limits.
    static func cleanNames(_ names: [String], max: Int = favoritesMax) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in names {
            let name = String(fold(raw).prefix(favoriteNameMax)).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            out.append(name)
            if out.count == max { break }
        }
        return out
    }

    /// Answers ready to save or show: one of each question, blanks dropped, three at most.
    static func cleanPrompts(_ prompts: [PromptAnswer]) -> [PromptAnswer] {
        var out: [PromptAnswer] = []
        for p in prompts {
            let text = String(fold(p.answer).prefix(promptAnswerMax)).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !out.contains(where: { $0.key == p.key }) else { continue }
            out.append(PromptAnswer(key: p.key, answer: text))
            if out.count == promptsMax { break }
        }
        return out
    }

    /// The names that come up most in a list (authors or series across your library), most
    /// frequent first, leaving out ones already chosen. For "From your library" suggestions.
    static func suggestNames(_ all: [String], chosen: [String], limit: Int = 8) -> [String] {
        let taken = Set(chosen.map { $0.lowercased() })
        var counts: [String: (name: String, n: Int, first: Int)] = [:]
        for (i, raw) in all.enumerated() {
            let name = fold(raw)
            guard !name.isEmpty, name.count <= favoriteNameMax, !taken.contains(name.lowercased()) else { continue }
            if let entry = counts[name.lowercased()] {
                counts[name.lowercased()] = (entry.name, entry.n + 1, entry.first)
            } else {
                counts[name.lowercased()] = (name, 1, i)
            }
        }
        return counts.values
            .sorted { $0.n != $1.n ? $0.n > $1.n : $0.first < $1.first }
            .prefix(limit)
            .map { $0.name }
    }

    /// A long review cut at a word for the page; `cut` says there's more on the book's page.
    static func reviewExcerpt(_ review: String, max: Int = reviewExcerptMax) -> (text: String, cut: Bool) {
        let text = review.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > max else { return (text, false) }
        let head = String(text.prefix(max))
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) > max * 6 / 10 {
            return (String(head[..<space]).trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}", true)
        }
        return (head.trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}", true)
    }

    /// "12 books", "1 book".
    static func shelfCount(_ count: Int) -> String { "\(count) \(count == 1 ? "book" : "books")" }
}

// MARK: - Decoding what profile_space() sends

extension PagePanels: Decodable {
    private enum Key: String, CodingKey { case order, hidden }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self = ProfileShowcaseRules.resolvePanels(
            order: (try? c.decodeIfPresent([String].self, forKey: .order)) ?? [],
            hidden: (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        )
    }
}

extension Favorites: Decodable {
    private enum Key: String, CodingKey { case authors, series }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        authors = ProfileShowcaseRules.cleanNames((try? c.decodeIfPresent([String].self, forKey: .authors)) ?? [])
        series = ProfileShowcaseRules.cleanNames((try? c.decodeIfPresent([String].self, forKey: .series)) ?? [])
    }
}

extension FeaturedReview: Decodable {
    private enum Key: String, CodingKey {
        case rating, review
        case hasSpoilers = "has_spoilers"
    }

    init(from decoder: Decoder) throws {
        book = try SpaceBook(from: decoder)
        let c = try decoder.container(keyedBy: Key.self)
        review = try c.decode(String.self, forKey: .review)
        guard !review.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .review, in: c, debugDescription: "A featured review needs words")
        }
        rating = try? c.decodeIfPresent(Int.self, forKey: .rating)
        hasSpoilers = (try? c.decodeIfPresent(Bool.self, forKey: .hasSpoilers)) ?? false
    }
}

extension FeaturedShelf: Decodable {
    private enum Key: String, CodingKey { case id, name, description, count, books }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let text = try? c.decodeIfPresent(String.self, forKey: .description)
        description = (text ?? "").isEmpty ? nil : text
        // One odd row never hides the rest.
        books = ((try? c.decodeIfPresent([Lossy<SpaceBook>].self, forKey: .books)) ?? []).compactMap(\.value)
        count = max(books.count, (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0)
    }
}
