import Foundation

/// Reading moments as pictures to share: a finished book, a reading streak, a club's pick, a
/// club's finish (ClubFinish), a year in books, a month in books (MonthWrap), a reader portrait, a library card, the bookmark,
/// stack and top shelf (ReadingPicture), a year in color (YearColor), a reading match with a friend (ReadingMatch), the books up for a
/// vote (PickVote), and what a club is voting on or has up next (ClubShowing). The website draws them (POST /api/v1/share-card) from the reader's own data,
/// square or tall, Night or Paper, the same shapes and looks as the quote card (QuoteCard), so
/// a picture looks the same from the app and the site. Mirrors src/domain/share-card.ts.
/// Each picture carries bookworms.live and never the reader's name. The one exception is the
/// library card, a picture of the reader's own page: both its sides carry their name and their page's
/// address unless they switch the name off. A reading match has both friends' first names only
/// when the sharer switches them on.
enum ShareCard {
    enum Moment: Equatable {
        case finished(bookId: UUID, title: String)
        case streak(days: Int)
        case clubPick(clubBookId: UUID, bookId: UUID, clubName: String, title: String)
        /// A book the club finished, with everyone's rating as a dot and nobody named.
        case clubFinish(clubBookId: UUID, bookId: UUID, clubName: String)
        case year(Int)
        /// A monthly wrap: the month (YYYY-MM), its title ("November 2026"), the numbers picked
        /// and whether the month's covers are drawn.
        case month(month: String, title: String, show: [MonthWrap.Stat], covers: Bool)
        case portrait
        /// Your library card: bookplate, Top 8, your portrait's headline and, when `named`, your
        /// name, handle and page address.
        case libraryCard(username: String, named: Bool)
        /// The library card's back: your latest finishes, stamped in with their dates and stars.
        case checkoutCard(username: String, named: Bool)
        /// Today's bookmark, the stack or the top shelf.
        case reading(ReadingPicture)
        /// A square for every day of the year, in the color of the book being read.
        case yearColor(Int)
        /// How well your ratings match a friend's. Names nobody unless `named`.
        case readingMatch(friendId: UUID, named: Bool)
        /// The books up for your vote, with its address; once it's over, the count.
        case pickVote(code: String)
        /// What a club is voting on or has up next (ClubShowing). Its link lets people join.
        case clubShowing(clubId: UUID, clubName: String, stage: ClubShowing.Stage, code: String)
        /// A club's own card (ClubRoom): its emblem, what it has read and books in common.
        case clubCard(clubId: UUID, clubName: String)
    }

    /// A link to send without the picture, last on the sheet: its address, the line over the
    /// button and the button.
    struct PlainLink: Equatable {
        let url: URL
        let prompt: String
        let label: String
    }

    /// Your page's, under the library card.
    static func profilePlainLink(username: String) -> PlainLink {
        PlainLink(url: profileLink(username: username), prompt: "Or send only the link to your page.", label: "Share my profile")
    }

    static func profileLink(username: String) -> URL {
        AppConfig.webURL.appending(path: "people/\(username)")
    }

    /// One picture to ask for. Identifiable so a sheet can be shown for it.
    struct Request: Identifiable, Equatable {
        let id = UUID()
        let moment: Moment

        init(_ moment: Moment) { self.moment = moment }

        /// The body sent to the website, without the shape and look (and, for a month, without
        /// the picked numbers and the covers switch, and a library card's or reading match's name switch, which
        /// aren't text: see `shareCard`).
        var payload: [String: String] {
            switch moment {
            case .finished(let bookId, _): ["kind": "finished", "bookId": bookId.uuidString.lowercased()]
            case .streak: ["kind": "streak", "tz": TimeZone.current.identifier]
            case .clubPick(let clubBookId, _, _, _): ["kind": "club_pick", "clubBookId": clubBookId.uuidString.lowercased()]
            case .clubFinish(let clubBookId, _, _): ["kind": "club_finish", "clubBookId": clubBookId.uuidString.lowercased()]
            case .year(let year): ["kind": "year", "year": String(year)]
            case .month(let month, _, _, _): ["kind": "month", "month": month, "tz": TimeZone.current.identifier]
            case .portrait: ["kind": "portrait", "tz": TimeZone.current.identifier]
            case .libraryCard: ["kind": "library_card", "tz": TimeZone.current.identifier]
            case .checkoutCard: ["kind": "checkout_card", "tz": TimeZone.current.identifier]
            case .reading(let picture): ["kind": picture.rawValue, "tz": TimeZone.current.identifier]
            case .yearColor(let year): ["kind": "year_color", "year": String(year), "tz": TimeZone.current.identifier]
            case .readingMatch(let friendId, _): ["kind": "reading_match", "friendId": friendId.uuidString.lowercased()]
            // The website draws your latest vote: the only one the app ever shows.
            case .pickVote: ["kind": "pick_vote"]
            case .clubShowing(let clubId, _, _, _): ["kind": "club_showing", "clubId": clubId.uuidString.lowercased()]
            case .clubCard(let clubId, _): ["kind": "club_card", "clubId": clubId.uuidString.lowercased(), "tz": TimeZone.current.identifier]
            }
        }

        /// "piranesi-finished.png", "reading-streak.png", "the-night-owls-pick.png", "2026-in-books.png",
        /// "november-2026-in-books.png", "reader-portrait.png", "library-card.png"
        var fileName: String {
            switch moment {
            case .finished(_, let title): "\(ShareCard.slug(title, or: "book"))-finished.png"
            case .streak: "reading-streak.png"
            case .clubPick(_, _, let clubName, _): "\(ShareCard.slug(clubName, or: "club"))-pick.png"
            case .clubFinish(_, _, let clubName): "\(ShareCard.slug(clubName, or: "club"))-ratings.png"
            case .year(let year): "\(year)-in-books.png"
            case .month(_, let title, _, _): "\(ShareCard.slug(title, or: "month"))-in-books.png"
            case .portrait: "reader-portrait.png"
            case .libraryCard: "library-card.png"
            case .checkoutCard: CheckoutCard.fileName
            case .reading(let picture): picture.fileName
            case .yearColor(let year): YearColor.fileName(year)
            case .readingMatch: ReadingMatch.fileName
            case .pickVote: PickVote.Picture.fileName
            case .clubShowing(_, let clubName, _, _): ClubShowing.Share.fileName(clubName: clubName)
            case .clubCard(_, let clubName): "\(ShareCard.slug(clubName, or: "club"))-club-card.png"
            }
        }

        /// A page sent along with the picture, so chats show a link people can tap (text inside
        /// a picture can't be tapped anywhere): the book's page, your own page for a library card
        /// that names you, the vote's page, or the website for the rest. A club's card goes alone:
        /// a club has no page for people outside it.
        var link: URL? {
            switch moment {
            case .finished(let bookId, _), .clubPick(_, let bookId, _, _), .clubFinish(_, let bookId, _):
                AppConfig.bookURL(bookId)
            case .libraryCard(let username, true), .checkoutCard(let username, true):
                ShareCard.profileLink(username: username)
            case .pickVote(let code):
                PickVote.link(code: code)
            case .clubShowing(_, _, _, let code):
                InviteCode.link(code)
            case .clubCard:
                nil
            case .streak, .year, .month, .portrait, .libraryCard, .checkoutCard, .reading, .yearColor, .readingMatch:
                AppConfig.webURL
            }
        }

        /// The link alone, for a picture whose link is worth sending without it.
        var plainLink: PlainLink? {
            guard case .clubShowing = moment, let link else { return nil }
            return PlainLink(url: link, prompt: ClubShowing.Share.linkPrompt, label: ClubShowing.Share.linkButton)
        }

        /// Read out for the picture.
        var accessibilityLabel: String {
            switch moment {
            case .finished(_, let title): "\(title), finished, on a picture"
            case .streak(let days): "A \(days)-day reading streak on a picture"
            case .clubPick(_, _, let clubName, let title): "\(clubName) reading \(title), on a picture"
            case .clubFinish: ClubFinish.alt
            case .year(let year): "The books you finished in \(year) on a picture"
            case .month(_, let title, _, _): "Your reading in \(title) on a picture"
            case .portrait: "Your reader portrait on a picture"
            case .libraryCard(_, let named): named ? "Your library card, with your name, on a picture" : "Your library card, without your name, on a picture"
            case .checkoutCard: CheckoutCard.alt
            case .reading(let picture): picture.alt
            case .yearColor: YearColor.alt
            case .readingMatch: ReadingMatch.alt
            case .pickVote: PickVote.Picture.alt
            case .clubShowing(_, let clubName, let stage, _): ClubShowing.Share.alt(clubName: clubName, stage: stage)
            case .clubCard(_, let clubName): RoomWords.cardAlt(clubName: clubName)
            }
        }

        /// What the picture shows, under it in the sheet.
        var footnote: String {
            switch moment {
            case .finished: "The picture shows the book, your rating and how long it took. It doesn't name you."
            case .streak: "The picture shows your streak and the last four weeks. It doesn't name you."
            case .clubPick: "Shows the club's name, the book, the finish-by date and the next meeting's time, never its place."
            case .clubFinish: ClubFinish.note
            case .year: "Every book you finished that year counts, imports included. It doesn't name you."
            case .month: "Imported books count as finished. Pages, time and days come from what you logged. It doesn't name you."
            case .portrait: "The picture shows your portrait as it reads on your page. It doesn't name you."
            case .libraryCard(_, true): "The card shows your name, your @handle, your bookplate, your Top 8 and your reader portrait's headline. Switch off your name to share it without."
            case .libraryCard: "The card shows your bookplate, your Top 8 and your reader portrait's headline. It doesn't name you."
            case .checkoutCard(_, let named): CheckoutCard.note(named: named)
            case .reading(let picture): picture.note
            case .yearColor: YearColor.note
            case .readingMatch(_, let named): ReadingMatch.note(named: named)
            case .pickVote: PickVote.Picture.note
            case .clubShowing: ClubShowing.Share.note
            case .clubCard: RoomWords.cardNote
            }
        }

        /// A sticker: one shape cut out of its background, to go over the reader's own photo.
        var isCutOut: Bool { moment == .reading(.bookmark) }
    }

    /// The year so far, and in January last year too: that's when a year in books gets shared.
    static func shareableYears(today: Date = Date(), booksThisYear: Int, calendar: Calendar = .current) -> [Int] {
        let year = calendar.component(.year, from: today)
        var years: [Int] = []
        if calendar.component(.month, from: today) == 1 { years.append(year - 1) }
        if booksThisYear > 0 { years.append(year) }
        return years
    }

    static func slug(_ text: String, or fallback: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let words = folded
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
            .split(separator: " ")
            .map { String($0) }
        let slug = String(words.joined(separator: "-").prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? fallback : slug
    }
}
