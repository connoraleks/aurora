import SwiftUI

/// The Search tab: one box for everything, the same as the website's /search. Your own
/// library and clubs match as you type (SearchMatch), books come from the catalogs through the
/// website, people from Book Worms. Tapping a book opens its page (yours, or a preview you can
/// add it from), so you can look before you add. Comics open the comic search with what you
/// typed, where whole series can be added.
struct SearchView: View {
    let api: AuroraAPI
    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var scope = SearchScope.all
    @State private var showsSettings = false
    @State private var error: String?
    // What the last search found.
    @State private var books: [BookCandidate] = []
    @State private var booksQuery = ""
    @State private var booksState = LoadState.idle
    @State private var people: [Person] = []
    @State private var peopleQuery = ""
    // Loaded once, when the tab first opens.
    @State private var clubs: [ClubSummary] = []
    @State private var overview = FriendsOverview()
    @State private var friendBooks: [FriendBook] = []
    @State private var loaded = false
    // Done from here.
    @State private var wanted: Set<String> = []
    @State private var busy: String?
    @State private var comicSearch: ComicSearchRequest?
    /// Searches made on this phone, newest first (JSON list). Never leaves the phone.
    @AppStorage("search.recent") private var recentJSON = "[]"
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.usesSideColumn) private var usesSideColumn
    @Environment(DeepLinks.self) private var links
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How wide a Books row is, and the width from which "Want to read" fits beside a title
    /// in words. Narrower (an iPhone, the folded Duo) it's a plus, so the title has the room.
    @State private var bookRowWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var roomyBookRow: CGFloat = 420

    enum LoadState { case idle, loading, done, failed }

    struct FriendBook: Identifiable {
        let book: BookSummary
        let who: String
        var id: UUID { book.id }
    }

    struct ComicSearchRequest: Identifiable {
        let query: String
        var id: String { query }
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
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Search")
            .toolbar {
                TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                               settings: { showsSettings = true })
            }
            // Always under the title: left to itself iOS 27 shows no box on iPhone (nor on the
            // Duo, where the tab bar is hidden) and only a magnifier on iPad.
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Books, comics, people, clubs")
            .autocorrectionDisabled()
            .onSubmit(of: .search) { remember() }
            .task { await loadOnce() }
            .task(id: SearchKey(query: trimmed, scope: scope)) { await search() }
            .socialDestinations(api: api)
            .notificationsDestination(path: $path)
            .usageScreen("Search")
            .usageNoResults(.book, when: searching && scope == .books && booksState == .done && books.isEmpty)
            .usageNoResults(.people, when: searching && scope == .people && peopleQuery == trimmed && peopleMatches.isEmpty)
            // Opening anything from the results counts as using the search.
            .onChange(of: path.count) { old, new in
                if old == 0, new > 0, searching { remember() }
            }
            // "Search for this" from elsewhere in the app (and the screenshot harness).
            .onChange(of: links.pending, initial: true) { _, route in
                guard case .search(let words)? = route else { return }
                links.pending = nil
                path = NavigationPath()
                if !words.isEmpty { query = words }
            }
        }
        .popsToRoot(on: .search, path: $path)
        .settingsSheet(isPresented: $showsSettings, api: api)
        .sheet(item: $comicSearch) { request in
            BookSearchSheet(api: api, purpose: .shelf, initialQuery: request.query, initialMode: .comics) { await shelf.refresh() }
        }
        .errorAlert($error)
    }

    // MARK: Scopes

    private var scopes: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { item in
                    Button(item.title) { scope = item }
                        .buttonStyle(.smallPill(selected: scope == item))
                        .accessibilityAddTraits(scope == item ? [.isSelected] : [])
                }
            }
            .padding(.vertical, 2)
        }
        // Runs to the screen's edges, so the last pill isn't cut off on the folded Duo.
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to search")
    }

    // MARK: Before typing

    @ViewBuilder private var beforeTyping: some View {
        switch scope {
        case .books:
            hint("Search by title, author or ISBN. Tap a book to see its page before you add it.")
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
                                .buttonStyle(.plain)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            if recent.isEmpty && friendBooks.isEmpty && loaded {
                hint("Find books and comics to add, your own books, friends and your clubs.")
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

    private var peopleMatches: [Person] {
        guard peopleQuery == trimmed else { return [] }
        let friends = FriendStatus.match(overview.friends, query: trimmed).map(\.person)
        let friendIds = Set(overview.friends.map(\.person.id))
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
                    rows(shown) { entry in libraryRow(entry) }
                    if all && library.count > shown.count {
                        CardAction("See all \(library.count)") { scope = .books }
                    }
                }
            }
            catalogBooks
        }
        if all {
            Button { openComics() } label: {
                HStack {
                    Text("Search comics for “\(trimmed)”").font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassPanel(padding: 16)
        }
        if scope == .comics {
            hint("Comics open in the comic search, where you can add single issues or a whole series at once.")
            Button("Search comics for “\(trimmed)”") { openComics() }
                .buttonStyle(.pill)
        }
        if all || scope == .people { peopleSection }
        if all || scope == .clubs { clubsSection }
    }

    private func libraryRow(_ entry: ShelfEntry) -> some View {
        Button { path.append(BookRoute(bookId: entry.bookId)) } label: {
            HStack(spacing: 12) {
                BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.coverUrl.flatMap(URL.init(string:)), width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [entry.book.authors.joined(separator: ", "), SearchMatch.statusLabel(entry.status)].compactMap { $0 }.filter { !$0.isEmpty }
                    Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var catalogBooks: some View {
        let fresh = freshBooks
        let shown = Array(fresh.prefix(all ? 5 : 12))
        // Nothing to add when everything the catalogs found is already listed above.
        if booksState == .done && fresh.isEmpty && !books.isEmpty {
            EmptyView()
        } else {
            BookPageCard(title: "Books") {
                if shown.isEmpty {
                    switch booksState {
                    case .loading, .idle: ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                    case .failed: hint("Book search isn't responding. Try again in a moment.")
                    case .done: hint("No books match. Try fewer words.")
                    }
                } else {
                    rows(shown) { book in catalogRow(book) }
                    if all && fresh.count > shown.count {
                        CardAction("More books") { scope = .books }
                    }
                    if shown.contains(where: { $0.googleBooksId != nil }) {
                        Text("Some results powered by Google.").font(.caption2).foregroundStyle(Theme.inkFaint)
                    }
                }
            }
        }
    }

    private func catalogRow(_ book: BookCandidate) -> some View {
        let added = wanted.contains(book.id)
        // The button keeps its place on the right and a long title wraps beside it, so every
        // row has the same shape (the folded Duo is narrow). Only very large text stacks them.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            openButton(book, added: added)
            wantButton(book, added: added)
        }
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { bookRowWidth = $0 }
    }

    private func openButton(_ book: BookCandidate, added: Bool) -> some View {
        Button { open(book) } label: {
            HStack(spacing: 12) {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [book.authors.joined(separator: ", "), book.publishedYear.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }
                    if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    if let label = added ? "Added to Want to read" : book.knownLabel {
                        Text(label).font(.caption.weight(.medium)).foregroundStyle(Theme.ink)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy != nil)
    }

    @ViewBuilder private func wantButton(_ book: BookCandidate, added: Bool) -> some View {
        if book.shelf == nil && !added {
            Button { want(book) } label: {
                if bookRowWidth < roomyBookRow && !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: "plus").font(.footnote.weight(.bold)).frame(width: 16, height: 16)
                } else {
                    Text("Want to read")
                }
            }
            .buttonStyle(.smallPill)
            .fixedSize()
            .disabled(busy != nil)
            .accessibilityLabel("Want to read \(book.title)")
        }
    }

    @ViewBuilder private var peopleSection: some View {
        let found = peopleMatches
        let shown = all ? Array(found.prefix(3)) : found
        if !shown.isEmpty {
            BookPageCard(title: "People") {
                rows(shown) { person in
                    PersonRowView(person: person, note: isFriend(person) ? "Friend" : nil) { personAction(person) }
                }
                if all && found.count > shown.count {
                    CardAction("More people") { scope = .people }
                }
            }
        } else if scope == .people && peopleQuery == trimmed {
            hint("Nobody by that name yet. Try their @username, or send them your profile link from You.")
        }
    }

    private func isFriend(_ person: Person) -> Bool { overview.friends.contains { $0.person.id == person.id } }

    @ViewBuilder private func personAction(_ person: Person) -> some View {
        if isFriend(person) {
            EmptyView()
        } else if let request = overview.incoming.first(where: { $0.person.id == person.id }) {
            Button("Accept") { act { try await api.acceptFriend(friendshipId: request.friendshipId) } }
                .buttonStyle(.smallPill(selected: true))
        } else if overview.outgoing.contains(where: { $0.person.id == person.id }) {
            Text("Requested").font(.caption).foregroundStyle(Theme.inkFaint)
        } else {
            Button("Add") { act { try await api.addFriend(person.id) } }
                .buttonStyle(.smallPill)
        }
    }

    @ViewBuilder private var clubsSection: some View {
        let found = SearchMatch.clubs(trimmed, in: clubs, limit: all ? 3 : 20)
        if !found.isEmpty {
            BookPageCard(title: "Your clubs") {
                rows(found) { club in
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

    private func rows<Item: Identifiable, Row: View>(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { RowDivider() }
            }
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
        let wantsPeople = (scope == .all || scope == .people) && peopleQuery != q
        async let booksDone: Void = wantsBooks ? searchBooks(q) : ()
        async let peopleDone: Void = wantsPeople ? searchPeople(q) : ()
        _ = await (booksDone, peopleDone)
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

    private func open(_ book: BookCandidate) {
        busy = book.id
        Task {
            await perform($error) {
                let id = try await api.upsertBook(book)
                path.append(BookRoute(bookId: id))
            }
            busy = nil
        }
    }

    private func want(_ book: BookCandidate) {
        busy = book.id
        Task {
            await perform($error) {
                _ = try await api.shelve(candidate: book, status: "want_to_read", via: .search)
                wanted.insert(book.id)
                remember()
            }
            busy = nil
            await shelf.refresh()
        }
    }

    private func openComics() {
        remember()
        comicSearch = ComicSearchRequest(query: trimmed)
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error) {
                try await work()
                overview = (try? await api.friendsOverview()) ?? overview
            }
        }
    }
}
