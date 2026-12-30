import SwiftUI

/// "Add books" on one of your shelves: finds books in your library and new ones, puts them on the
/// shelf with one tap, and closes back to it. The website's is src/components/add-to-shelf.tsx.
struct AddToShelfSheet: View {
    let api: AuroraAPI
    let collection: ShelfCollection
    @Environment(ShelfModel.self) private var shelf
    @State private var query = ""
    @State private var finder = BookFinder()
    /// Taps here, by copy: on the shelf or off it. They show before the server answers.
    @State private var taps: [UUID: Bool] = [:]
    /// Books added from the catalog, with the copy each became.
    @State private var made: [String: UUID] = [:]
    @State private var adding: Set<String> = []
    /// Saves go one after another, so adding a book and taking it straight off ends as tapped.
    @State private var saving: Task<Void, Never>?
    @State private var error: String?
    @FocusState private var focused: Bool

    private static let catalogShown = 12

    private var typed: Bool { BookFinder.isTyped(query) }
    private var mine: [ShelfEntry] {
        AddToShelf.picks(query, in: shelf.entries, opened: Set(collection.entryIds), fromCatalog: Set(made.values))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SearchField(prompt: "Title, author or ISBN", text: $query, label: "Search for books to add to \(collection.name)", focus: $focused)
                    results
                }
                .padding(20)
                .readableColumn(720)
            }
            .ambientBackground()
            // At once: on the folded Duo the keyboard leaves room for two books.
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Add to \(collection.name)")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .task(id: query) { await finder.look(for: query, ask: api.searchBooks) }
            .onAppear { focused = true }
            .usageScreen("Find a book")
            .usageNoResults(.book, when: typed && finder.state == .done && finder.books.isEmpty)
        }
        .sheetClose("Done")
        .errorAlert($error)
    }

    // MARK: Pieces

    @ViewBuilder private var results: some View {
        let mine = self.mine
        let others = self.others(besides: mine)
        if !mine.isEmpty {
            BookPageCard(title: "In your library") {
                DividedRows(mine) { entry in
                    let on = isOn(entry.id)
                    PickRow(title: entry.book.title, authors: entry.book.authors, coverURL: entry.coverUrl,
                            detail: SearchMatch.statusLabel(entry.status), action: word(on), label: label(entry.book.title, on), on: on) { put(entry.id, on: !on) }
                }
            }
        }
        if !others.isEmpty {
            BookPageCard(title: "More books") {
                DividedRows(others) { book in
                    let copy = made[book.id]
                    let on = copy.map(isOn) ?? false
                    PickRow(book, action: word(on), label: label(book.title, on),
                            note: copy != nil && book.shelf == nil ? "On Want to read too" : nil,
                            on: on, busy: adding.contains(book.id)) {
                        if let copy { put(copy, on: !on) } else { add(book) }
                    }
                }
                GoogleBooksCredit(books: others)
            }
        }
        if typed {
            FinderSays(state: finder.state, found: others.count, listed: mine.count + others.count)
        } else if mine.isEmpty {
            FinderNote("Every book in your library is on this shelf. Search for a new one.")
        }
    }

    private func word(_ on: Bool) -> String { on ? "Added" : "Add" }

    private func label(_ title: String, _ on: Bool) -> String { on ? "Added. Take \(title) off this shelf" : "Add \(title)" }

    /// Catalog results, without the books already listed under "In your library".
    private func others(besides mine: [ShelfEntry]) -> [BookCandidate] {
        guard typed else { return [] }
        let shown = Set(mine.map { SearchMatch.bookKey(title: $0.book.title, author: $0.book.authors.first) })
        return Array(SearchMatch.withoutShown(finder.books, shown: shown).prefix(Self.catalogShown))
    }

    // MARK: Doing

    private func isOn(_ copy: UUID) -> Bool {
        taps[copy] ?? (shelf.collections.first { $0.id == collection.id } ?? collection).entryIds.contains(copy)
    }

    private func put(_ copy: UUID, on: Bool) {
        taps[copy] = on
        Haptics.tap()
        save {
            // Not saved: the row says again what the shelf holds.
            if !(await performed($error) { try await api.setOnCollection(collection.id, entryId: copy, on: on) }) { taps[copy] = nil }
            await shelf.reloadCollections()
        }
    }

    private func add(_ book: BookCandidate) {
        adding.insert(book.id)
        Haptics.tap()
        save {
            await perform($error) {
                let copy = try await api.addToCollection(collection.id, candidate: book)
                made[book.id] = copy
                taps[copy] = true
            }
            adding.remove(book.id)
            await shelf.refresh()
        }
    }

    private func save(_ work: @escaping @MainActor () async -> Void) {
        let before = saving
        saving = Task {
            await before?.value
            await work()
        }
    }
}
