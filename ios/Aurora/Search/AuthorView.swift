import SwiftUI

/// An author's page, "your place in their books": who they are and your numbers with them, the
/// book to read next, each series in order with your books ticked off, and the ones that stand
/// alone (AuthorSpace). The same as /authors on the website. Your half comes from your shelf, so
/// it shows at once; the catalog's half arrives after it.
struct AuthorView: View {
    let api: AuroraAPI
    let route: AuthorRoute
    @Environment(ShelfModel.self) private var shelf
    @State private var page: AuthorPage?
    @State private var failed = false
    @State private var space = AuthorSpace()
    /// The tile being added or opened.
    @State private var busy: String?
    @State private var opened: BookRoute?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AuthorHeader(api: api, route: route, page: page, numbers: space.numbers.shown, banner: space.banner, error: $error).boxed()
                let taps = AuthorTileTaps(busy: busy, open: open, want: want)
                if let next = space.upNext {
                    AuthorUpNextCard(next: next, taps: taps).boxed()
                }
                ForEach(space.series) { AuthorSeriesCard(series: $0, taps: taps).boxed() }
                if let friends = page?.friends {
                    AuthorFriendsCard(friends: friends).boxed()
                }
                if !space.standalone.isEmpty {
                    AuthorBooksCard(title: space.series.isEmpty ? "Books" : "On their own", tiles: space.standalone, taps: taps).boxed()
                }
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        // In line with the words on the cards.
                        .padding(.horizontal, 20)
                }
                if let books = page?.books { GoogleBooksCredit(books: books).padding(.horizontal, 20) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .onChange(of: shelf.entries, initial: true) { arrange() }
        .task(id: route) { if page == nil { await load() } }
        .refreshable { await load() }
        .navigationDestination(item: $opened) { BookRouteView(api: api, bookId: $0.bookId) }
        .usageScreen("Author")
        .errorAlert($error)
    }

    /// While the catalog's half is on its way, or when there is none.
    private var note: String? {
        if page == nil {
            if failed { return "Couldn't load the books by \(route.name). Try again in a moment." }
            return space.numbers == AuthorSpace.Numbers() && space.standalone.isEmpty && space.series.isEmpty
                ? "Loading their books…" : "Loading the rest of their books…"
        }
        return space.series.isEmpty && space.standalone.isEmpty ? "No books found." : nil
    }

    /// Sorts your books and theirs onto the page. Kept, rather than worked out each time the page
    /// draws: it goes through your whole shelf.
    private func arrange() {
        let mine = SearchMatch.books(by: route.name, in: shelf.entries).sorted { $0.updatedAt > $1.updatedAt }
        space = AuthorSpace(mine: mine, catalog: page?.books ?? [], finished: AuthorSpace.readInSeries(shelf.entries))
    }

    private func load() async {
        failed = false
        do {
            page = try await api.authorPage(name: route.name, openLibraryKey: route.openLibraryKey)
            arrange()
        } catch {
            // Leaving the page cancels the request; coming back asks again.
            if Task.isCancelled { return }
            failed = page == nil
        }
    }

    /// A catalog book has no page until someone opens it.
    private func open(_ tile: AuthorTile) {
        guard let candidate = tile.candidate, busy == nil else { return }
        busy = tile.id
        Task {
            await perform($error) { opened = BookRoute(bookId: try await api.upsertBook(candidate)) }
            busy = nil
        }
    }

    private func want(_ tile: AuthorTile) {
        guard let candidate = tile.candidate, busy == nil else { return }
        busy = tile.id
        Task {
            await perform($error) {
                let bookId = try await api.shelve(candidate: candidate, status: "want_to_read", via: .search).bookId
                // It keeps its place while your shelf reloads, marked as yours.
                if let at = page?.books.firstIndex(where: { $0.id == candidate.id }) {
                    page?.books[at].bookId = bookId
                    page?.books[at].shelf = "want_to_read"
                }
                Haptics.success()
                Motion.run { arrange() }
            }
            busy = nil
            await shelf.refresh()
        }
    }
}

// MARK: - Header

/// The card at the top, built like a profile's: their photo hanging into a band of covers, when
/// they were born, a short bio, your numbers with them, and Favorite and Share.
private struct AuthorHeader: View {
    let api: AuroraAPI
    let route: AuthorRoute
    let page: AuthorPage?
    let numbers: [BigNumber]
    let banner: [AuthorTile]
    @Binding var error: String?
    /// What you just tapped; until then, what the website said.
    @State private var picked: Bool?
    @State private var saving = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isFavorite: Bool { picked ?? page?.favorite ?? false }
    private var key: String? { page?.author?.openLibraryKey ?? route.openLibraryKey }

    var body: some View {
        let overBanner = !banner.isEmpty
        let inset: CGFloat = 18
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                // As on a profile: under a banner and at accessibility sizes the photo sits above
                // the name, which gets the full width.
                let row = overBanner || typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                row {
                    // Their initial when the catalog has no photo, as on the website.
                    HeaderPhoto(url: page?.author?.photoUrl ?? route.photoUrl, name: route.name, tint: Theme.accent, overBanner: overBanner)
                        .modifier(HeaderPictureFrame(overBanner: overBanner))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(route.name)
                            .font(Theme.display(30))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if let life = AuthorSpace.life(page?.author?.years ?? route.years) {
                            Text(life).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
                if let bio = page?.bio, !bio.isEmpty {
                    AuthorBio(text: bio, openLibraryKey: key)
                }
                BigNumbers(numbers: numbers)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, HeaderPictureFrame.top(overBanner: overBanner, inset: inset))
            .padding(inset)
            ProfileActionRow(actions: [
                ProfileAction("Favorite", symbol: isFavorite ? "heart.fill" : "heart", enabled: page != nil && !saving, isOn: isFavorite, run: toggleFavorite),
                ProfileAction("Share", symbol: "square.and.arrow.up", shares: route.webURL(openLibraryKey: key)),
            ])
        }
        .background(ThemedHeaderBackground(tint: Theme.accent, banner: bannerBooks))
        .onCard()
    }

    /// The banner is only a picture, and most of its books have no id of their own yet: they get a made-up one.
    private var bannerBooks: [SpaceBook] {
        banner.enumerated().map { index, tile in
            let id = tile.bookId ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(index)))
            return SpaceBook(id: id, title: tile.title, authors: tile.authors, coverUrl: tile.coverUrl)
        }
    }

    /// Shown before the website answers, and taken back when it can't be saved.
    private func toggleFavorite() {
        let on = !isFavorite
        picked = on
        saving = true
        Haptics.tap()
        Task {
            if await !performed($error, { try await api.setFavoriteAuthor(route.name, favorite: on) }) { picked = !on }
            saving = false
        }
    }
}

/// Two lines of the bio until More, and where it's from.
private struct AuthorBio: View {
    let text: String
    let openLibraryKey: String?
    @State private var isOpen = false

    private var isLong: Bool { text.count > 140 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .lineLimit(isLong && !isOpen ? 2 : nil)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                if isLong {
                    Button { Motion.run { isOpen.toggle() } } label: {
                        Text(isOpen ? "Less" : "More")
                            .accentWords()
                            .foregroundStyle(.pageAccent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isOpen ? "Show less about this author" : "Show more about this author")
                    .accessibilityInputLabels([isOpen ? "Less" : "More"])
                }
                if isOpen || !isLong, let openLibraryKey, let url = URL(string: "https://openlibrary.org/authors/\(openLibraryKey)") {
                    Link(destination: url) {
                        (Text("From ") + Text("Open Library").underline())
                            .foregroundStyle(Theme.inkMuted)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
            .font(.footnote)
            // Tall enough to tap, without the gaps that would leave around the words.
            .padding(.vertical, -10)
            .padding(.top, 4)
        }
    }
}
