import Foundation

/// What a club shows people who aren't in it: the books up for vote, or up next. An owner or admin
/// (every member, once Club settings says so) shares a picture and a link; the link is an invite,
/// bookworms.live/join/CODE, that also shows the books, so someone sees what they'd vote on before
/// they join. The database decides who may share and what a code shows
/// (20270404000100_club_showing.sql); this reads what it sends and holds the words. Mirrors
/// src/domain/club-showing.ts, whose test checks the words match.
///
/// Never on the link's page or the picture: members' names, who suggested what, or how the vote is going.
struct ClubShowing: Decodable, Equatable {
    enum Stage: String, Decodable { case nominating, voting, upNext = "up_next" }
    /// Where a Share button can sit.
    enum Place { case vote, upNext }

    struct ShownBook: Decodable, Equatable, Identifiable {
        let book: SpaceBook
        /// "Mystery · 342 pages": what the catalog knows. "" when it knows neither.
        let facts: String
        var id: UUID { book.id }

        private enum CodingKeys: String, CodingKey {
            case subjects
            case pageCount = "page_count"
            case comicKind = "comic_kind"
        }

        init(book: SpaceBook, facts: String = "") {
            self.book = book
            self.facts = facts
        }

        init(from decoder: Decoder) throws {
            book = try SpaceBook(from: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let subjects = try? c.decodeIfPresent([String].self, forKey: .subjects)
            let comic = try? c.decodeIfPresent(String.self, forKey: .comicKind)
            let pages = (try? c.decodeIfPresent(Int.self, forKey: .pageCount)) ?? 0
            let kind = Genres.of(own: nil, subjects: subjects, isComic: comic != nil).map(Genres.label)
            facts = [kind, pages > 0 ? Words.counted(pages, "page") : nil].compactMap { $0 }.joined(separator: " · ")
        }
    }

    let stage: Stage
    /// The open round's name ("February pick"). Nil while no round is open.
    let roundTitle: String?
    /// Every book there is; `books` has the first twelve.
    let total: Int
    let books: [ShownBook]
    /// Whether you may share it (only asked for a club you're in).
    let canShare: Bool

    private enum CodingKeys: String, CodingKey {
        case stage, total, books
        case roundTitle = "title"
        case canShare = "can_share"
    }

    init(stage: Stage, roundTitle: String?, total: Int, books: [ShownBook], canShare: Bool = false) {
        self.stage = stage
        self.roundTitle = roundTitle
        self.total = max(total, books.count)
        self.books = books
        self.canShare = canShare
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            stage: try c.decode(Stage.self, forKey: .stage),
            roundTitle: try? c.decodeIfPresent(String.self, forKey: .roundTitle),
            total: (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0,
            books: ((try? c.decodeIfPresent([Lossy<ShownBook>].self, forKey: .books)) ?? []).compactMap(\.value),
            canShare: (try? c.decodeIfPresent(Bool.self, forKey: .canShare)) ?? false
        )
    }

    // MARK: The link's page

    /// Whether the Share button is there: with the round while there is one, else on Up next.
    /// Nothing to show, no button.
    func shares(on place: Place) -> Bool {
        canShare && !books.isEmpty && (stage == .upNext) == (place == .upNext)
    }

    func heading(clubName: String) -> String {
        switch stage {
        case .voting: "Vote on our next book"
        case .nominating: "Help choose our next book"
        case .upNext: "Up next for \(clubName)"
        }
    }

    /// The line under the heading.
    var line: String {
        switch stage {
        case .voting: return "\(roundTitle ?? "The vote") is open now. Join to rank these."
        case .nominating:
            return total == 0 ? "Nothing suggested yet. Yours could be the first." : "\(Words.counted(total, "book")) so far. Add yours before voting opens."
        case .upNext:
            let titles = books.map(\.book.title)
            guard let first = titles.first else { return "Nothing lined up yet." }
            return titles.count > 1 ? "\(first) is next, then \(Words.listedShort(Array(titles.dropFirst())))." : "\(first) is next."
        }
    }

    /// The button that joins, by what joining lets you do.
    var joinLabel: String {
        switch stage {
        case .voting: "Join and vote"
        case .nominating: "Join and suggest a book"
        case .upNext: "Join and read along"
        }
    }

    /// The button for someone already in the club.
    var openLabel: String {
        switch stage {
        case .voting: "Go to the vote"
        case .nominating: "Suggest a book"
        case .upNext: "Open club"
        }
    }

    /// "3 more books once you join." Nil when they're all listed.
    var rest: String? {
        let left = total - books.count
        return left > 0 ? "\(Words.counted(left, "more book", "more books")) once you join." : nil
    }

    /// Where joining (or opening) lands: straight on the ballot while there's a round.
    static func route(_ clubId: UUID, _ showing: ClubShowing?) -> ClubRoute {
        guard let showing, showing.stage != .upNext else { return .club(clubId) }
        return .vote(clubId)
    }

    // MARK: Sharing it

    enum Share {
        static let button = "Share"
        /// Under the picture.
        static let note = "The link shows these books and your club's name to anyone who has it, and lets them join. It never shows members' names, who suggested what, or how the vote is going. A link works for up to 30 days."
        static let linkPrompt = "Or send only the link."
        static let linkButton = "Share the link"
        /// Beside such a link in the admins' list of invite links.
        static let listed = "Made with Share"
        static let problem = "The link couldn't be made. Check your connection and try again."
        static let notAllowed = "Only the owner and admins can share this. An admin can let everyone in Club settings."

        static func problem(_ message: String) -> String {
            message.contains("club_share_not_allowed") ? notAllowed : problem
        }

        static func fileName(clubName: String) -> String { "\(ShareCard.slug(clubName, or: "club"))-next-book.png" }

        /// Read out for the picture.
        static func alt(clubName: String, stage: Stage) -> String {
            stage == .upNext ? "What's up next for \(clubName), on a picture to share" : "The books \(clubName) is choosing from, on a picture to share"
        }
    }

    /// The switch in Club settings.
    enum MembersShare {
        static let title = "Sharing"
        static let body = "The owner and admins can share what the club is voting on, or what's up next, with a picture and a link. Anyone with the link can join. Switched on, every member can share it too. Switched off, links that members shared stop working."
        static let label = "Let every member share"
        static let problem = "Couldn't save. Only the owner and admins can change this."
    }
}
