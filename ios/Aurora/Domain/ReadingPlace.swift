import Foundation

// Your exact place in an ebook or comic, on every device. The shelf holds a percent, and a
// percent of a long book is several pages; this is the page itself, kept on the reader's
// account (the reading_places table) under the file's own key. Pure logic, so it can be tested.
//   * The place read last wins, wherever it was read and whether it is ahead or behind.
//   * Progress logged another way since (listening, a paper copy, a place set back by hand)
//     wins over it, as it does over this device's own page.
//   * It never moves the shelf, a race or a spoiler gate: those follow `ProgressSyncer` alone.

/// A page in a book file, and when the reader was there.
struct ReadingPlace: Codable, Hashable {
    /// An ebook: the chapter's place in the reading order, then characters into its text.
    var chapterIndex: Int?
    var offset: Int?
    var href: String?
    /// A comic: the page, counted from 0.
    var page: Int?
    /// How far that is (0–100), for a copy of the book the exact place doesn't fit.
    var percent: Double
    var readAt: Date

    /// Where the reader is in a file on this device. Nil for an audiobook, and for a book never opened.
    init?(of book: LocalBook) {
        guard !book.isAudio, let readAt = book.placeChangedAt else { return nil }
        self.readAt = readAt
        percent = min(100, max(0, book.percent))
        if let comic = book.comic {
            page = max(0, comic.page)
            return
        }
        // ReaderKit's saved position. A place from the old reader is sent once it has been migrated.
        struct Saved: Decodable {
            let v: Int
            let index: Int
            let offset: Int
            let href: String?
        }
        guard let json = book.lastLocatorJSON,
              let saved = try? JSONDecoder().decode(Saved.self, from: Data(json.utf8)), saved.v == 2
        else { return nil }
        chapterIndex = max(0, saved.index)
        offset = max(0, saved.offset)
        href = saved.href
    }

    init(chapterIndex: Int? = nil, offset: Int? = nil, href: String? = nil, page: Int? = nil, percent: Double, readAt: Date) {
        self.chapterIndex = chapterIndex
        self.offset = offset
        self.href = href
        self.page = page
        self.percent = percent
        self.readAt = readAt
    }
}

/// A place as it travels to and from the account.
struct PlaceRow: Codable, Equatable {
    var bookKey: String
    var chapterIndex: Int?
    var charOffset: Int?
    var href: String?
    var page: Int?
    var percent: Double
    var updatedAt: String
    /// The account's own clock when it took this place: where to ask from next time.
    var syncedAt: String?

    enum CodingKeys: String, CodingKey {
        case href, page, percent
        case bookKey = "book_key"
        case chapterIndex = "chapter_index"
        case charOffset = "char_offset"
        case updatedAt = "updated_at"
        case syncedAt = "synced_at"
    }

    init(_ place: ReadingPlace, bookKey: String) {
        self.bookKey = bookKey
        chapterIndex = place.chapterIndex
        charOffset = place.offset
        href = AnnotationLimits.clip(place.href, AnnotationLimits.href)
        page = place.page
        percent = place.percent
        updatedAt = AnnotationTime.string(place.readAt)
    }

    /// Every field every time but the account's own clock, so a batch has one shape.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bookKey, forKey: .bookKey)
        try c.encode(chapterIndex, forKey: .chapterIndex)
        try c.encode(charOffset, forKey: .charOffset)
        try c.encode(href, forKey: .href)
        try c.encode(page, forKey: .page)
        try c.encode(percent, forKey: .percent)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    /// Nil when its time can't be read.
    var place: ReadingPlace? {
        AnnotationTime.date(updatedAt).map {
            ReadingPlace(chapterIndex: chapterIndex, offset: charOffset, href: href, page: page, percent: percent, readAt: $0)
        }
    }
}

enum PlaceRules {
    enum Opening: Equatable {
        /// This device's own page.
        case saved
        /// Progress logged another way, by percent.
        case shelf(Double)
        /// The page read last, on another device.
        case other(ReadingPlace)
    }

    /// Where a book opens.
    static func opening(of book: LocalBook) -> Opening {
        guard let other = book.otherPlace, isNewer(other, than: book) else {
            return book.pendingShelfPercent.map(Opening.shelf) ?? .saved
        }
        // Reading there also moved the shelf, moments later and to about the same percent: that
        // is no reason to give up the exact page. Anything further off was logged another way.
        if let pending = book.pendingShelfPercent, let at = book.pendingShelfAt, at > other.readAt,
           abs(pending - other.percent) > 1 {
            return .shelf(pending)
        }
        return .other(other)
    }

    /// Whether the page this device had is worth a way back: it was really read here, and the
    /// new one is more than about a page from it.
    static func offersWayBack(from book: LocalBook, to place: ReadingPlace) -> Bool {
        if let page = place.page, let own = book.comic?.page { return own > 0 && abs(page - own) > 1 }
        return book.lastLocatorJSON != nil && book.percent > 0 && abs(place.percent - book.percent) > 1
    }

    /// The account answered after the book had opened: whether that place is worth offering. It
    /// is one the book would have opened at, more than about a page from where it did open.
    /// `book` is the book as it was just before opening, so a page turned since doesn't count.
    static func offersLate(_ place: ReadingPlace, for book: LocalBook) -> Bool {
        var known = book
        known.otherPlace = place
        guard opening(of: known) == .other(place) else { return false }
        switch opening(of: book) {
        case .other(let opened):
            if let page = place.page, let there = opened.page { return abs(page - there) > 1 }
            return abs(place.percent - opened.percent) > 1
        case .shelf(let percent):
            return abs(place.percent - percent) > 1
        case .saved:
            if let page = place.page { return abs(page - (book.comic?.page ?? 0)) > 1 }
            return abs(place.percent - book.percent) > 1
        }
    }

    static func isNewer(_ place: ReadingPlace, than book: LocalBook) -> Bool {
        guard let own = book.placeChangedAt else { return true }
        return place.readAt > own
    }

    /// The account's places for the files on this device: which books have one to open at.
    static func arrivals(_ rows: [PlaceRow], in books: [LocalBook]) -> [UUID: ReadingPlace] {
        var found: [UUID: ReadingPlace] = [:]
        for row in rows {
            guard let place = row.place else { continue }
            for book in books where !book.isAudio && book.bookKey == row.bookKey {
                guard book.isComic == (place.page != nil), isNewer(place, than: book) else { continue }
                if let already = found[book.id] ?? book.otherPlace, already.readAt >= place.readAt { continue }
                found[book.id] = place
            }
        }
        return found
    }

    /// What still has to be sent, one row for each file key (the place read last, when two
    /// files share one).
    static func unsent(in books: [LocalBook]) -> [(row: PlaceRow, book: UUID, readAt: Date)] {
        var newest: [String: (row: PlaceRow, book: UUID, readAt: Date)] = [:]
        for book in books {
            guard let key = book.bookKey, (1 ... AnnotationLimits.bookKey).contains(key.unicodeScalars.count),
                  let place = ReadingPlace(of: book), book.placeSentAt.map({ $0 < place.readAt }) ?? true,
                  newest[key].map({ $0.readAt < place.readAt }) ?? true
            else { continue }
            newest[key] = (PlaceRow(place, bookKey: key), book.id, place.readAt)
        }
        return newest.values.sorted { $0.readAt < $1.readAt }
    }
}

extension LocalBook {
    /// The reader turned a page here, so this is the place read last.
    mutating func placeMoved(now: Date = Date()) {
        placeChangedAt = AnnotationTime.stamp(after: placeChangedAt, now: now)
    }

    /// The reader chose `place`, offered while the book was open. That is later than both the
    /// last page turned here and the other device's own time, even within the same second.
    mutating func went(to place: ReadingPlace, now: Date = Date()) {
        let last = [placeChangedAt, place.readAt].compactMap { $0 }.max()
        percent = place.percent
        opened(at: .other(place))
        placeChangedAt = AnnotationTime.stamp(after: last, now: now)
    }

    /// The book has opened: what was waiting for that is used up. At another device's page,
    /// this device is now there too, with nothing new to send.
    mutating func opened(at opening: PlaceRules.Opening) {
        pendingShelfPercent = nil
        pendingShelfAt = nil
        otherPlace = nil
        guard case .other(let place) = opening else { return }
        placeChangedAt = place.readAt
        placeSentAt = place.readAt
    }
}
