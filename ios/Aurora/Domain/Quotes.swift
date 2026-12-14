import Foundation

/// A saved quote: a passage from a book, where it is, an optional note, who can see it.
/// The database decides who sees what (quotes_select in supabase/migrations); this file holds
/// what the app is sent and the words it shows. Mirrors src/domain/quotes.ts.
struct SavedQuote: Decodable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let bookId: UUID
    var body: String
    var note: String?
    /// 0...100 through the book; nil when the place was never set (a private quote).
    var percent: Double?
    /// "Chapter 12" or "p. 214".
    var placeLabel: String?
    /// "shelf" (whoever can see your library) or "private" (Only me).
    var visibility: String
    var pinned: Bool
    /// "manual" (typed, pasted or scanned) or "reader" (selected in the iPhone reader).
    var source: String
    var createdAt: String
    var mine: Bool
    /// The person looking hasn't started the book: hidden behind "Tap to reveal".
    var covered: Bool

    // Who saved it, on a book's page.
    var username: String?
    var displayName: String?
    var avatarUrl: String?

    // The book it's from, on a profile.
    var bookTitle: String?
    var bookAuthors: [String]?
    var bookCoverUrl: String?

    var isPrivate: Bool { visibility == "private" }

    enum CodingKeys: String, CodingKey {
        case id, body, note, percent, visibility, pinned, source, mine, covered, username
        case userId = "user_id"
        case bookId = "book_id"
        case placeLabel = "place_label"
        case pinnedAt = "pinned_at"
        case createdAt = "created_at"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case bookTitle = "book_title"
        case bookAuthors = "book_authors"
        case bookCoverUrl = "book_cover_url"
    }

    /// Reads both shapes: a row of the reader's own `quotes` (no mine/covered/pinned, a
    /// `pinned_at` time) and an entry from book_quotes() or reader_quotes().
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        userId = try c.decode(UUID.self, forKey: .userId)
        bookId = try c.decode(UUID.self, forKey: .bookId)
        body = try c.decode(String.self, forKey: .body)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        if let number = try? c.decodeIfPresent(Double.self, forKey: .percent) {
            percent = number
        } else if let text = try? c.decodeIfPresent(String.self, forKey: .percent) {
            percent = Double(text)
        } else {
            percent = nil
        }
        placeLabel = try c.decodeIfPresent(String.self, forKey: .placeLabel)
        visibility = try c.decodeIfPresent(String.self, forKey: .visibility) ?? "shelf"
        if let flag = try c.decodeIfPresent(Bool.self, forKey: .pinned) {
            pinned = flag
        } else {
            pinned = (try c.decodeIfPresent(String.self, forKey: .pinnedAt)) != nil
        }
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "manual"
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        mine = try c.decodeIfPresent(Bool.self, forKey: .mine) ?? true
        covered = try c.decodeIfPresent(Bool.self, forKey: .covered) ?? false
        username = try c.decodeIfPresent(String.self, forKey: .username)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        avatarUrl = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
        bookTitle = try c.decodeIfPresent(String.self, forKey: .bookTitle)
        bookAuthors = try c.decodeIfPresent([String].self, forKey: .bookAuthors)
        bookCoverUrl = try c.decodeIfPresent(String.self, forKey: .bookCoverUrl)
    }

    init(
        id: UUID = UUID(), userId: UUID = UUID(), bookId: UUID = UUID(), body: String, note: String? = nil,
        percent: Double? = nil, placeLabel: String? = nil, visibility: String = "shelf", pinned: Bool = false,
        source: String = "manual", createdAt: String = "", mine: Bool = true, covered: Bool = false
    ) {
        self.id = id
        self.userId = userId
        self.bookId = bookId
        self.body = body
        self.note = note
        self.percent = percent
        self.placeLabel = placeLabel
        self.visibility = visibility
        self.pinned = pinned
        self.source = source
        self.createdAt = createdAt
        self.mine = mine
        self.covered = covered
    }
}

/// The Quotes card of a book's page: public.book_quotes().
struct BookQuotes: Decodable {
    /// "reading" once the person looking has started the book (or a club of theirs is reading
    /// it), else "not_started".
    var viewer: String
    var quotes: [SavedQuote]
    /// Quotes further on than they have read: counted, never sent.
    var lockedCount: Int
    var nextLockedPercent: Double?

    enum CodingKeys: String, CodingKey {
        case viewer, quotes
        case lockedCount = "locked_count"
        case nextLockedPercent = "next_locked_percent"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        viewer = try c.decodeIfPresent(String.self, forKey: .viewer) ?? "not_started"
        quotes = try c.decodeIfPresent([SavedQuote].self, forKey: .quotes) ?? []
        lockedCount = try c.decodeIfPresent(Int.self, forKey: .lockedCount) ?? 0
        nextLockedPercent = try? c.decodeIfPresent(Double.self, forKey: .nextLockedPercent)
    }

    init(viewer: String = "not_started", quotes: [SavedQuote] = [], lockedCount: Int = 0, nextLockedPercent: Double? = nil) {
        self.viewer = viewer
        self.quotes = quotes
        self.lockedCount = lockedCount
        self.nextLockedPercent = nextLockedPercent
    }
}

/// The Quotes section of a profile: public.reader_quotes().
struct ReaderQuotes: Decodable {
    var quotes: [SavedQuote]
    var total: Int
    var lockedCount: Int

    enum CodingKeys: String, CodingKey {
        case quotes, total
        case lockedCount = "locked_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quotes = try c.decodeIfPresent([SavedQuote].self, forKey: .quotes) ?? []
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        lockedCount = try c.decodeIfPresent(Int.self, forKey: .lockedCount) ?? 0
    }

    init(quotes: [SavedQuote] = [], total: Int = 0, lockedCount: Int = 0) {
        self.quotes = quotes
        self.total = total
        self.lockedCount = lockedCount
    }
}

/// A quote being written or changed, as the editor sheet is handed it.
struct QuoteDraft: Identifiable, Equatable {
    let id = UUID()
    /// Set when changing a saved quote.
    var quoteId: UUID?
    var bookId: UUID
    var bookTitle: String
    var body = ""
    var note = ""
    var percent: Double?
    var placeLabel: String?
    var onlyMe = false
    var source = "manual"
    /// Pages in the reader's own copy, when known, so a page number can place the quote.
    var totalPages: Int?

    /// A new quote for a book, starting where the reader is now.
    static func new(bookId: UUID, title: String, startPercent: Double?, totalPages: Int?) -> QuoteDraft {
        QuoteDraft(bookId: bookId, bookTitle: title, percent: startPercent, totalPages: totalPages)
    }

    /// A saved quote, to change.
    static func editing(_ quote: SavedQuote, title: String, totalPages: Int?) -> QuoteDraft {
        QuoteDraft(
            quoteId: quote.id, bookId: quote.bookId, bookTitle: title, body: quote.body, note: quote.note ?? "",
            percent: quote.percent, placeLabel: quote.placeLabel, onlyMe: quote.isPrivate, source: quote.source,
            totalPages: totalPages
        )
    }
}

/// The rules and wording for quotes. The same as src/domain/quotes.ts on the website.
enum QuoteCopy {
    /// Long enough for a paragraph, short enough that quotes never add up to the book.
    static let maxLength = 1000
    static let noteMax = 500
    static let placeLabelMax = 200
    static let pinnedMax = 3

    static let coveredOnBook = "saved a quote. You haven't started this book."
    static let coveredOnProfile = "A quote from a book you haven't started."

    private static let opening: Set<Character> = ["\"", "\u{201C}", "\u{201E}", "\u{00AB}", "\u{2018}", "'"]
    private static let closing: Set<Character> = ["\"", "\u{201D}", "\u{00BB}", "\u{2019}", "'"]

    /// How long the database counts a passage as being (characters, not what the eye groups).
    static func length(_ text: String) -> Int { text.unicodeScalars.count }

    /// Tidies a passage someone typed, pasted, scanned or selected: soft hyphens and
    /// zero-width characters dropped, runs of spaces closed up, paragraphs kept on their own
    /// lines, and one pair of quotation marks around the whole thing removed (the app adds
    /// its own).
    static func clean(_ raw: String) -> String {
        var text = QuoteText.clean(raw)
        if text.count >= 2, let first = text.first, let last = text.last, opening.contains(first), closing.contains(last) {
            let inner = text.dropFirst().dropLast()
            // Only when the marks wrap the whole passage, not when it opens and closes with speech.
            if !inner.contains(where: { opening.contains($0) || closing.contains($0) }) {
                text = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    struct Place: Equatable {
        var percent: Double?
        var label: String?
    }

    /// Where a typed-in quote sits in the book. A page wins when the book's length is known,
    /// then a percent. A chapter alone places the quote at that chapter's end, so nobody still
    /// inside the chapter is shown it early; a chapter with a page or percent only names the place.
    static func resolvePlace(percent: Double?, page: Int?, totalPages: Int?, chapter: Chapters.Chapter?) -> Place {
        let typedPage = page.flatMap { $0 > 0 ? $0 : nil }
        if let typedPage, let totalPages, totalPages > 0 {
            let at = Double(min(typedPage, totalPages)) / Double(totalPages) * 100
            return Place(percent: Chapters.clamp(at), label: chapter?.title ?? "p. \(typedPage)")
        }
        if let percent, percent.isFinite {
            return Place(percent: Chapters.clamp(percent), label: chapter?.title ?? typedPage.map { "p. \($0)" })
        }
        if let chapter {
            return Place(percent: min(100, chapter.endPercent.rounded(.up)), label: chapter.title)
        }
        return Place(percent: nil, label: typedPage.map { "p. \($0)" })
    }

    /// "Chapter 12 · 34%", "p. 214 · 61%", "34%", or nothing when the place was never set.
    static func placeText(percent: Double?, label: String?) -> String? {
        let name = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let percent else { return name.isEmpty ? nil : name }
        let pct = percent <= 0 ? "Start" : percent >= 100 ? "The end" : "\(Int(percent.rounded(.down)))%"
        return name.isEmpty ? pct : "\(name) · \(pct)"
    }

    /// "2 quotes from further on. Keep reading to unlock them."
    static func lockedMessage(count: Int, next: Double? = nil) -> String? {
        guard count > 0 else { return nil }
        let what = count == 1 ? "1 quote" : "\(count) quotes"
        let place = next.map { ", the next at \(Int($0.rounded(.up)))%" } ?? ""
        return "\(what) from further on\(place). Keep reading to unlock \(count == 1 ? "it" : "them")."
    }

    /// On a profile, where the locked quotes can be from several books.
    static func lockedProfileMessage(count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1
            ? "1 more is from further on in a book you're reading."
            : "\(count) more are from further on in books you're reading."
    }

    /// A quote as text for the clipboard or a message, with who wrote it and where it's from.
    static func shareText(_ body: String, title: String, authors: [String] = []) -> String {
        QuoteText.quote(body, title: title, author: authors.first)
    }

    /// Why a quote can't be saved as it stands, or nil when it can.
    static func problem(body: String, percent: Double?, onlyMe: Bool) -> String? {
        if body.isEmpty { return "Type or paste the passage first." }
        let count = length(body)
        if count > maxLength {
            return "Quotes can be \(maxLength.formatted()) characters at most. This one is \(count.formatted())."
        }
        if !onlyMe, percent == nil {
            return "Say where in the book it is, so it stays hidden from friends who haven't got there. Or keep it to Only me."
        }
        return nil
    }

    /// Yours first is the database's order; this splits the list for the two headings.
    static func split(_ quotes: [SavedQuote]) -> (mine: [SavedQuote], others: [SavedQuote]) {
        (quotes.filter(\.mine), quotes.filter { !$0.mine })
    }

    /// Where a passage selected in the reader sits: the percent at its last character, so a
    /// friend only sees it once they have read all of it.
    static func readerPercent(atEnd percent: Double) -> Double {
        Chapters.clamp(percent)
    }

    /// The page a percent falls on in a copy of `totalPages` pages.
    static func page(at percent: Double, totalPages: Int) -> Int {
        max(1, Int((percent / 100 * Double(totalPages)).rounded()))
    }

    /// The page number a label like "p. 214" names.
    static func page(inLabel label: String?) -> Int? {
        guard let label, label.hasPrefix("p. ") else { return nil }
        let digits = label.dropFirst(3)
        return !digits.isEmpty && digits.allSatisfy(\.isNumber) ? Int(digits) : nil
    }
}
