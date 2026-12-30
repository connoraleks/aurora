import SwiftUI

/// The rows of Search and of a series' page: a picture in a column of its own, so every row's
/// text starts on one line whatever the picture is, then a title over what it is, then what you
/// can do with it. The website has the same (src/components/result-row.tsx, candidate-list.tsx).
enum ResultRow {
    /// The picture's column: as wide as a book's cover.
    static let lead: CGFloat = 48
    static let gap: CGFloat = 12
    /// The column at the row's end, for +, ⋯ and the chevron.
    static let end: CGFloat = 32

    /// "Book · Frank Herbert · 1969", without what isn't known.
    static func says(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Rows with a thin line between them, for the cards in Search.
struct DividedRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { RowDivider() }
            }
        }
    }
}

/// The inside of a row: its picture, title and line. `note` is a word about you: "Added to Want
/// to read".
struct ResultText<Lead: View>: View {
    let title: String
    var line = ""
    var note: String?
    /// The picture's column.
    var width = ResultRow.lead
    @ViewBuilder let lead: Lead

    var body: some View {
        HStack(spacing: ResultRow.gap) {
            // The words say what it is.
            lead.frame(width: width).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                if !line.isEmpty { Text(line).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                if let note { Text(note).font(.caption.weight(.medium)).foregroundStyle(Theme.ink) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// The label of a row that leads somewhere (a series, a comic, an author, a club, a page of the
/// app), with a chevron. It goes in a `NavigationLink` or a `Button` with `.buttonStyle(.plain)`.
struct ResultOpens<Lead: View>: View {
    let title: String
    var line = ""
    @ViewBuilder let lead: Lead

    var body: some View {
        HStack(spacing: ResultRow.gap) {
            ResultText(title: title, line: line) { lead }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkFaint)
                .frame(width: ResultRow.end)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// A mark at a row's end: 32 points wide, taking a 44-point tap.
struct RowEndMark: ViewModifier {
    /// In a circle: the + that adds.
    var circled = false

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.bold))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(Theme.ink)
            .frame(width: ResultRow.end, height: ResultRow.end)
            .background { if circled { Circle().fill(Theme.surface) } }
            .overlay { if circled { Circle().stroke(Theme.line) } }
            .modifier(OnCardWhen(filled: circled))
            .padding(6)
            .contentShape(Rectangle())
            .padding(-6)
    }
}

/// A series as its first books one behind the other, the first in front. As wide as a book's
/// cover in the same list; `large` for the series' own page.
struct SeriesStack: View {
    let name: String
    let books: [SeriesSummary.Cover]
    var large = false

    var body: some View {
        let covers = books.isEmpty ? [SeriesSummary.Cover(title: name, authors: [], coverUrl: nil)] : Array(books.prefix(SeriesSearch.covers))
        let width: CGFloat = large ? 64 : 32
        ZStack(alignment: .leading) {
            ForEach(Array(covers.enumerated()), id: \.offset) { at, book in
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)),
                              width: width, lit: true, shadowStrength: at == 0 ? 1 : 0.4)
                    .scaleEffect(1 - 0.05 * CGFloat(at))
                    .offset(x: width / 4 * CGFloat(at))
                    .zIndex(Double(-at))
            }
        }
        .frame(width: width * 1.5, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// One of your own books: opens its page, and ⋯ has what holding it does.
struct LibraryResultRow: View {
    let entry: ShelfEntry
    /// Its title here: "2. Dune Messiah" on a series' page.
    var title: String?
    let line: String

    var body: some View {
        let cover = entry.coverUrl.flatMap(URL.init(string:))
        HStack(spacing: ResultRow.gap) {
            NavigationLink(value: BookRoute(bookId: entry.bookId)) {
                ResultText(title: title ?? entry.book.title, line: line) {
                    BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: cover, width: ResultRow.lead)
                }
            }
            .zoomsFromCover(of: entry.bookId)
            BookMoreButton(entry: entry)
        }
        .padding(.vertical, 8)
        // Before the hold menu, as on Home: see `alsoReading`.
        .bookSwipeActions(ifOwn: entry)
        .bookMenu(bookId: entry.bookId, title: entry.book.title, author: entry.book.authors.first, coverURL: cover, known: entry)
    }
}

/// The books added from a list of catalog results, and the ways to add one: the list's rows
/// share it (useCandidates on the website).
@MainActor
@Observable
final class AddedBooks {
    struct Added: Equatable {
        let bookId: UUID
        var status: String

        var note: String {
            switch status {
            case "reading": "Reading now"
            case "finished": "Added to Read"
            default: "Added to Want to read"
            }
        }
    }

    /// By candidate id, with the page each got.
    private(set) var books: [String: Added] = [:]
    /// The one being added or opened.
    private(set) var busy: String?
    /// A book whose page is ready to open (`.opensPage`).
    var opened: BookRoute?
    var error: String?
    @ObservationIgnored let via: UsageStats.BookVia

    init(via: UsageStats.BookVia = .search) { self.via = via }

    subscript(_ book: BookCandidate) -> Added? { books[book.id] }

    func mark(_ id: String, bookId: UUID, status: String) {
        Motion.run { books[id] = Added(bookId: bookId, status: status) }
    }

    func want(_ book: BookCandidate, api: AuroraAPI, shelf: ShelfModel) {
        work(on: book, shelf: shelf) {
            let bookId = try await api.shelve(candidate: book, status: "want_to_read", via: self.via).bookId
            self.mark(book.id, bookId: bookId, status: "want_to_read")
        }
    }

    /// "Reading it now?": a book you'd already started.
    func readNow(_ book: BookCandidate, api: AuroraAPI, shelf: ShelfModel) {
        work(on: book, shelf: shelf) {
            guard let bookId = self.books[book.id]?.bookId else { return }
            _ = try await api.place(bookId: bookId, status: "reading", pages: book.pageCount, via: self.via)
            self.mark(book.id, bookId: bookId, status: "reading")
        }
    }

    /// Opens the book's page, which it gets now if it had none.
    func open(_ book: BookCandidate, api: AuroraAPI) {
        guard busy == nil else { return }
        if let bookId = books[book.id]?.bookId ?? book.bookId {
            opened = BookRoute(bookId: bookId)
            return
        }
        busy = book.id
        Task {
            await perform(errors) { self.opened = BookRoute(bookId: try await api.upsertBook(book)) }
            busy = nil
        }
    }

    private var errors: Binding<String?> { Binding(get: { self.error }, set: { self.error = $0 }) }

    private func work(on book: BookCandidate, shelf: ShelfModel, _ change: @escaping () async throws -> Void) {
        guard busy == nil else { return }
        busy = book.id
        Task {
            if await performed(errors, change) { Haptics.success() }
            busy = nil
            await shelf.refresh()
        }
    }
}

/// A book from a catalog: a tap opens its page (so you can look before you add), + puts it on Want
/// to read, and "Reading it now?" then takes the button's place, for a book you've already
/// started. Holding the row has the rest.
struct CandidateRow: View {
    let api: AuroraAPI
    let book: BookCandidate
    /// Its title here: "2. Dune Messiah" on a series' page.
    var title: String?
    let line: String
    let added: AddedBooks
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How wide the row is, and the width from which "Reading it now?" fits beside a title.
    /// Narrower (an iPhone, the folded Duo) it goes under it, so the title has the room.
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var roomy: CGFloat = 420

    /// The candidate as a row says it: "Book · Frank Herbert · 1969".
    static func line(_ book: BookCandidate, kind: String? = nil) -> String {
        ResultRow.says(kind, book.authors.joined(separator: ", "), book.publishedYear.map(String.init))
    }

    var body: some View {
        let mine = added[book]
        let asks = mine?.status == "want_to_read"
        let asksBelow = asks && (width < roomy || dynamicTypeSize.isAccessibilitySize)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: ResultRow.gap) {
                Button { added.open(book, api: api) } label: {
                    ResultText(title: title ?? book.title, line: line, note: mine?.note ?? book.knownLabel) {
                        BookCoverView(title: book.title, author: book.authors.first, url: cover, width: ResultRow.lead)
                    }
                }
                .buttonStyle(.plain)
                if mine == nil && book.shelf == nil {
                    add
                } else if asks && !asksBelow {
                    readingItNow
                } else if mine == nil, let entry = book.bookId.flatMap({ shelf.entry(bookId: $0) }) {
                    BookMoreButton(entry: entry)
                }
            }
            if asksBelow {
                // In line with the title.
                readingItNow.padding(.leading, ResultRow.lead + ResultRow.gap)
            }
        }
        .disabled(added.busy != nil)
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .modifier(CandidateHold(book: book, bookId: mine?.bookId ?? book.bookId, added: added, open: { added.open(book, api: api) }))
    }

    private var cover: URL? { book.coverUrl.flatMap(URL.init(string:)) }

    private var add: some View {
        Button { added.want(book, api: api, shelf: shelf) } label: {
            ZStack {
                if added.busy == book.id { ProgressView().controlSize(.small) } else { Image(systemName: "plus") }
            }
            .modifier(RowEndMark(circled: true))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Want to read \(book.title)")
        .accessibilityInputLabels(["Want to read", "Add"])
    }

    private var readingItNow: some View {
        Button("Reading it now?") { added.readNow(book, api: api, shelf: shelf) }
            .buttonStyle(.smallPill)
            .fixedSize()
            .accessibilityHint("Moves \(book.title) to Reading now")
    }
}

/// Holding a catalog row: the menu of a book with a page, or the one that makes it first.
private struct CandidateHold: ViewModifier {
    let book: BookCandidate
    let bookId: UUID?
    let added: AddedBooks
    let open: () -> Void

    func body(content: Content) -> some View {
        if let bookId {
            content.bookMenu(bookId: bookId, title: book.title, author: book.authors.first, coverURL: book.coverUrl.flatMap(URL.init(string:)))
        } else {
            content.bookMenu(candidate: book, via: added.via, onOpen: open) { added.mark(book.id, bookId: $0, status: $1) }
        }
    }
}

/// Books from a catalog, one under the other.
struct CandidateRows: View {
    let api: AuroraAPI
    let books: [BookCandidate]
    let added: AddedBooks

    var body: some View {
        DividedRows(books) { CandidateRow(api: api, book: $0, line: CandidateRow.line($0), added: added) }
    }
}

/// Google asks for this line wherever its results show.
struct GoogleBooksCredit: View {
    let books: [BookCandidate]

    var body: some View {
        if books.contains(where: { $0.googleBooksId != nil }) {
            Text("Some results powered by Google.").font(.caption2).foregroundStyle(Theme.inkFaint)
        }
    }
}

/// A series: opens its page.
struct SeriesResultRow: View {
    let match: SeriesMatch
    /// "Series", in a list with every kind.
    var kind: String?

    var body: some View {
        NavigationLink(value: match.route) {
            ResultOpens(title: match.series.name, line: ResultRow.says(kind, match.facts)) {
                SeriesStack(name: match.series.name, books: match.series.books)
            }
        }
        .buttonStyle(.plain)
    }
}

/// An author: opens their page.
struct AuthorResultRow: View {
    let author: AuthorMatch
    var kind: String?

    var body: some View {
        NavigationLink(value: author.route) {
            ResultOpens(title: author.name, line: ResultRow.says(kind, author.facts)) {
                AvatarImage(url: author.catalog?.photoUrl, name: author.name).frame(width: 40, height: 40)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A comic series or a single issue: opens the comic sheet on it, where it can be added. The
/// comic database has no cover for a series, so its name is drawn on one.
struct ComicResultRow: View {
    let title: String
    let facts: String
    var coverUrl: String?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ResultOpens(title: title, line: facts) {
                BookCoverView(title: title, url: coverUrl.flatMap(URL.init(string:)), width: ResultRow.lead)
            }
        }
        .buttonStyle(.plain)
    }
}

/// One of your clubs: opens it.
struct ClubResultRow: View {
    let club: ClubSummary
    var kind: String?

    var body: some View {
        NavigationLink(value: ClubRoute.club(club.id)) {
            ResultOpens(title: club.name, line: ResultRow.says(kind, Words.counted(club.memberCount, "member"))) {
                if club.look.emblem != nil {
                    ClubEmblemView(look: club.look, size: 40, decorative: true)
                } else {
                    AvatarImage(url: nil, name: club.name).frame(width: 40, height: 40)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Someone on Book Worms: opens their profile, and `action` is the button beside them.
struct PersonResultRow<Action: View>: View {
    let person: Person
    let line: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: ResultRow.gap) {
            NavigationLink(value: PersonRoute(username: person.username)) {
                ResultText(title: person.displayName, line: line) {
                    AvatarImage(url: person.avatarUrl, name: person.displayName).frame(width: 40, height: 40)
                }
            }
            .buttonStyle(.plain)
            action.fixedSize()
        }
        .padding(.vertical, 8)
    }
}

/// A page of the app.
struct PlaceResultRow: View {
    let place: SearchPlace
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ResultOpens(title: place.title, line: "In Book Worms") {
                Image(systemName: place.symbol)
                    .font(.body)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.surfaceSunken))
            }
        }
        .buttonStyle(.plain)
    }
}
