import SwiftUI
import UniformTypeIdentifiers

/// The Library tab: every book the reader tracks, however they read it, as a bookcase of
/// covers or a list, with their custom shelves. Books you can read in the app carry a badge;
/// EPUBs on this phone that aren't tracked yet sit in a row above. Matches the website's
/// Library page (/shelf).
struct ShelfView: View {
    let api: AuroraAPI
    @Binding var incomingFile: URL?
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions

    /// Your Library opens in your own order (a new key: everyone starts there once, since it
    /// reads as Recently updated until you arrange a section).
    @AppStorage("library.sort") private var sort: BookcaseSort = .custom
    @AppStorage("shelf.layout") private var layout: BookcaseLayout = .covers
    /// Custom shelves have their own sort, Custom order by default (drag covers to arrange).
    @AppStorage("shelf.collectionSort") private var shelfSort: BookcaseSort = .custom
    /// Library sections folded shut on this phone (a JSON list of section ids).
    @AppStorage("library.collapsed") private var collapsedSections = "[]"
    @State private var arrangingShelves = false
    /// Select mode: books picked to move, shelve or remove together.
    @State private var selecting: Set<UUID>?
    @State private var selected: UUID?
    @State private var searchingBooks = false
    @State private var importingBooks = false
    /// Imported books matched by title, waiting for a check.
    @State private var checkCount = 0
    @State private var showsImporter = false
    @State private var showsFolders = false
    @State private var isImporting = false
    @State private var importError: String?
    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?
    @State private var newShelf = false
    @State private var editingShelf: ShelfCollection?
    @State private var confirmDelete = false
    @State private var error: String?
    @State private var mode: LibraryMode = .books
    @State private var bookActions: BookActions
    /// Search inside your own books, and an optional status to narrow to.
    @State private var searchText = ""
    @State private var statusFilter: String?
    /// Only books or only comics (nil = both).
    @State private var kindFilter: BookcaseKind?
    @State private var showsSearch = false
    @State private var discoverID = UUID()
    /// Books of your series that you don't have yet, for "+ Add" slots when sorting by series.
    @State private var seriesGaps: [String: [MissingSeriesBook]] = [:]
    @Environment(DeepLinks.self) private var links

    enum LibraryMode: String, CaseIterable {
        case books = "My books"
        case discover = "Discover"
    }

    init(api: AuroraAPI, incomingFile: Binding<URL?>) {
        self.api = api
        _incomingFile = incomingFile
        _bookActions = State(initialValue: BookActions(api: api))
    }

    private var selectedShelf: ShelfCollection? { selected.flatMap { id in shelf.collections.first { $0.id == id } } }

    /// Folding applies to the whole Library; a search or one shelf shows every book.
    private var foldedSections: Binding<[String]>? {
        guard Bookcase.sectionsFold(shelf: selectedShelf != nil, stack: false, searching: isSearching) else { return nil }
        return Binding(get: { Bookcase.parseCollapsed(collapsedSections) },
                       set: { collapsedSections = Bookcase.serializeCollapsed($0) })
    }

    private var isSearching: Bool { statusFilter != nil || !Bookcase.searchKey(searchText).isEmpty }
    /// Showing part of each section: nothing is arranged or stacked from here.
    private var isFiltering: Bool { isSearching || kindFilter != nil }
    private var visibleEntries: [ShelfEntry] { Bookcase.filter(shelf.entries, query: searchText, status: statusFilter, kind: kindFilter) }
    private var kindBinding: Binding<BookcaseKind?>? {
        Bookcase.offersKindFilter(shelf.entries, kind: kindFilter) ? $kindFilter : nil
    }

    private var sections: [Bookcase.Section<ShelfEntry>] {
        if let c = selectedShelf {
            let byId = Dictionary(uniqueKeysWithValues: visibleEntries.map { ($0.id, $0) })
            let entries = Bookcase.sort(c.entryIds.compactMap { byId[$0] }, by: shelfSort)
            return entries.isEmpty ? [] : [Bookcase.Section(id: c.id.uuidString, title: c.name, entries: entries)]
        }
        // "+ Add" slots for missing series books would be noise in search results.
        return Bookcase.sections(visibleEntries, sort: sort, missing: isFiltering ? [:] : seriesGaps, order: shelf.libraryOrder)
    }

    var body: some View {
        screenBody
            .usageScreen("Library")
    }

    @ViewBuilder private var screenBody: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Library", selection: $mode) {
                        ForEach(LibraryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)
                    if mode == .discover {
                        DiscoverSection(api: api).id(discoverID)
                    } else if shelf.entries.isEmpty && library.books.isEmpty && !shelf.isLoading {
                        emptyState
                    } else {
                        header
                        if checkCount > 0 { checkBanner }
                        let ofKind = Bookcase.filter(shelf.entries, kind: kindFilter)
                        ShelfChips(
                            total: ofKind.count,
                            collections: shelf.collections,
                            present: Set(ofKind.map(\.id)),
                            selected: $selected,
                            onNew: { newShelf = true },
                            acceptsDrops: true,
                            allLabel: kindFilter == .comics ? "All comics" : "All books"
                        )
                        if isFiltering { filterNote }
                        if isSearching {
                            if sections.isEmpty {
                                EmptyNote("Nothing in your library matches.", detail: "Try fewer words, or another status.")
                            }
                        } else if kindFilter != nil && selectedShelf == nil {
                            if sections.isEmpty { EmptyNote("No \(kindFilter == .comics ? "comics" : "books") here yet.") }
                        } else if let c = selectedShelf {
                            if let d = c.description, !d.isEmpty {
                                Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                            if sections.isEmpty {
                                EmptyNote("No books on this shelf yet.", detail: "Hold a book and choose Add to shelf, or drag it onto this shelf’s pill.")
                            }
                        } else if !untracked.isEmpty {
                            notTracked
                        }
                        // Laid out up front (exact height) unless the library is very large.
                        BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, localCover: localCover, inApp: isInApp,
                                             eager: shelf.entries.count <= 200, ownEntry: { $0 },
                                             // A search shows only part of a section, so its order can't be saved from there.
                                             // A search shows only part of a section, so nothing is arranged or stacked there.
                                             dropOnBook: isFiltering ? nil : bookDrop(onto:in:_:intent:),
                                             takesBookDrops: { selectedShelf != nil ? shelfSort == .custom : Bookcase.sectionTakesDrops($0.id) },
                                             canStack: { selectedShelf == nil && sort != .series && Bookcase.sectionTakesDrops($0.id) },
                                             stackLayout: stacking ? Bookcase.libraryLayout(sections, stackOf: shelf.stackOf, names: shelf.stackNames,
                                                                                            stackOrder: shelf.stackOrder, libraryOrder: shelf.libraryOrder) : nil,
                                             dropOnStack: stacking ? addToStack(_:_:) : nil,
                                             selection: selecting == nil ? nil : Binding(get: { selecting ?? [] }, set: { selecting = $0 }),
                                             sectionDrops: true,
                                             folded: foldedSections)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .watchesBookDrags(bookActions)
            .overlay(alignment: .bottom) {
                if let picked = selecting {
                    SelectionBar(selected: shelf.entries.filter { picked.contains($0.id) }) { selecting = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: selecting == nil)
            .ambientBackground()
            .navigationTitle(mode == .discover ? "Discover" : selecting.map { $0.isEmpty ? "Select books" : "\($0.count) selected" } ?? selectedShelf?.name ?? "Library")
            .wideTitleInline()
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar { toolbar }
            .searchable(text: $searchText, isPresented: $showsSearch, prompt: "Title, author or series")
            .onChange(of: mode) { _, new in
                if new == .discover { showsSearch = false; searchText = "" }
            }
            .refreshable {
                if mode == .discover { discoverID = UUID() } else { await shelf.refresh() }
            }
            .task {
                await shelf.load()
                await loadCheckCount()
            }
            .onChange(of: mode) { selecting = nil }
            .task(id: sort == .series ? shelf.version : -1) {
                guard sort == .series, !shelf.entries.isEmpty else { return }
                if let gaps = try? await api.seriesGaps(for: shelf.entries) { seriesGaps = gaps }
            }
            .onChange(of: links.pending, initial: true) {
                switch links.pending {
                case .discover:
                    mode = .discover
                    links.pending = nil
                case .importBooks, .findBook:
                    let route = links.pending
                    links.pending = nil
                    Task {
                        // A sheet that was just closed (What's new, Account) has to finish
                        // sliding away before another can open.
                        try? await Task.sleep(for: .milliseconds(450))
                        if route == .importBooks { importingBooks = true } else { searchingBooks = true }
                    }
                default:
                    break
                }
            }
            .navigationDestination(for: ShelfEntry.self) { entry in BookDetailView(api: api, entryId: entry.id) }
            .navigationDestination(for: PhoneBooksRoute.self) { _ in PhoneBooksView(api: api) }
            .navigationDestination(for: StackRoute.self) { route in
                StackView(api: api, stackId: route.id, layout: layout, localCover: localCover, inApp: isInApp)
            }
            .socialDestinations(api: api)
            .overlay { if isImporting { ProgressView("Adding book…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
        }
        .bookActions(bookActions)
        .sheet(isPresented: $searchingBooks) {
            BookSearchSheet(api: api, purpose: .shelf) { await shelf.refresh() }
        }
        .sheet(isPresented: $importingBooks, onDismiss: { Task { await loadCheckCount() } }) {
            ImportBooksView(api: api) { await shelf.refresh() }
        }
        .sheet(isPresented: $showsFolders) {
            FoldersSheet(api: api)
        }
        .sheet(isPresented: $newShelf) {
            ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                let id = try await api.createCollection(name: name)
                await shelf.reloadCollections()
                selected = id
            }
        }
        .sheet(isPresented: $arrangingShelves) {
            ArrangeShelvesSheet(collections: shelf.collections) { ids in
                try await api.reorderCollections(ids)
                shelf.setCollectionOrder(ids)
            }
        }
        .sheet(item: $editingShelf) { c in
            ShelfNameSheet(
                title: "Edit shelf",
                initialName: c.name,
                initialDescription: c.description ?? "",
                showsDescription: true,
                existing: shelf.collections.filter { $0.id != c.id }.map(\.name)
            ) { name, description in
                try await api.updateCollection(c.id, name: name, description: description)
                await shelf.reloadCollections()
            }
        }
        .confirmationDialog("Delete “\(selectedShelf?.name ?? "")”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete shelf", role: .destructive) { deleteSelected() }
        } message: {
            Text("Its books stay in your library.")
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: BookImporter.contentTypes, allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { importBook(url) }
        }
        .onChange(of: incomingFile, initial: true) { _, url in
            if let url {
                incomingFile = nil
                importBook(url)
            }
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await shelf.refresh() } }
        }
        .sheet(item: $linkingBook) { book in
            LinkBookSheet(book: book, api: api, library: library)
        }
        .alert("Couldn't add that book", isPresented: .constant(importError != nil)) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .errorAlert($error)
    }

    // MARK: Pieces

    private var header: some View {
        let read = shelf.finished.count
        return HStack(alignment: .center, spacing: 10) {
            Text("\(Bookcase.countLabel(shelf.entries.count)), \(read) read")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
            Spacer()
            if let username = shelf.username {
                ShareLink(item: AppConfig.webURL.appending(path: "people/\(username)")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.smallPill)
                .accessibilityLabel("Share my profile")
            }
        }
    }

    /// EPUBs on this phone not linked to a book in the library: one tap to track them.
    private var untracked: [LocalBook] { library.sortedBooks.filter { !$0.isLinked } }

    private var notTracked: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not tracked yet").font(Theme.display(22)).foregroundStyle(Theme.ink)
                    Text("EPUBs and comics on this \(DeviceName.casual). Track one to log progress and share it with friends.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                Spacer()
                NavigationLink("See all", value: PhoneBooksRoute())
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(untracked.prefix(12)) { book in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { openBook = book } label: {
                                BookCoverView(title: book.title, author: book.authors.first, image: library.coverImage(for: book), width: 84)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(book.title), open in the reader")
                            Button("Track") { linkingBook = book }
                                .buttonStyle(.smallPill)
                                .accessibilityLabel("Track \(book.title)")
                        }
                        .contextMenu { PhoneBookMenu(book: book, linkingBook: $linkingBook) }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "books.vertical")
                .font(.system(size: 44))
                .foregroundStyle(Theme.aurora)
            (Text("Your library is ") + Text("empty.").italic().fontWeight(.regular))
                .font(Theme.display(30))
                .foregroundStyle(Theme.ink)
            Text("Add what you're reading now. Kindle, Audible, library and paper books all count; you log progress by hand. DRM-free EPUBs and comics (CBZ, CBR, PDF) can be read right here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Find a book") { searchingBooks = true }
                .buttonStyle(.pill)
            Button("Import from Goodreads and more") { importingBooks = true }
                .buttonStyle(.pillSecondary)
            Button("Import an EPUB or comic") { showsImporter = true }
                .buttonStyle(.pillSecondary)
        }
        .padding(28)
        .glassPanel()
        .padding(.top, 20)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting != nil {
            ToolbarItem(placement: .topBarLeading) {
                let visible = sections.flatMap(\.entries).map(\.id)
                Button(selecting?.count == visible.count ? "Select none" : "Select all") {
                    selecting = selecting?.count == visible.count ? [] : Set(visible)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { selecting = nil }.fontWeight(.semibold)
            }
        } else {
            libraryToolbar
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { AccountMenu() }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if mode == .books {
                if selectedShelf != nil {
                    BookcaseOptionsMenu(sort: $shelfSort, layout: $layout, allowsCustom: true, status: $statusFilter, kind: kindBinding)
                } else {
                    BookcaseOptionsMenu(sort: $sort, layout: $layout, allowsCustom: true, status: $statusFilter, kind: kindBinding)
                }
            }
            if mode == .books, let c = selectedShelf {
                Menu {
                    Button("Edit shelf", systemImage: "pencil") { editingShelf = c }
                    if shelf.collections.count > 1 {
                        Button("Arrange shelves", systemImage: "arrow.up.arrow.down") { arrangingShelves = true }
                    }
                    Button("Delete shelf", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Shelf options")
            }
            Menu {
                // Paper, Kindle or Audible books: put them on the shelf to log progress.
                Button("Find a book to track", systemImage: "magnifyingglass") { searchingBooks = true }
                Button("Import from Goodreads and more", systemImage: "square.and.arrow.down") { importingBooks = true }
                Button("Import an EPUB or Comic", systemImage: "doc.badge.plus") { showsImporter = true }
                Button("Read from a Folder", systemImage: "folder") { showsFolders = true }
                Divider()
                if !shelf.entries.isEmpty {
                    Button("Select books", systemImage: "checkmark.circle") { selecting = [] }
                }
                Button("New shelf", systemImage: "rectangle.stack.badge.plus") { newShelf = true }
                if shelf.collections.count > 1 {
                    Button("Arrange shelves", systemImage: "arrow.up.arrow.down") { arrangingShelves = true }
                }
            } label: {
                Image(systemName: "plus").foregroundStyle(Theme.ink)
            }
            .accessibilityLabel("Add")
            .disabled(isImporting)
        }
    }

    /// What the search or status filter left, with a way back to everything.
    private var filterNote: some View {
        HStack(spacing: 10) {
            let count = sections.reduce(0) { $0 + $1.entries.count }
            let total = Bookcase.filter(shelf.entries, kind: kindFilter).count
            let counted = Bookcase.countLabel(count, kind: kindFilter) + (isSearching ? " of \(total)" : "")
            Text([statusFilter.flatMap { Bookcase.statusTitles[$0] }, counted]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
            Spacer()
            Button("Clear") {
                searchText = ""
                statusFilter = nil
                kindFilter = nil
                showsSearch = false
            }
            .buttonStyle(.smallPill)
        }
    }

    private var checkBanner: some View {
        Button { importingBooks = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle").foregroundStyle(Theme.accent)
                Text(checkCount == 1 ? "1 imported book to check" : "\(checkCount) imported books to check")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.inkFaint)
            }
            .glassPanel(cornerRadius: 18, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private func loadCheckCount() async {
        if let overview = try? await api.importsOverview() { checkCount = overview.checks.count }
    }

    // MARK: Actions

    /// Stacks show on your whole Library's status sections, not on a shelf or in a search.
    private var stacking: Bool { selectedShelf == nil && !isFiltering && sort != .series }

    /// A book dropped on another. On your Library: on the center of the cover of a book with
    /// the same status (a Read book of any year), the two are stacked; otherwise, from another
    /// section, it moves there; near an edge, in Custom order, it goes before or after that
    /// book. On a custom shelf in Custom order, before or after.
    private func bookDrop(onto target: ShelfEntry, in section: Bookcase.Section<ShelfEntry>, _ urls: [URL], intent: BookDropIntent) {
        guard let moved = bookActions.entry(dropped: urls), moved.id != target.id else {
            bookActions.endDrag()
            return
        }
        if selectedShelf == nil {
            if intent == .stack, moved.status == target.status {
                bookActions.endDrag()
                Task { await bookActions.stack([target, moved], into: nil) }
                return
            }
            guard section.entries.contains(where: { $0.id == moved.id }) else {
                _ = bookActions.drop(urls, onSection: section.id, title: section.title)
                return
            }
            guard sort == .custom else {
                bookActions.endDrag()
                return
            }
        }
        reorder(moved, onto: target, after: intent == .after, in: section)
    }

    /// A book dropped on a stack tile: into the stack, if it has the same status (a Read book
    /// can be from another year).
    private func addToStack(_ stack: UUID, _ urls: [URL]) -> Bool {
        bookActions.endDrag()
        guard let moved = bookActions.entry(dropped: urls),
              let member = shelf.entries.first(where: { shelf.stackOf[$0.id] == stack }) else { return false }
        guard moved.status == member.status else {
            bookActions.show("Stacks hold books with one status, like all Read.")
            return false
        }
        if shelf.stackOf[moved.id] != stack {
            Task { await bookActions.stack([moved], into: stack) }
        }
        return true
    }

    /// Custom order: the moved book goes just before or after the target in the section (or shelf).
    private func reorder(_ moved: ShelfEntry, onto target: ShelfEntry, after: Bool, in section: Bookcase.Section<ShelfEntry>) {
        let current = selectedShelf?.entryIds ?? section.entries.map(\.id)
        bookActions.endDrag()
        guard current.contains(moved.id) else { return }
        let ids = Self.moving(moved.id, onto: target.id, after: after, in: current)
        if let c = selectedShelf {
            withAnimation(.snappy) { shelf.setOrder(of: c.id, entryIds: ids) }
            Haptics.success()
            Task {
                await perform($error) { try await api.reorderCollectionBooks(c.id, entryIds: ids) }
                if error != nil { await shelf.reloadCollections() }
            }
        } else {
            withAnimation(.snappy) { shelf.setLibraryOrder(ids) }
            Haptics.success()
            Task {
                await perform($error) { try await api.reorderLibrary(entryIds: ids) }
                if error != nil { await shelf.refresh() }
            }
        }
    }

    /// The order with `moved` placed just before or just after `target`.
    static func moving(_ moved: UUID, onto target: UUID, after: Bool, in order: [UUID]) -> [UUID] {
        guard order.contains(moved), order.contains(target) else { return order }
        var ids = order.filter { $0 != moved }
        let at = ids.firstIndex(of: target) ?? ids.count
        ids.insert(moved, at: after ? at + 1 : at)
        return ids
    }

    private func isInApp(_ entry: ShelfEntry) -> Bool {
        library.books.contains { $0.shelfEntryId == entry.id }
    }

    private func localCover(_ entry: ShelfEntry) -> UIImage? {
        // Cover art the reader chose wins over the downloaded book's own cover.
        guard entry.ownCoverUrl == nil else { return nil }
        return library.books.first { $0.shelfEntryId == entry.id }.flatMap(library.coverImage)
    }

    private func deleteSelected() {
        guard let id = selected else { return }
        Task {
            await perform($error) { try await api.deleteCollection(id) }
            selected = nil
            await shelf.reloadCollections()
        }
    }

    private func importBook(_ url: URL) {
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                switch try await BookImporter.importBook(from: url, into: library) {
                case .added(let book):
                    linkingBook = book
                case .alreadyInLibrary(let book):
                    openBook = book
                }
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}
