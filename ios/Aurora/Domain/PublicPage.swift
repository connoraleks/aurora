import Foundation

/// The page friends can open without an account: a small version of a reader's page, at the
/// address printed on their library card. Off until the reader switches it on, and closed while
/// their reading is set to "Only me". The database decides what is on it (public.public_page).
/// In the app it's what someone sees of a library that isn't shared with them. Mirrors
/// src/domain/public-page.ts, whose test checks the words match.
struct PublicPage: Decodable, Equatable {
    struct ReadingBook: Decodable, Equatable, Identifiable {
        let book: SpaceBook
        /// Whole percent, rounded down like every percent in the app.
        let percent: Int
        var id: UUID { book.id }

        enum CodingKeys: String, CodingKey { case percent }

        init(book: SpaceBook, percent: Int) {
            self.book = book
            self.percent = percent
        }

        init(from decoder: Decoder) throws {
            book = try SpaceBook(from: decoder)
            let sent = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Double.self, forKey: .percent)
            percent = Int(max(0, min(100, sent ?? 0)).rounded(.down))
        }
    }

    struct FinishedBook: Decodable, Equatable, Identifiable {
        let book: SpaceBook
        /// 1 to 10 (half stars), or nil when not rated.
        let rating: Int?
        var id: UUID { book.id }

        enum CodingKeys: String, CodingKey { case rating }

        init(book: SpaceBook, rating: Int?) {
            self.book = book
            self.rating = rating
        }

        init(from decoder: Decoder) throws {
            book = try SpaceBook(from: decoder)
            let sent = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .rating)
            rating = sent.flatMap { $0 > 0 ? $0 : nil }
        }
    }

    let topBooks: [SpaceBook]
    let reading: [ReadingBook]
    let finished: [FinishedBook]
    /// The reader keeps their dates to themselves: `finished` is their best rated, not their latest.
    let datesHidden: Bool

    enum CodingKeys: String, CodingKey {
        case reading, finished
        case topBooks = "top_books"
        case datesHidden = "dates_hidden"
    }

    init(topBooks: [SpaceBook], reading: [ReadingBook], finished: [FinishedBook], datesHidden: Bool) {
        self.topBooks = topBooks
        self.reading = reading
        self.finished = finished
        self.datesHidden = datesHidden
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        topBooks = (try? c.decodeIfPresent([SpaceBook].self, forKey: .topBooks)) ?? []
        reading = (try? c.decodeIfPresent([ReadingBook].self, forKey: .reading)) ?? []
        finished = (try? c.decodeIfPresent([FinishedBook].self, forKey: .finished)) ?? []
        datesHidden = (try? c.decodeIfPresent(Bool.self, forKey: .datesHidden)) ?? false
    }

    var isEmpty: Bool { topBooks.isEmpty && reading.isEmpty && finished.isEmpty }

    /// Over the finished books.
    var finishedHeading: String { datesHidden ? "Books they rated highest" : "Latest books" }

    // MARK: The switch, on the library card and in Settings

    static let switchLabel = "Let anyone open my page"
    static let openHint =
        "People without an account can open your page from its link. They see your name, photo, bookplate, Top 8, what you're reading and your latest books with your ratings. They never see private books, reviews, quotes, dates or friends."
    static let onlyMeHint = "Your reading is set to Only me, so your page stays closed to everyone else."

    /// Under the switch: what it does, or why it can't do it now.
    static func hint(shelfVisibility: String) -> String {
        shelfVisibility == "only_me" ? onlyMeHint : openHint
    }
}

/// Your own setting: whether the page is switched on, and who can see your reading, which can
/// close it whatever the switch says.
struct PublicPageChoice: Equatable {
    var isOn: Bool
    var shelfVisibility: String
}
