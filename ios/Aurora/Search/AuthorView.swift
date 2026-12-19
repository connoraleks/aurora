import SwiftUI

/// An author's page: your books by them first, then everything else they wrote, each a tap
/// from its own page or from Want to read. The same as /authors on the website.
struct AuthorView: View {
    let api: AuroraAPI
    let route: AuthorRoute
    @Environment(ShelfModel.self) private var shelf
    @State private var author: AuthorSummary?
    @State private var books: [BookCandidate] = []
    @State private var state = LoadState.loading
    @State private var wanted: Set<String> = []
    @State private var opened: BookRoute?
    @State private var error: String?

    private enum LoadState { case loading, done, failed }

    private var mine: [ShelfEntry] { SearchMatch.books(by: route.name, in: shelf.entries) }

    private var others: [BookCandidate] {
        // Under every author's name: for a book by two people the catalog may put the other first.
        let keys = Set(mine.flatMap { entry in entry.book.authors.map { SearchMatch.bookKey(title: entry.book.title, author: $0) } })
        return SearchMatch.withoutShown(books, shown: keys)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                let mine = mine
                if !mine.isEmpty {
                    BookPageCard(title: "In your library") {
                        Text("\(mine.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
                    } content: {
                        DividedRows(mine) { LibraryResultRow(entry: $0, showsAuthors: false) }
                    }
                }
                catalog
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
        .task(id: route) { if state != .done { await load() } }
        .refreshable { await load() }
        .navigationDestination(item: $opened) { BookRouteView(api: api, bookId: $0.bookId) }
        .usageScreen("Author")
        .errorAlert($error)
    }

    private var header: some View {
        HStack(spacing: 16) {
            // Their initial when the catalog has no photo, as on the website.
            AvatarImage(url: author?.photoUrl ?? route.photoUrl, name: route.name)
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(route.name)
                    .font(Theme.display(28))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let years = author?.years ?? route.years, !years.isEmpty {
                    Text(years).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 4)
    }

    private var catalog: some View {
        BookPageCard(title: "Books by \(route.name)") {
            let others = others
            if !others.isEmpty {
                CatalogRows(api: api, books: others, wanted: $wanted, error: $error, showsAuthors: false, onOpen: { opened = BookRoute(bookId: $0) })
                GoogleBooksCredit(books: others)
            } else {
                switch state {
                case .loading: note("Loading books…")
                case .failed: note("Couldn't load books by \(route.name). Try again in a moment.")
                case .done: note(mine.isEmpty ? "No books found." : "No other books found.")
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        if books.isEmpty { state = .loading }
        do {
            let found = try await api.authorBooks(name: route.name, openLibraryKey: route.openLibraryKey)
            author = found.author
            books = found.books
            state = .done
        } catch {
            // Leaving the page cancels the request; coming back asks again.
            if Task.isCancelled { return }
            if books.isEmpty { state = .failed }
        }
    }
}
