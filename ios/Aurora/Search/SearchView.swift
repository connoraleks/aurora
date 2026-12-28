import SwiftUI

/// The Search tab: one box for everything, the same as the website's /search. Your own
/// library, its authors and your clubs match as you type (SearchMatch); books, authors and
/// comics come from the catalogs through the website, people from Book Worms. Tapping a book
/// opens its page (yours, or a preview you can add it from), so you can look before you add.
/// An author opens their page; a comic opens the comic sheet on it, where a whole series can
/// be added. In All, a section with nothing in it isn't shown.
struct SearchView: View {
    let api: AuroraAPI
    /// To the tab that opened Search ("Add a book" in the Library), nil when its own tab did.
    var back: SearchBack? = nil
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
    @State private var wanted: Set<String> = []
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
                               settings: { showsSettings = true }) {
                    if let back {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                typing = false
                                back.go()
                            } label: {
                                Image(systemName: "chevron.backward").foregroundStyle(Theme.ink).toolbarGlyph()
                            }
                            .columnToolbarMeasured("back")
                            .accessibilityLabel("Back to \(back.title)")
                        }
                    }
                }
            }
            .onChange(of: typing) { _, open in if !open { canceled() } }
            // Always under the title: left to itself iOS 27 shows no box on iPhone (nor on the
            // Duo, where the tab bar is hidden) and only a magnifier on iPad.
            .searchable(text: $query, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Books, authors, comics, people")
            .searchHint("Books, authors, comics, people", typed: query)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { remember() }
            .task { await loadOnce() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await search() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await searchComics() }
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
            .usageNoResults(.book, when: searching && scope == .books && booksState == .done && books.isEmpty)
            .usageNoResults(.comic, when: searching && scope == .comics && comicsState == .done && comicSeries.isEmpty && comicIssues.isEmpty)
            .usageNoResults(.people, when: searching && scope == .people && peopleQuery == trimmed && peopleMatches.isEmpty)
            // Opening anything from the results counts as using the search.
            .onChange(of: path.count) { old, new in
                if old == 0, new > 0, searching { remember() }
            }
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
                    scope = .books
                    query = ""
                    // Once the tab has come forward: a box that isn't on screen yet can't take the keyboard.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        typing = true
                    }
                case .author(let author):
                    links.pending = nil
                    path = NavigationPath([author])
                default:
                    break
                }
            }
        }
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
    }

    /// The search was canceled: back to the tab that opened it. Canceling empties the box, so words
    /// still in it, or a page or sheet opened from here, mean the reader isn't done.
    private func canceled() {
        guard let back else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            if !typing, path.isEmpty, query.isEmpty, byHand == nil, !showsSettings { back.go() }
        }
    }

    // MARK: Scopes

    private var scopes: some View {
        Group {
            if usesSideColumn {
                // A row that scrolls would run under the buttons in the Duo's side column.
                FlowLayout(spacing: 8) { scopePills }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { scopePills }
                        .padding(.vertical, 2)
                }
                // Runs to the screen's edges, so the last pill isn't cut off.
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .padding(.horizontal, -20)
            }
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
            if recent.isEmpty && friendBooks.isEmpty && loaded {
                hint("Find books, authors and comics, your own books, friends and your clubs.")
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Results

    private var all: Bool { scope == .all }

    private var libraryMatches: [ShelfEntry] { SearchMatch.library(trimmed, in: shelf.entries, limit: 100) }
    /// Your own books listed under "In your library" right now (four of them in All).
    private var shownLibrary: [ShelfEntry] { all ? Array(libraryMatches.prefix(4)) : libraryMatches }
    /// Catalog results, without the books already listed under "In your library".
    private var freshBooks: [BookCandidate] {
        let keys = Set(shownLibrary.map { SearchMatch.bookKey(title: $0.book.title, author: $0.book.authors.first) })
        return SearchMatch.withoutShown(books, shown: keys)
    }

    /// Authors of your books first, then the catalog's.
    private var authorMatches: [AuthorMatch] {
        SearchMatch.authors(library: SearchMatch.libraryAuthors(trimmed, in: shelf.entries),
                            catalog: authorsQuery == trimmed ? authors : [])
    }

    /// The comics on hand are for what's in the box now.
    private var comicsCurrent: Bool { comicsQuery == trimmed }
    /// The comic database didn't answer for these words.
    private var comicsFailed: Bool { comicsCurrent && comicsState == .failed }
    private var clubMatches: [ClubSummary] { SearchMatch.clubs(trimmed, in: clubs, limit: all ? 3 : 20) }

    /// Places in the app to go to.
    private var places: [SearchPlace] { SearchMatch.places(trimmed) }

    /// All, with no section to show.
    private var nothingShown: Bool {
        libraryMatches.isEmpty && authorMatches.isEmpty && booksState == .done && freshBooks.isEmpty
            && (!comicsCurrent || comicSeries.isEmpty) && !comicsFailed && peopleMatches.isEmpty && clubMatches.isEmpty && places.isEmpty
    }

    /// Every lookup has answered for these words (comics and authors only run from three letters).
    private var settled: Bool {
        let short = trimmed.count < SearchMatch.minLookup
        return booksState == .done && peopleQuery == trimmed && (short || (authorsQuery == trimmed && comicsCurrent && comicsState != .loading))
    }

    private var peopleMatches: [Person] {
        guard peopleQuery == trimmed else { return [] }
        let friends = FriendStatus.match(shownOverview.friends, query: trimmed).map(\.person)
        let friendIds = Set(shownOverview.friends.map(\.person.id))
        return friends + people.filter { !friendIds.contains($0.id) }
    }

    @ViewBuilder private var results: some View {
        if all || scope == .books {
            let library = libraryMatches
            if !library.isEmpty {
                let shown = shownLibrary
                BookPageCard(title: "In your library") {
                    Text("\(library.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
                } content: {
                    DividedRows(shown) { LibraryResultRow(entry: $0) }
                    if all && library.count > shown.count {
                        CardAction("See all \(library.count)") { scope = .books }
                    }
                }
            }
        }
        if all || scope == .authors { authorsSection }
        if all || scope == .books { booksSection }
        if all || scope == .comics { comicsSection }
        if all || scope == .people { peopleSection }
        if all || scope == .clubs { clubsSection }
        if all { placesSection }
        if all && nothingShown {
            if settled {
                hint("Nothing matches “\(trimmed)”. Try fewer words, or add a book by hand.")
                byHandCard
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }
    }

    @ViewBuilder private var authorsSection: some View {
        let found = authorMatches
        let shown = Array(found.prefix(all ? 3 : 12))
        if !shown.isEmpty {
            BookPageCard(title: "Authors") {
                DividedRows(shown) { AuthorResultRow(author: $0) }
                if all && found.count > shown.count {
                    CardAction("More authors") { scope = .authors }
                }
            }
        } else if scope == .authors {
            if trimmed.count < SearchMatch.minLookup {
                hint("Type one more letter to look for authors.")
            } else if authorsQuery == trimmed {
                hint("No authors match. Try their last name.")
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }
    }

    @ViewBuilder private var booksSection: some View {
        let fresh = freshBooks
        let shown = Array(fresh.prefix(all ? 5 : 12))
        // No card in All with nothing to add, or when all the catalogs found is listed above.
        if !(booksState == .done && fresh.isEmpty && (all || !books.isEmpty)) {
            BookPageCard(title: "Books") {
                if shown.isEmpty {
                    switch booksState {
                    case .loading, .idle: ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                    case .failed: hint("Book search isn't responding. Try again in a moment.")
                    case .done: hint("No books match. Try fewer words.")
                    }
                } else {
                    CatalogRows(api: api, books: shown, wanted: $wanted, error: $error,
                                onOpen: { path.append(BookRoute(bookId: $0)) }, onWant: remember)
                    if all && fresh.count > shown.count {
                        CardAction("More books") { scope = .books }
                    }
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

    /// In All, up to three series once the comic database has answered. Nothing shows before
    /// that; if it doesn't answer, a row leads to the Comics scope, which asks again. The
    /// Comics scope lists them all, with a typed issue ("Saga 12") first.
    @ViewBuilder private var comicsSection: some View {
        let series = comicsCurrent ? comicSeries : []
        let issues = comicsCurrent && !all ? comicIssues : []
        let shown = all ? Array(series.prefix(3)) : series
        if !shown.isEmpty || !issues.isEmpty {
            BookPageCard(title: "Comics") {
                if !issues.isEmpty {
                    DividedRows(issues) { issue in
                        let facts = [issue.seriesName, issue.storeDate ?? issue.publishedYear.map(String.init)].compactMap { $0 }
                        ComicResultRow(title: issue.title, facts: facts.joined(separator: " · ")) { openComic(.issue(issue)) }
                    }
                }
                if !issues.isEmpty && !shown.isEmpty { RowDivider() }
                DividedRows(shown) { item in
                    ComicResultRow(title: item.name, facts: item.facts) { openComic(.series(item)) }
                }
                if all && series.count > shown.count {
                    CardAction("More comics") { scope = .comics }
                }
            }
        }
        if all && comicsFailed {
            Button { scope = .comics } label: {
                HStack {
                    Text("Search comics for “\(trimmed)”").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassPanel(padding: 16)
        }
        if scope == .comics {
            if shown.isEmpty && issues.isEmpty {
                if !comicsCurrent || comicsState == .loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                } else if comicsState == .failed {
                    hint(comicsError ?? "Comic search isn't responding.")
                } else {
                    hint("No series found. Try the series name alone, or look for collected editions under Books.")
                }
            }
            Text("Comic details from Metron, the open comic database.").font(.caption2).foregroundStyle(Theme.inkFaint)
        }
    }

    @ViewBuilder private var peopleSection: some View {
        let found = peopleMatches
        let shown = all ? Array(found.prefix(3)) : found
        if !shown.isEmpty {
            BookPageCard(title: "People") {
                DividedRows(shown) { person in
                    PersonRowView(person: person, note: isFriend(person) ? "Friend" : nil) { personAction(person) }
                }
                if all && found.count > shown.count {
                    CardAction("More people") { scope = .people }
                }
            }
        } else if scope == .people && peopleQuery == trimmed {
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
                DividedRows(found) { club in
                    Button { path.append(ClubRoute.club(club.id)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(club.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text("\(club.memberCount) \(club.memberCount == 1 ? "member" : "members")")
                                .font(.caption).foregroundStyle(Theme.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if scope == .clubs {
            hint("None of your clubs match. Clubs are private, so search shows only the ones you're in.")
        }
    }

    @ViewBuilder private var placesSection: some View {
        let found = places
        if !found.isEmpty {
            BookPageCard(title: "Go to") {
                DividedRows(found) { place in
                    PlaceResultRow(place: place) { go(to: place) }
                }
            }
        }
    }

    private func go(to place: SearchPlace) {
        remember()
        switch place {
        case .whatsNew, .audible, .widgets: path.append(place)
        case .stats: path.append(ReadingRoute.stats)
        case .readingGoal: path.append(ReadingRoute.goals)
        // Here and not under Social, so its way back leads to what you searched for.
        case .clubGoal: path.append(ClubRoute.goals)
        case .notifications: path.append(NotificationsRoute())
        case .settings: showsSettings = true
        case .theme: customizingTheme = true
        case .makeItYours: links.pending = .makeItYours
        case .startClub: startingClub = true
        case .discover: links.pending = .discover
        case .messages: links.pending = .messages
        case .importBooks: importingBooks = true
        case .importFile: links.pending = .importFile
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
        authors = found
        authorsQuery = q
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
        comicSeries = found.series
        comicIssues = found.issues
        comicsQuery = q
        comicsState = failure == nil ? .done : .failed
        comicsError = (failure as? SocialError)?.errorDescription
    }

    private func searchPeople(_ q: String) async {
        let found = (try? await api.searchPeople(q)) ?? []
        if Task.isCancelled { return }
        people = found
        peopleQuery = q
    }

    private func searchBooks(_ q: String) async {
        booksState = .loading
        // Forget the last answer: if this search is cut short by going back to those words,
        // they have to be looked up again (the list is empty now).
        booksQuery = ""
        books = []
        // The instant half (our own title index) shows first; the full answer replaces it.
        async let quick = try? api.searchBooks(q, suggest: true)
        async let full = try? api.searchBooks(q)
        if let quick = await quick, !quick.isEmpty, !Task.isCancelled, booksState == .loading { books = quick }
        let found = await full
        if Task.isCancelled { return }
        guard let found else {
            booksState = .failed
            return
        }
        books = found
        booksQuery = q
        booksState = .done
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
