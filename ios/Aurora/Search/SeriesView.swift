import SwiftUI

/// A series: every book of it in reading order, yours marked, and a way to add the rest at once.
/// The same as /series on the website. Your half comes from your shelf, so it shows at once; the
/// catalogs' arrives after it.
struct SeriesView: View {
    let api: AuroraAPI
    let route: SeriesRoute
    @Environment(ShelfModel.self) private var shelf
    @Environment(BookActions.self) private var actions: BookActions?
    @State private var page: SeriesPage?
    @State private var failed = false
    @State private var space = SeriesSpace()
    @State private var added = AddedBooks(via: .series)
    @State private var asksFirst = false
    @State private var isAddingRest = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let label { addRestButton(label) }
                if !space.tiles.isEmpty {
                    DividedRows(space.tiles) { row($0) }
                        // The rows bring their own room above and below.
                        .padding(.vertical, -8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Books in \(route.name)")
                        .boxed()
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
            .readableColumn(WideLayout.underTitleWidth)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .onChange(of: shelf.entries, initial: true) { arrange() }
        .task(id: route) { if page == nil { await load() } }
        .refreshable { await load() }
        .opensPage($added.opened)
        .screenConfirmation("Add \(Words.counted(rest.count, "book")) to Want to read?", isPresented: $asksFirst) {
            Button("Add them") { addRest() }
        } message: {
            Text("You can take any of them off again.")
        }
        .usageScreen("Series")
        .errorAlert($error)
        .errorAlert($added.error)
    }

    // MARK: Header

    private var author: String? {
        route.author ?? page?.author ?? space.tiles.first { $0.status != nil }?.authors.first
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            SeriesStack(name: route.name,
                        books: space.tiles.prefix(SeriesSearch.covers).map { .init(title: $0.title, authors: $0.authors, coverUrl: $0.coverUrl) },
                        large: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(route.name)
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let author {
                    HStack(spacing: 4) {
                        Text("Series ·").font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize()
                        AuthorLinks(authors: [author])
                    }
                } else {
                    Text("Series").font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                if !space.tiles.isEmpty && (page != nil || failed) {
                    Text(countLine).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Books added on this page count as yours before your shelf has reloaded.
    private var missing: [AuthorTile] { space.missing.filter { $0.candidate.map { added[$0] == nil } ?? false } }
    private var mine: Int { space.tiles.count - missing.count }
    private var countLine: String { SeriesSpace.countLine(of: space.tiles.count, mine: mine) }

    // MARK: The rest at once

    private var label: String? { page == nil ? nil : SeriesSpace.addRestLabel(mine: mine, missing: missing.count) }
    /// What one press adds.
    private var rest: [BookCandidate] { missing.prefix(SeriesSpace.addRestMost).compactMap(\.candidate) }

    private func addRestButton(_ label: String) -> some View {
        Button {
            if missing.count > SeriesSpace.addRestAsks { asksFirst = true } else { addRest() }
        } label: {
            if isAddingRest { Text("Adding…") } else { Label(label, systemImage: "plus") }
        }
        .buttonStyle(.pillWide)
        .disabled(isAddingRest || added.busy != nil)
    }

    private func addRest() {
        let books = rest
        isAddingRest = true
        Task {
            var count = 0
            await perform($error) {
                let ids = try await api.addSeries(books)
                for (id, bookId) in ids { added.mark(id, bookId: bookId, status: "want_to_read") }
                count = ids.count
            }
            isAddingRest = false
            await shelf.refresh()
            guard count > 0 else { return }
            Haptics.success()
            actions?.show("Added \(Words.counted(count, "book")) to Want to read")
        }
    }

    // MARK: Its books

    @ViewBuilder private func row(_ tile: AuthorTile) -> some View {
        // A row added here keeps its "Reading it now?" once your shelf has the book.
        let candidate = tile.candidate ?? page?.books.first { book in tile.bookId != nil && added[book]?.bookId == tile.bookId }
        if let candidate {
            CandidateRow(api: api, book: candidate, title: tile.numberedTitle, line: tile.year.map(String.init) ?? "", added: added)
        } else if let entry = tile.bookId.flatMap({ shelf.entry(bookId: $0) }) {
            LibraryResultRow(entry: entry, title: tile.numberedTitle,
                             line: ResultRow.says(tile.year.map(String.init), SearchMatch.statusLabel(entry.status)))
        }
    }

    /// While the catalogs' half is on its way, or when there is none.
    private var note: String? {
        if page == nil {
            if failed { return "Couldn't load the whole series. Try again in a moment." }
            return space.tiles.isEmpty ? "Loading the series…" : "Loading the rest of the series…"
        }
        return space.tiles.isEmpty ? "No books found." : nil
    }

    // MARK: Work

    /// Sorts your books and the catalogs' into one list. Kept, rather than worked out each time
    /// the page draws: it goes through your whole shelf.
    private func arrange() {
        space = SeriesSpace(name: route.name, author: route.author ?? page?.author, shelf: shelf.entries, found: page?.books ?? [])
    }

    private func load() async {
        failed = false
        do {
            page = try await api.seriesPage(name: route.name, author: route.author)
            arrange()
        } catch {
            // Leaving the page cancels the request; coming back asks again.
            if Task.isCancelled { return }
            failed = page == nil
        }
    }
}
