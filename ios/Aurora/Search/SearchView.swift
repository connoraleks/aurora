import SwiftUI

/// The Search tab: one box for everything, the same as the website's /search. Top Results mixes
/// the best of every kind in one list (TopResults), so nobody says first what they're looking
/// for; a pill enters one kind. Your own library, its authors and series and your clubs match as
/// you type (SearchMatch); books, series, authors and comics come from the catalogs through the
/// website, people from Book Worms. Every row does something where it stands: + adds a book, ⋯ or
/// holding it has the rest, and a tap opens its page, so you can look before you add.
struct SearchView: View {
    let api: AuroraAPI
    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var scope = SearchScope.all
    @State private var showsSettings = false
    @State private var customizingTheme = false
    @State private var error: String?
    // What the last search found.
    @State private var books: [BookCandidate] = []
    @State private var booksQuery = ""
    @State private var booksState = LoadState.idle
    @State private var authors: [AuthorSummary] = []
    @State private var authorsQuery = ""
    @State private var series: [SeriesSummary] = []
    @State private var seriesQuery = ""
    @State private var comicSeries: [ComicSeries] = []
    @State private var comicIssues: [ComicIssue] = []
    @State private var comicsQuery = ""
    @State private var comicsState = LoadState.idle
    @State private var comicsError: String?
    @State private var people: [Person] = []
    @State private var peopleQuery = ""
    // Loaded once, when the tab first opens.
    @State private var clubs: [ClubSummary] = []
    @State private var overview = FriendsOverview()
    /// Accept and add taps the server hasn't answered yet (see `FriendTaps`).
    @State private var taps = FriendTaps()
    /// The friend lists as they show: what the server last said, with those taps counted.
    private var shownOverview: FriendsOverview { taps.shown(overview) }
    @State private var friendBooks: [FriendBook] = []
    /// For "Invite a friend", once a search for someone finds nobody.
    @State private var myUsername: String?
    @State private var loaded = false
    // Done from here.
    @State private var added = AddedBooks()
    @State private var comicSearch: ComicSearchRequest?
    /// The words "Add it by hand" was tapped for.
    @State private var byHand: ByHandRequest?
    @State private var startingClub = false
    @State private var importingBooks = false
    @State private var showsPlaces = false
    /// The box is ready to type in ("Find a book" from elsewhere in the app).
    @State private var typing = false
    /// Searches made on this phone, newest first (JSON list). Never leaves the phone.
    @AppStorage("search.recent") private var recentJSON = "[]"
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.usesSideColumn) private var usesSideColumn
    @Environment(DeepLinks.self) private var links
    /// To the tab that opened Search (+ in the Library), nil when its own tab did.
    @Environment(\.tabBack) private var back

    enum LoadState { case idle, loading, done, failed }

    struct FriendBook: Identifiable {
        let book: BookSummary
        let who: String
        var id: UUID { book.id }
    }

    struct ComicSearchRequest: Identifiable {
        let query: String
        /// What the sheet opens on.
        let start: BookSearchSheet.ComicStart
        var id: String {
            switch start {
            case .series(let series): "series \(series.id)"
            case .issue(let issue): "issue \(issue.id)"
            }
        }
    }

    struct ByHandRequest: Identifiable {
        let title: String
        var id: String { title }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var searching: Bool { trimmed.count >= SearchMatch.minQuery }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    scopes
                    if searching { results } else { beforeTyping }
                }
                // The search box above starts and ends where the results do.
                .navigationBarFollowsColumn()
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                // Centered when flat; one pane, not across the crease, when the Duo is half open.
                .readableColumn(720)
                // Already at the top, one more tap on Search is ready to type.
                .toTopOnTabTap(search: $typing)
            }
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Search")
            .toolbar {
                TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                               settings: { showsSettings = true })
            }
            .onChange(of: typing) { _, open in if !open { canceled() } }
            // Always under the title: left to itself iOS 27 shows no box on iPhone (nor on the
            // Duo, where the tab bar is hidden) and only a magnifier on iPad.
            .searchable(text: $query, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Books, series, comics, people")
            .searchHint("Books, series, comics, people", typed: query)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { remember() }
            .task { await loadOnce() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await search() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await searchSeries() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await searchComics() }
            // A book from a catalog, once it has a page.
            .opensPage($added.opened)
            .socialDestinations(api: api)
            .notificationsDestination(path: $path)
            .navigationDestination(for: SearchPlace.self) { place in
                switch place {
                case .whatsNew: WhatsNewListView()
                case .audible: AudibleAutoLogView()
                case .widgets: WidgetsPage()
                // The rest open a sheet or another tab (see `go`).
                default: EmptyView()
                }
            }
            .usageScreen("Search")
            .usageNoResults(.book, when: searching && (all || scope == .books) && booksState == .done && books.isEmpty)
            .usageNoResults(.comic, when: searching && scope == .comics && comicsState == .done && comicSeries.isEmpty && comicIssues.isEmpty)
            .usageNoResults(.people, when: searching && scope == .people && peopleQuery == trimmed && peopleMatches.isEmpty)
            // Opening anything from the results counts as using the search.
            .onChange(of: path.count) { old, new in
                if old == 0, new > 0, searching { remember() }
            }
            // So does adding one from them.
            .onChange(of: added.books.count) { if searching { remember() } }
            // "Search for this" from elsewhere in the app (and the screenshot harness).
            .onChange(of: links.pending, initial: true) { _, route in
                switch route {
                case .search(let words):
                    links.pending = nil
                    path = NavigationPath()
                    if !words.isEmpty {
                        scope = .all
                        query = words
                    }
                case .findBook:
                    links.pending = nil
                    path = NavigationPath()
                    scope = .all
                    query = ""
                    // Once the tab has come forward: a box that isn't on screen yet can't take the keyboard.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        typing = true
                    }
                case .author(let author):
                    links.pending = nil
                    path = NavigationPath([author])
                case .series(let series):
                    links.pending = nil
                    path = NavigationPath([series])
                default:
                    break
                }
            }
        }
        // The arrow puts the keyboard away too, or Search would open with it next time.
        .environment(\.tabBack, back.map { back in
            TabBack(title: back.title) {
                typing = false
                back.go()
            }
        })
        // Holding a book's cover anywhere under this tab opens its menu (BookMenu.swift).
        .bookActions(api: api)
        .popsToRoot(on: .search, path: $path)
        .settingsSheet(isPresented: $showsSettings, api: api)
        .sheet(item: $comicSearch) { request in
            BookSearchSheet(api: api, purpose: .shelf, initialQuery: request.query, initialMode: .comics, comicStart: request.start) { await shelf.refresh() }
        }
        .sheet(item: $byHand) { request in
            BookSearchSheet(api: api, purpose: .shelf, initialQuery: request.title, startsByHand: true) { await shelf.refresh() }
        }
        // Over your results, so closing one comes back to them.
        .sheet(isPresented: $importingBooks) {
            ImportBooksView(api: api) { await shelf.refresh() }
        }
        .sheet(isPresented: $customizingTheme) { CustomizePageSheet(api: api, startStep: .theme) }
        .sheet(isPresented: $showsPlaces) { PlacesSheet() }
        .sheet(isPresented: $startingClub) {
            NewClubSheet(api: api) { id in
                clubs = (try? await api.myClubs()) ?? clubs
                path.append(ClubRoute.club(id))
            }
        }
        .errorAlert($error)
        .errorAlert($added.error)
    }

    /// The search was canceled: back to the tab that opened it. Canceling empties the box, so words
    /// still in it, or a page or sheet opened from here, mean the reader isn't done.
    private func canceled() {
        guard let back else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            if !typing, path.isEmpty, query.isEmpty, byHand == nil, !importingBooks, !showsSettings { back.go() }
        }
    }

    // MARK: Scopes

    /// One line of pills, whatever the width: past the edge they fade, as the page's other rows do.
    private var scopes: some View {
        PageRow {
            HStack(spacing: 8) { scopePills }.padding(.vertical, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to search")
    }

    private var scopePills: some View {
        ForEach(SearchScope.allCases) { item in
            Button(item.title) { scope = item }
                .buttonStyle(.smallPill(selected: scope == item))
                .accessibilityAddTraits(scope == item ? [.isSelected] : [])
        }
    }

    // MARK: Before typing

    @ViewBuilder private var beforeTyping: some View {
        switch scope {
        case .books:
            hint("Search by title, author or ISBN. Tap a book to see its page before you add it.")
            byHandRow
        case .authors:
            hint("Search authors by name. Tap one to see their books, yours first.")
        case .series:
            hint("Search series by name. Tap one to see every book in order, yours marked.")
        case .comics:
            hint("Search comics by series, or series and issue: Saga, Saga 12, Batman 2016.")
        default:
            if !recent.isEmpty {
                BookPageCard(title: "Recent") {
                    Button("Clear") { recentJSON = "[]" }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.pageAccent)
                } content: {
                    FlowLayout(spacing: 8) {
                        ForEach(recent, id: \.self) { q in
                            Button(q) { query = q }
                                .buttonStyle(.smallPill)
                        }
                    }
                }
            }
            BookPageCard(title: "Add another way") {
                VStack(spacing: 0) {
                    AddingWay(symbol: "doc.badge.plus", title: "Import a book, comic or audiobook", detail: "A file you already have") { links.go(.importFile) }
                    RowDivider()
                    AddingWay(symbol: "square.and.arrow.down", title: "Import from Goodreads and more", detail: "StoryGraph, Hardcover, Audible") { importingBooks = true }
                    RowDivider()
                    AddingWay(symbol: "square.and.pencil", title: "Add a book by hand") { byHand = ByHandRequest(title: "") }
                }
                // The rows bring their own room above and below.
                .padding(.vertical, -AddingWay.room)
            }
            if !friendBooks.isEmpty {
                BookPageCard(title: "Your friends are reading") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(friendBooks) { item in
                                NavigationLink(value: BookRoute(bookId: item.book.id)) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        BookCoverView(title: item.book.title, author: item.book.authors.first,
                                                      url: item.book.coverUrl.flatMap(URL.init(string:)), width: 84)
                                        Text(item.book.title).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                                        Text(item.who).font(.caption2).foregroundStyle(Theme.inkFaint).lineLimit(1)
                                    }
                                    .frame(width: 84, alignment: .leading)
                                }
                                .zoomsFromCover(of: item.book.id)
                                .bookMenu(bookId: item.book.id, title: item.book.title, author: item.book.authors.first,
                                          coverURL: item.book.coverUrl.flatMap(URL.init(string:)))
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Results

    private var all: Bool { scope == .all }

    /// What the catalogs found. Until these words are answered, what's left of the last answer
    /// shows only where it still fits.
    private var foundBooks: [BookCandidate] {
        booksQuery == trimmed ? books : books.filter { SearchMatch.score(trimmed, title: $0.title, others: $0.authors) > 0 }
    }

    /// Your own books. One you added from this list stays where it was in it, so it isn't here too.
    private var libraryMatches: [ShelfEntry] {
        let kept = Set(books.compactMap { added[$0]?.bookId })
        return SearchMatch.library(trimmed, in: shelf.entries, limit: 100).filter { !kept.contains($0.bookId) }
    }

    /// Catalog results, without your own books listed beside them.
    private func fresh(beside library: [ShelfEntry]) -> [BookCandidate] {
        SearchMatch.withoutShown(foundBooks, shown: Set(library.map { SearchMatch.bookKey(title: $0.book.title, author: $0.book.authors.first) }))
    }

    /// Authors of your books first, then the catalog's.
    private var authorMatches: [AuthorMatch] {
        SearchMatch.authors(library: SearchMatch.libraryAuthors(trimmed, in: shelf.entries),
                            catalog: authorsQuery == trimmed ? authors : [])
    }

    /// The series among your books first, then the catalog's.
    private func seriesMatches(limit: Int) -> [SeriesMatch] {
        SeriesSearch.merge(SeriesSearch.library(trimmed, in: shelf.entries), seriesQuery == trimmed ? series : [], limit: limit)
    }

    /// The comics on hand are for what's in the box now.
    private var comicsCurrent: Bool { comicsQuery == trimmed }
    private var clubMatches: [ClubSummary] { SearchMatch.clubs(trimmed, in: clubs, limit: 20) }

    private var booksFailed: Bool { booksState == .failed }

    /// Every lookup has answered for these words (series, authors and comics only run from three letters).
    private var settled: Bool {
        let short = trimmed.count < SearchMatch.minLookup
        return (booksState == .done || booksFailed) && peopleQuery == trimmed
            && (short || (authorsQuery == trimmed && seriesQuery == trimmed && comicsCurrent && comicsState != .loading))
    }

    private var peopleMatches: [Person] {
        guard peopleQuery == trimmed else { return [] }
        let friends = FriendStatus.match(shownOverview.friends, query: trimmed).map(\.person)
        let friendIds = Set(shownOverview.friends.map(\.person.id))
        return friends + people.filter { !friendIds.contains($0.id) }
    }

    @ViewBuilder private var results: some View {
        switch scope {
        case .all: topResults
        case .books:
            let library = libraryMatches
            if !library.isEmpty {
                BookPageCard(title: "In your library") {
                    Text("\(library.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
                } content: {
                    DividedRows(library) { entry in
                        LibraryResultRow(entry: entry, line: ResultRow.says(entry.book.authors.joined(separator: ", "), SearchMatch.statusLabel(entry.status)))
                    }
                }
            }
            booksSection(fresh(beside: library))
        case .series: seriesSection
        case .authors: authorsSection
        case .comics: comicsSection
        case .people: peopleSection
        case .clubs: clubsSection
        }
    }

    // MARK: Top Results

    /// A line of Top Results.
    private enum TopRow: Identifiable {
        case library(ShelfEntry), series(SeriesMatch), book(BookCandidate), author(AuthorMatch)
        case comic(ComicSeries), club(ClubSummary), person(Person), place(SearchPlace)

        var id: String {
            switch self {
            case .library(let entry): "library \(entry.id)"
            case .series(let match): "series \(match.id)"
            case .book(let book): "book \(book.id)"
            case .author(let author): "author \(author.id)"
            case .comic(let comic): "comic \(comic.id)"
            case .club(let club): "club \(club.id)"
            case .person(let person): "person \(person.id)"
            case .place(let place): "place \(place)"
            }
        }
    }

    /// The best of every kind, in the order TopResults gives them.
    private func topRows(library: [ShelfEntry], books: [BookCandidate]) -> [TopRow] {
        typealias Entry = TopResults.Entry<TopRow>
        typealias Group = TopResults.Group<TopRow>
        let q = trimmed

        let mine: [Entry] = library.map { entry in
            let others = entry.book.authors + [entry.seriesName ?? entry.book.seriesName]
            return Entry(item: .library(entry), score: TopResults.foundScore(q, title: entry.book.title, others: others), own: true)
        }
        let allSeries = seriesMatches(limit: 8)
        let series: [Entry] = allSeries.map { match in
            Entry(item: .series(match), score: TopResults.foundScore(q, title: match.series.name, others: [match.series.author]), own: match.inLibrary > 0)
        }
        let found: [Entry] = books.map { book in
            Entry(item: .book(book), score: TopResults.foundScore(q, title: book.title, others: book.authors))
        }

        let authors: [TopResults.Entry<AuthorMatch>] = authorMatches.prefix(8).map { author in
            let score = TopResults.authorScore(q, name: author.name, inLibrary: author.inLibrary, reads: author.catalog?.reads)
            return TopResults.Entry<AuthorMatch>(item: author, score: score, own: author.inLibrary > 0)
        }
        // Whoever wrote the book you typed comes along.
        var titles: [(score: Int, author: String?)] = []
        for (row, entry) in zip(mine, library) { titles.append((row.score, entry.book.authors.first)) }
        for (row, match) in zip(series, allSeries) { titles.append((row.score, match.series.author)) }
        for (row, book) in zip(found, books) { titles.append((row.score, book.authors.first)) }
        let writer = TopResults.authorOfTop(fits: authors.map(\.score), titles: titles)
        let writers: [Entry] = TopResults.with(authorOfTop: writer, in: authors) { name in
            AuthorMatch(name: name, inLibrary: SearchMatch.books(by: name, in: shelf.entries).count, catalog: nil)
        }
        .map { Entry(item: .author($0.item), score: $0.score, own: $0.own) }

        let comics: [Entry] = (comicsCurrent ? comicSeries : []).map { comic in
            Entry(item: .comic(comic), score: TopResults.foundScore(q, title: comic.name))
        }
        let clubs: [Entry] = clubMatches.map { club in
            Entry(item: .club(club), score: TopResults.foundScore(q, title: club.name, others: [club.description]), own: true)
        }
        let people: [Entry] = peopleMatches.map { person in
            Entry(item: .person(person), score: TopResults.personScore(q, name: person.displayName, username: person.username), own: isFriend(person))
        }
        let places: [Entry] = SearchMatch.places(q).map { place in
            Entry(item: .place(place), score: TopResults.foundScore(q, title: place.title, others: [place.keywords]))
        }
        return TopResults.list([
            Group(kind: .library, entries: mine), Group(kind: .series, entries: series), Group(kind: .book, entries: found),
            Group(kind: .author, entries: writers), Group(kind: .comic, entries: comics), Group(kind: .club, entries: clubs),
            Group(kind: .person, entries: people), Group(kind: .place, entries: places),
        ])
    }

    /// One list, so nobody says first what they're looking for. Yours is there as you type; the
    /// catalogs' own slot in as each answers.
    @ViewBuilder private var topResults: some View {
        let library = libraryMatches
        let found = fresh(beside: library)
        let rows = topRows(library: library, books: found)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                DividedRows(rows) { topRow($0) }
                    // The rows bring their own room above and below.
                    .padding(.vertical, -8)
                if booksFailed { hint("Book search isn't responding. Try again in a moment.") }
                if booksState == .done || booksFailed { byHandRow }
                GoogleBooksCredit(books: found)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(SearchScope.all.title)
        } else if !settled {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        } else {
            hint(booksFailed ? "Book search isn't responding. Try again in a moment."
                 : "Nothing matches “\(trimmed)”. Try fewer words, or add a book by hand.")
            byHandCard
        }
    }

    @ViewBuilder private func topRow(_ row: TopRow) -> some View {
        switch row {
        case .library(let entry):
            LibraryResultRow(entry: entry, line: ResultRow.says(entry.book.comicKind == nil ? "Book" : "Comic",
                                                                entry.book.authors.joined(separator: ", "), "In your library"))
        case .series(let match): SeriesResultRow(match: match, kind: "Series")
        case .book(let book): CandidateRow(api: api, book: book, line: CandidateRow.line(book, kind: "Book"), added: added)
        case .author(let author): AuthorResultRow(author: author, kind: "Author")
        case .comic(let comic):
            ComicResultRow(title: comic.name, facts: ResultRow.says("Comic", comic.facts)) { openComic(.series(comic)) }
        case .club(let club): ClubResultRow(club: club, kind: "Club")
        case .person(let person):
            PersonResultRow(person: person, line: ResultRow.says("Person", standing(person) ?? "@\(person.username)")) { personAction(person) }
        case .place(let place): PlaceResultRow(place: place) { go(to: place) }
        }
    }

    // MARK: One kind

    @ViewBuilder private var seriesSection: some View {
        let shown = seriesMatches(limit: 12)
        if !shown.isEmpty {
            BookPageCard(title: "Series") {
                DividedRows(shown) { SeriesResultRow(match: $0) }
            }
        } else if trimmed.count < SearchMatch.minLookup {
            hint("Type one more letter to look for series.")
        } else if seriesQuery == trimmed {
            hint("No series match. Try the series' name, or look for one of its books.")
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        }
    }

    @ViewBuilder private var authorsSection: some View {
        let shown = Array(authorMatches.prefix(12))
        if !shown.isEmpty {
            BookPageCard(title: "Authors") {
                DividedRows(shown) { AuthorResultRow(author: $0) }
            }
        } else if trimmed.count < SearchMatch.minLookup {
            hint("Type one more letter to look for authors.")
        } else if authorsQuery == trimmed {
            hint("No authors match. Try their last name.")
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        }
    }

    @ViewBuilder private func booksSection(_ fresh: [BookCandidate]) -> some View {
        let shown = Array(fresh.prefix(12))
        // No card when all the catalogs found is listed above.
        if !(booksState == .done && fresh.isEmpty && !books.isEmpty) {
            BookPageCard(title: "Books") {
                if shown.isEmpty {
                    switch booksState {
                    case .loading, .idle: ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                    case .failed: hint("Book search isn't responding. Try again in a moment.")
                    case .done: hint("No books match. Try fewer words.")
                    }
                } else {
                    CandidateRows(api: api, books: shown, added: added)
                    GoogleBooksCredit(books: shown)
                }
                if booksState == .done || booksState == .failed { byHandRow }
            }
        }
    }

    /// Opens Add a book with the form filled in, for a book no catalog has.
    private var byHandRow: some View {
        CardAction("Can't find it? Add it by hand") { byHand = ByHandRequest(title: trimmed) }
    }

    /// The same on its own, under "Nothing matches".
    private var byHandCard: some View {
        byHandRow.frame(maxWidth: .infinity, alignment: .leading).glassPanel(padding: 16)
    }

    /// The series that match, with a typed issue ("Saga 12") first.
    @ViewBuilder private var comicsSection: some View {
        let shown = comicsCurrent ? comicSeries : []
        let issues = comicsCurrent ? comicIssues : []
        if !shown.isEmpty || !issues.isEmpty {
            BookPageCard(title: "Comics") {
                VStack(spacing: 0) {
                    DividedRows(issues) { issue in
                        ComicResultRow(title: issue.title, facts: ResultRow.says(issue.seriesName, issue.storeDate ?? issue.publishedYear.map(String.init)),
                                       coverUrl: issue.coverUrl) { openComic(.issue(issue)) }
                    }
                    if !issues.isEmpty && !shown.isEmpty { RowDivider() }
                    DividedRows(shown) { item in
                        ComicResultRow(title: item.name, facts: item.facts) { openComic(.series(item)) }
                    }
                }
            }
        } else if !comicsCurrent || comicsState == .loading {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        } else if comicsState == .failed {
            hint(comicsError ?? "Comic search isn't responding.")
        } else {
            hint("No series found. Try the series name alone, or look for collected editions under Books.")
        }
        Text("Comic details from Metron, the open comic database.").font(.caption2).foregroundStyle(Theme.inkFaint)
    }

    @ViewBuilder private var peopleSection: some View {
        let found = peopleMatches
        if !found.isEmpty {
            BookPageCard(title: "People") {
                DividedRows(found) { person in
                    PersonRowView(person: person, note: standing(person)) { personAction(person) }
                }
            }
        } else if peopleQuery == trimmed {
            VStack(alignment: .leading, spacing: 12) {
                hint("Nobody by that name yet. Try their @username, or send them your profile link.")
                if let myUsername {
                    ShareLink(item: AppConfig.webURL.appending(path: "people/\(myUsername)"), message: Text("Add me on Book Worms")) {
                        Label("Invite a friend", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.pillSecondary)
                }
            }
            .task { if myUsername == nil { myUsername = (try? await api.editableProfile())?.username } }
        }
    }

    private func isFriend(_ person: Person) -> Bool { shownOverview.friends.contains { $0.person.id == person.id } }

    /// A word on where the two of you stand, in place of their @username (standingNote on the website).
    private func standing(_ person: Person) -> String? {
        if isFriend(person) { return "Friend" }
        return shownOverview.incoming.contains { $0.person.id == person.id } ? "Friend request" : nil
    }

    @ViewBuilder private func personAction(_ person: Person) -> some View {
        if isFriend(person) {
            EmptyView()
        } else if let request = shownOverview.incoming.first(where: { $0.person.id == person.id }) {
            Button("Accept") { act(showing: .accept(request.friendshipId)) { try await api.acceptFriend(friendshipId: request.friendshipId) } }
                .buttonStyle(.smallPill(selected: true))
        } else if shownOverview.outgoing.contains(where: { $0.person.id == person.id }) || taps.isRequesting(person.id) {
            Text("Requested").font(.caption).foregroundStyle(Theme.inkFaint)
        } else {
            Button("Add") { act(showing: .request(person.id)) { try await api.addFriend(person.id) } }
                .buttonStyle(.smallPill)
        }
    }

    @ViewBuilder private var clubsSection: some View {
        let found = clubMatches
        if !found.isEmpty {
            BookPageCard(title: "Your clubs") {
                DividedRows(found) { ClubResultRow(club: $0) }
            }
        } else {
            hint("None of your clubs match. Clubs are private, so search shows only the ones you're in.")
        }
    }

    private func go(to place: SearchPlace) {
        remember()
        switch place {
        case .whatsNew, .audible, .widgets: path.append(place)
        case .stats: path.append(ReadingRoute.stats)
        case .numbers: path.append(NumbersRoute())
        case .readingGoal: path.append(ReadingRoute.goals)
        // Here and not under Social, so its way back leads to what you searched for.
        case .clubGoal: path.append(ClubRoute.goals)
        case .awards: path.append(AwardsRoute())
        case .notifications: path.append(NotificationsRoute())
        case .settings: showsSettings = true
        case .theme: customizingTheme = true
        case .makeItYours: links.pending = .makeItYours
        case .startClub: startingClub = true
        case .discover: links.pending = .discover
        case .messages: links.pending = .messages
        case .importBooks: importingBooks = true
        case .importFile: links.go(.importFile)
        case .places: showsPlaces = true
        }
    }

    // MARK: Work

    private struct SearchKey: Equatable {
        let query: String
        let scope: SearchScope
    }

    private var recent: [String] {
        (try? JSONDecoder().decode([String].self, from: Data(recentJSON.utf8))) ?? []
    }

    private func remember() {
        let list = SearchMatch.remember(trimmed, in: recent)
        if let data = try? JSONEncoder().encode(list) { recentJSON = String(decoding: data, as: UTF8.self) }
    }

    private func loadOnce() async {
        guard !loaded else { return }
        async let clubList = try? api.myClubs()
        async let friendList = try? api.friendsOverview()
        clubs = await clubList ?? []
        overview = await friendList ?? FriendsOverview()
        loaded = true
        let ids = overview.friends.map(\.person.id)
        guard !ids.isEmpty, let activity = try? await api.friendActivity(friendIds: ids, limit: 20) else { return }
        var seen = Set<UUID>()
        friendBooks = activity.compactMap { a in
            guard let book = a.book, let user = a.user, seen.insert(book.id).inserted else { return nil }
            return FriendBook(book: book, who: user.displayName)
        }
        .prefix(8)
        .map { $0 }
    }

    /// A moment after you stop typing: the catalogs (instant matches first) and people, side by side.
    private func search() async {
        let q = trimmed
        guard q.count >= SearchMatch.minQuery else {
            books = []
            booksQuery = ""
            booksState = .idle
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        let wantsBooks = (scope == .all || scope == .books) && booksQuery != q
        let wantsAuthors = (scope == .all || scope == .authors) && authorsQuery != q && q.count >= SearchMatch.minLookup
        let wantsPeople = (scope == .all || scope == .people) && peopleQuery != q
        async let booksDone: Void = wantsBooks ? searchBooks(q) : ()
        async let authorsDone: Void = wantsAuthors ? searchAuthors(q) : ()
        async let peopleDone: Void = wantsPeople ? searchPeople(q) : ()
        _ = await (booksDone, authorsDone, peopleDone)
    }

    private func searchAuthors(_ q: String) async {
        // When it fails there are still your own books' authors, so it isn't worth an error.
        let found = (try? await api.searchAuthors(q)) ?? []
        if Task.isCancelled { return }
        Motion.run {
            authors = found
            authorsQuery = q
        }
    }

    /// Slower than the others to gather (each book is asked about its series), so it waits a
    /// little longer after you stop typing.
    private func searchSeries() async {
        let q = trimmed
        guard all || scope == .series, q.count >= SearchMatch.minLookup, seriesQuery != q else { return }
        try? await Task.sleep(for: .milliseconds(500))
        if Task.isCancelled { return }
        // As with authors: when it fails there are still the series among your own books.
        let found = (try? await api.searchSeries(q)) ?? []
        if Task.isCancelled { return }
        Motion.run {
            series = found
            seriesQuery = q
        }
    }

    /// Longer after you stop typing than the rest: the comic database is slow and limits how
    /// often it can be asked.
    private func searchComics() async {
        let q = trimmed
        guard scope == .all || scope == .comics, q.count >= (all ? SearchMatch.minLookup : SearchMatch.minQuery) else { return }
        // Already answered (or failed in All: the Comics scope asks again).
        if comicsCurrent && (comicsState == .done || (comicsState == .failed && all)) { return }
        try? await Task.sleep(for: .milliseconds(700))
        if Task.isCancelled { return }
        comicsState = .loading
        var found: (series: [ComicSeries], issues: [ComicIssue]) = ([], [])
        var failure: Error?
        do { found = try await api.searchComics(q) } catch { failure = error }
        if Task.isCancelled { return }
        Motion.run {
            comicSeries = found.series
            comicIssues = found.issues
            comicsQuery = q
            comicsState = failure == nil ? .done : .failed
        }
        comicsError = (failure as? SocialError)?.errorDescription
    }

    private func searchPeople(_ q: String) async {
        let found = (try? await api.searchPeople(q)) ?? []
        if Task.isCancelled { return }
        Motion.run {
            people = found
            peopleQuery = q
        }
    }

    private func searchBooks(_ q: String) async {
        booksState = .loading
        // Nothing on hand is the answer to these words yet, so going back to the last ones asks again.
        booksQuery = ""
        // The instant half (our own title index) shows first; the full answer replaces it.
        async let quick = try? api.searchBooks(q, suggest: true)
        async let full = try? api.searchBooks(q)
        if let quick = await quick, !quick.isEmpty, !Task.isCancelled, booksState == .loading { Motion.run { books = quick } }
        let found = await full
        if Task.isCancelled { return }
        Motion.run {
            books = found ?? []
            booksQuery = found == nil ? "" : q
            booksState = found == nil ? .failed : .done
        }
    }

    private func openComic(_ start: BookSearchSheet.ComicStart) {
        remember()
        comicSearch = ComicSearchRequest(query: trimmed, start: start)
    }

    /// Runs a friend action. With `tap`, the row shows it at once: a failure takes it straight
    /// back, and a success keeps it until the fresh lists are in.
    private func act(showing tap: FriendTaps.Tap? = nil, _ work: @escaping () async throws -> Void) {
        let key = tap.map { tap in Motion.run { taps.begin(tap) } }
        Task {
            let ok = await performed($error, work)
            if ok { overview = (try? await api.friendsOverview()) ?? overview }
            if let key { Motion.run { taps.end(key) } }
        }
    }
}

/// A way to add a book that isn't searching for it.
private struct AddingWay: View {
    let symbol: String
    let title: String
    var detail: String?
    let action: () -> Void

    /// Above and below its words, the same as on the website.
    static let room: CGFloat = 12

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .foregroundStyle(.pageAccent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let detail { Text(detail).font(.caption).foregroundStyle(Theme.inkMuted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            // Inside the least height, so a title on two lines keeps clear of the lines between rows.
            .padding(.vertical, AddingWay.room)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
