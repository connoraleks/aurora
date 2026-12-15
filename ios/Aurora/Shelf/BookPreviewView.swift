import SwiftUI

/// Where a book opens from a friend's bookcase (or anywhere a book id is all we have): your
/// own book page when it's in your library, else a preview you can add it from.
struct BookRouteView: View {
    let api: AuroraAPI
    let bookId: UUID
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let entry = shelf.entry(bookId: bookId) {
            BookDetailView(api: api, entryId: entry.id)
        } else {
            BookPreviewView(api: api, bookId: bookId)
        }
    }
}

/// A book that isn't in the reader's library: the same header and cards as their own book
/// page (about the book with what readers say, where to get a copy, your people, and "More"
/// with its quotes), with a way to add it.
struct BookPreviewView: View {
    let api: AuroraAPI
    let bookId: UUID
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(LibraryStore.self) private var library
    @State private var model = BookPageModel()
    @State private var book: BookSummary?
    @State private var comic: BookComic?
    @State private var backdrop: UIImage?
    @State private var width: CGFloat = 0
    /// The ratings line in "About this book": a tap on the header's rating opens it.
    @State private var readersOpen = false
    @State private var loaded = false
    @State private var adding = false
    @State private var showsAlreadyRead = false
    @State private var error: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let book, width > 0 {
                    VStack(alignment: .leading, spacing: 0) {
                        page(book, proxy: proxy)
                        // "More like this" and "More by <author>" at the foot (not for comics).
                        if comic == nil {
                            DiscoverSection(
                                api: api,
                                like: MoreLikeRef(bookId: book.id, title: book.title, authors: book.authors),
                                embedded: true
                            )
                            .padding(.top, 32)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                    .frame(maxWidth: 1180)
                    .frame(maxWidth: .infinity)
                } else if loaded, book == nil {
                    ContentUnavailableView("Book not found", systemImage: "book.closed").padding(.top, 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: webURL) {
                    Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Share")
            }
        }
        .task(id: bookId) {
            async let page: Void = model.load(api: api, bookId: bookId)
            book = try? await api.book(bookId)
            loaded = true
            comic = try? await api.comicDetails(bookId: bookId)
            if let url = book?.coverURL { backdrop = await CoverLoader.image(for: url) }
            await page
        }
        .errorAlert($error)
        .sheet(isPresented: $showsAlreadyRead) {
            AlreadyReadSheet(api: api, bookId: bookId, title: book?.title ?? "it") { await shelf.refresh() }
        }
    }

    private var webURL: URL {
        AppConfig.webURL.appending(path: "books/\(bookId.uuidString.lowercased())")
    }

    // MARK: Layout

    /// What the book is about comes first after the add buttons, before where to get a copy
    /// and who else is reading it, so nobody has to scroll past other cards to find it.
    @ViewBuilder
    private func page(_ book: BookSummary, proxy: ScrollViewProxy) -> some View {
        switch BookPageLayout(width: width, largeText: typeSize.isAccessibilitySize) {
        case .single:
            VStack(spacing: 16) {
                hero(book, proxy: proxy, wide: false)
                addCard
                allCards
            }
        case .twoCards:
            VStack(spacing: 16) {
                hero(book, proxy: proxy, wide: true)
                addCard
                cardColumns
            }
        case .sideBySide(let twoCards):
            // Half open like a book, the gutter between the two sides sits on the crease.
            PageColumns {
                VStack(spacing: 16) {
                    hero(book, proxy: proxy, wide: false)
                    addCard
                    // As on a book in your library: "More" fills the left side here.
                    if !twoCards { moreCard }
                }
            } trailing: {
                if twoCards {
                    cardColumns
                } else {
                    VStack(spacing: 16) {
                        aboutCard
                        getCopyCard
                        peopleCard
                    }
                }
            }
        }
    }

    /// The cards in reading order, for one column.
    @ViewBuilder
    private var allCards: some View {
        aboutCard
        getCopyCard
        peopleCard
        moreCard
    }

    private var cardColumns: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 16) {
                aboutCard
                getCopyCard
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 16) {
                peopleCard
                moreCard
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func hero(_ book: BookSummary, proxy: ScrollViewProxy, wide: Bool) -> some View {
        BookPageHero(
            title: book.title,
            authors: book.authors,
            coverURL: book.coverURL,
            kindLabel: comic?.kind.label,
            model: model,
            wide: wide,
            onRating: {
                readersOpen = true
                withAnimation { proxy.scrollTo("readers", anchor: .top) }
            },
            onPeople: { withAnimation { proxy.scrollTo("people", anchor: .top) } }
        )
        .padding(.bottom, 4)
    }

    // MARK: Cards

    private var addCard: some View {
        VStack(spacing: 12) {
            addButtons.disabled(adding)
            Text("Add it to log your progress, however you're reading it, or to your history if you've already read it.")
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .glassPanel()
    }

    /// Want to read, reading now, or already read. One row when there's room; on the folded
    /// Duo the first two share a row over a wide third.
    private var addButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Button("Want to read") { add("want_to_read") }.buttonStyle(.pill)
                Button("Reading now") { add("reading") }.buttonStyle(.pillSecondary)
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondary)
            }
            VStack(spacing: 10) {
                BookButtonPair {
                    Button("Want to read") { add("want_to_read") }.buttonStyle(.pillWide)
                } second: {
                    Button("Reading now") { add("reading") }.buttonStyle(.pillSecondaryWide)
                }
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondaryWide)
            }
            .frame(maxWidth: 400)
        }
    }

    /// Where to get the book. Not for comics, and not once a file for it is on this device.
    @ViewBuilder
    private var getCopyCard: some View {
        if comic == nil, let card = model.copies, !library.books.contains(where: { $0.auroraBookId == bookId }) {
            GetACopyCard(card: card, style: .short) { try await addFreeEbook($0) }
        }
    }

    /// Downloads the free ebook, puts the book on the reader's list and ties the two together.
    /// Once the shelf reloads, BookRouteView swaps this for the full book page.
    private func addFreeEbook(_ ebook: GetACopy.FreeEbook) async throws {
        let file = try await FreeEbookDownloader.add(ebook, to: library)
        _ = try await api.shelve(bookId: bookId, status: "want_to_read", via: .bookPage)
        let entry = try await api.ensureShelfEntry(bookId: bookId)
        if file.shelfEntryId == nil {
            library.update(file.id) {
                $0.shelfEntryId = entry.id
                $0.auroraBookId = bookId
                $0.lastSyncedPercent = entry.progressPercent
                $0.lastSyncedAt = Date()
            }
        }
        await shelf.refresh()
    }

    private var peopleCard: some View {
        BookPeopleCard(api: api, bookId: bookId, model: model, viewerName: shelf.displayName, viewerAvatar: shelf.avatarUrl)
            .id("people")
    }

    @ViewBuilder
    private var aboutCard: some View {
        if let details = model.details, details.hasAbout || model.ratings?.isEmpty == false {
            BookAboutCard(api: api, bookId: bookId, details: details, ratings: model.ratings, readersOpen: $readersOpen)
        } else {
            // No description or ratings to show: the series still gets its line.
            SeriesLineView(api: api, bookId: bookId, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Quotes can be saved from a book that isn't in the library yet (a paper copy, say). The
    /// other rows of "More" (shelves, chapters, the reading log) come with adding the book.
    @ViewBuilder
    private var moreCard: some View {
        if let book {
            BookMoreCard {
                BookQuotesRow(
                    api: api, bookId: bookId, title: book.title, authors: book.authors,
                    totalPages: model.details?.pageCount, filterProfanity: model.filterProfanity,
                    coverUrl: book.coverUrl, clubs: model.clubs
                )
                .id("quotes")
                BookFriendsRow(api: api, bookId: bookId, title: book.title, filterProfanity: model.filterProfanity)
            }
        }
    }

    private func add(_ status: String) {
        adding = true
        Task {
            // Once the shelf reloads, BookRouteView swaps this for the full book page.
            await perform($error) { _ = try await api.shelve(bookId: bookId, status: status, via: .bookPage) }
            await shelf.refresh()
            adding = false
        }
    }
}
