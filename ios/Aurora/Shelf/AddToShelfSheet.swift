import SwiftUI

/// "Add books" on one of your shelves: finds books in your library and new ones, puts them on the
/// shelf with one tap, and closes back to it. The website's is src/components/add-to-shelf.tsx.
struct AddToShelfSheet: View {
    let api: AuroraAPI
    let collection: ShelfCollection
    @Environment(ShelfModel.self) private var shelf
    @State private var query = ""
    @State private var found: [BookCandidate] = []
    @State private var state = SearchState.idle
    /// Taps here, by copy: on the shelf or off it. They show before the server answers.
    @State private var taps: [UUID: Bool] = [:]
    /// Books added from the catalog, with the copy each became.
    @State private var made: [String: UUID] = [:]
    @State private var adding: Set<String> = []
    /// Saves go one after another, so adding a book and taking it straight off ends as tapped.
    @State private var saving: Task<Void, Never>?
    @State private var error: String?
    @FocusState private var focused: Bool

    private enum SearchState { case idle, loading, done, failed }
    private static let catalogShown = 12

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var typed: Bool { trimmed.count >= SearchMatch.minQuery }
    private var mine: [ShelfEntry] {
        AddToShelf.picks(query, in: shelf.entries, opened: Set(collection.entryIds), fromCatalog: Set(made.values))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchField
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
            .task(id: trimmed) { await search() }
            .onAppear { focused = true }
            .usageScreen("Find a book")
            .usageNoResults(.book, when: typed && state == .done && found.isEmpty)
        }
        .sheetClose("Done")
        .errorAlert($error)
    }

    // MARK: Pieces

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint).accessibilityHidden(true)
            TextField("Title, author or ISBN", text: $query)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel("Search for books to add to \(collection.name)")
            ClearSearchButton(text: $query)
        }
        .glassField()
    }

    @ViewBuilder private var results: some View {
        let mine = self.mine
        let others = self.others(besides: mine)
        if !mine.isEmpty {
            BookPageCard(title: "In your library") {
                DividedRows(mine) { entry in
                    let on = isOn(entry.id)
                    AddToShelfRow(title: entry.book.title, authors: entry.book.authors, coverURL: entry.coverUrl,
                                  detail: SearchMatch.statusLabel(entry.status), on: on) { put(entry.id, on: !on) }
                }
            }
        }
        if !others.isEmpty {
            BookPageCard(title: "More books") {
                DividedRows(others) { book in
                    let copy = made[book.id]
                    let on = copy.map(isOn) ?? false
                    AddToShelfRow(title: book.title, authors: book.authors, coverURL: book.coverUrl,
                                  detail: book.publishedYear.map(String.init),
                                  note: copy != nil && book.shelf == nil ? "On Want to read too" : book.knownLabel,
                                  on: on, busy: adding.contains(book.id)) {
                        if let copy { put(copy, on: !on) } else { add(book) }
                    }
                }
                GoogleBooksCredit(books: others)
            }
        }
        if !typed {
            if mine.isEmpty { note("Every book in your library is on this shelf. Search for a new one.") }
        } else {
            switch state {
            case .idle, .loading: if others.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12) }
            case .failed: note("Book search isn't responding. Try again in a moment.")
            case .done: if mine.isEmpty && others.isEmpty { note("No books match. Try fewer words.") }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// Catalog results, without the books already listed under "In your library".
    private func others(besides mine: [ShelfEntry]) -> [BookCandidate] {
        guard typed else { return [] }
        let shown = Set(mine.map { SearchMatch.bookKey(title: $0.book.title, author: $0.book.authors.first) })
        return Array(SearchMatch.withoutShown(found, shown: shown).prefix(Self.catalogShown))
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

    private func search() async {
        let q = trimmed
        guard typed else {
            found = []
            state = .idle
            return
        }
        state = .loading
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        // The quick half of the results first, as in Add a book.
        if let quick = try? await api.searchBooks(q, suggest: true), !Task.isCancelled, !quick.isEmpty { found = quick }
        if Task.isCancelled { return }
        do {
            let all = try await api.searchBooks(q)
            if Task.isCancelled { return }
            found = all
            state = .done
        } catch {
            if !Task.isCancelled { state = .failed }
        }
    }
}

/// One book to put on the shelf, or take off again.
private struct AddToShelfRow: View {
    let title: String
    let authors: [String]
    let coverURL: String?
    let detail: String?
    var note: String? = nil
    let on: Bool
    var busy = false
    let tap: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // The largest text needs the whole width for the title.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                BookCoverView(title: title, author: authors.first, url: coverURL.flatMap(URL.init(string:)), width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    let facts = [authors.joined(separator: ", "), detail].compactMap { $0 }.filter { !$0.isEmpty }
                    if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2) }
                    if let note { Text(note).font(.caption.weight(.medium)).foregroundStyle(Theme.ink) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Button(busy ? "Adding…" : on ? "Added" : "Add", action: tap)
                .buttonStyle(.smallPill(selected: on))
                .fixedSize()
                .disabled(busy)
                .accessibilityLabel(on ? "Added. Take \(title) off this shelf" : "Add \(title)")
        }
        .padding(.vertical, 8)
    }
}
