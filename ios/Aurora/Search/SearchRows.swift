import SwiftUI

/// Rows with a thin line between them, for the cards in Search and on an author's page.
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

/// One of your own books: opens its page.
struct LibraryResultRow: View {
    let entry: ShelfEntry
    /// Off on an author's page, where the name is already the title.
    var showsAuthors = true

    var body: some View {
        NavigationLink(value: BookRoute(bookId: entry.bookId)) {
            HStack(spacing: 12) {
                BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.coverUrl.flatMap(URL.init(string:)), width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [showsAuthors ? entry.book.authors.joined(separator: ", ") : nil, SearchMatch.statusLabel(entry.status)].compactMap { $0 }.filter { !$0.isEmpty }
                    Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .zoomsFromCover(of: entry.bookId)
        // Before the hold menu, as on Home: see `alsoReading`.
        .bookSwipeActions(ifOwn: entry)
        .bookMenu(bookId: entry.bookId, title: entry.book.title, author: entry.book.authors.first,
                  coverURL: entry.coverUrl.flatMap(URL.init(string:)), known: entry)
    }
}

/// Books from the catalogs: each opens its page (so you can look before you add) or goes
/// straight on Want to read. "Reading it now?" then takes that button's place, for a book
/// you've already started.
struct CatalogRows: View {
    let api: AuroraAPI
    let books: [BookCandidate]
    /// Added from this screen (candidate ids): the row says so and its button goes away.
    @Binding var wanted: Set<String>
    @Binding var error: String?
    /// Off on an author's page, where the name is already the title.
    var showsAuthors = true
    let onOpen: (UUID) -> Void
    var onWant: () -> Void = {}
    /// The catalog id each added book got.
    @State private var bookIds: [String: UUID] = [:]
    /// Moved on from Want to read to Reading now, with "Reading it now?".
    @State private var reading: Set<String> = []
    @State private var busy: String?
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// How wide a row is, and the width from which "Want to read" fits beside a title in
    /// words. Narrower (an iPhone, the folded Duo) it's a plus, so the title has the room.
    @State private var rowWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var roomyRow: CGFloat = 420

    var body: some View {
        DividedRows(books) { book in row(book) }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { rowWidth = $0 }
    }

    private func row(_ book: BookCandidate) -> some View {
        let added = wanted.contains(book.id)
        let largeText = dynamicTypeSize.isAccessibilitySize
        // "Reading it now?" is long: on a narrow row it sits under the title, in line with it.
        let asksBelow = asksIfReading(book, added: added) && rowWidth < roomyRow && !largeText
        // The button otherwise keeps its place on the right and a long title wraps beside it, so
        // rows have the same shape (the folded Duo is narrow). Very large text stacks them too.
        let layout = largeText || asksBelow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            openButton(book, added: added)
            wantButton(book, added: added)
                .padding(.leading, asksBelow ? Self.coverWidth + Self.coverGap : 0)
        }
        .padding(.vertical, 8)
    }

    private static let coverWidth: CGFloat = 40
    private static let coverGap: CGFloat = 12

    private func asksIfReading(_ book: BookCandidate, added: Bool) -> Bool { added && !reading.contains(book.id) }

    private func openButton(_ book: BookCandidate, added: Bool) -> some View {
        Button { open(book) } label: {
            HStack(spacing: Self.coverGap) {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: Self.coverWidth)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [showsAuthors ? book.authors.joined(separator: ", ") : nil, book.publishedYear.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }
                    if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    if let label = reading.contains(book.id) ? "Reading now" : added ? "Added to Want to read" : book.knownLabel {
                        Text(label).font(.caption.weight(.medium)).foregroundStyle(Theme.ink)
                    }
                }
                .multilineTextAlignment(.leading)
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
                if rowWidth < roomyRow && !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: "plus").font(.footnote.weight(.bold)).frame(width: 16, height: 16)
                } else {
                    Text("Want to read")
                }
            }
            .buttonStyle(.smallPill)
            .fixedSize()
            .disabled(busy != nil)
            .accessibilityLabel("Want to read \(book.title)")
        } else if asksIfReading(book, added: added) {
            Button("Reading it now?") { readNow(book) }
                .buttonStyle(.smallPill)
                .fixedSize()
                .disabled(busy != nil)
                .accessibilityHint("Moves \(book.title) to Reading now")
        }
    }

    private func open(_ book: BookCandidate) {
        busy = book.id
        Task {
            await perform($error) { onOpen(try await api.upsertBook(book)) }
            busy = nil
        }
    }

    private func readNow(_ book: BookCandidate) {
        busy = book.id
        Task {
            await perform($error) {
                if let bookId = bookIds[book.id] {
                    _ = try await api.place(bookId: bookId, status: "reading", pages: book.pageCount, via: .search)
                } else {
                    _ = try await api.shelve(candidate: book, status: "reading", via: .search)
                }
                reading.insert(book.id)
            }
            busy = nil
            await shelf.refresh()
        }
    }

    private func want(_ book: BookCandidate) {
        busy = book.id
        Task {
            await perform($error) {
                bookIds[book.id] = try await api.shelve(candidate: book, status: "want_to_read", via: .search).bookId
                wanted.insert(book.id)
                onWant()
            }
            busy = nil
            await shelf.refresh()
        }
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

/// An author: opens their page.
struct AuthorResultRow: View {
    let author: AuthorMatch

    var body: some View {
        NavigationLink(value: author.route) {
            HStack(spacing: 12) {
                AvatarImage(url: author.catalog?.photoUrl, name: author.name)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(author.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !author.facts.isEmpty {
                        Text(author.facts).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A comic series or a single issue: opens the comic sheet on it, where it can be added.
struct ComicResultRow: View {
    let title: String
    let facts: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    if !facts.isEmpty { Text(facts).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A place in the app, under "Go to".
struct PlaceResultRow: View {
    let place: SearchPlace
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: place.symbol)
                    .foregroundStyle(.pageAccent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(place.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
