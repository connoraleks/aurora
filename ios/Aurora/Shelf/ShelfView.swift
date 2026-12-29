import SwiftUI
import UniformTypeIdentifiers

/// The Library tab: every book the reader tracks, however they read it, as a bookcase of
/// covers or a list, with their custom shelves. Books you can read in the app carry a badge;
/// EPUBs on this phone that aren't tracked yet sit in a row above. Matches the website's
/// Library page (/shelf).
struct ShelfView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions

    /// How your whole Library is arranged on this phone: Group by, Stack series and Sort by.
    /// It starts from the sort this phone used before Group by.
    @AppStorage("library.arrange") private var arrangement: LibraryArrangement = .migrated()
    @AppStorage("shelf.layout") private var layout: BookcaseLayout = .covers
    /// Custom shelves have their own sort, My order by default (drag covers to arrange).
    @AppStorage("shelf.collectionSort") private var shelfSort: BookcaseSort = .custom
    /// Library sections folded shut on this phone (a JSON list of section ids).
    @AppStorage("library.collapsed") private var collapsedSections = "[]"
    /// Your shelf style and keepsakes as last loaded ("oak|plant,cat"), so the boards are
    /// there from the first frame. Chosen in Customize your page, the style from the options too.
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    /// The last shelf style picked in the options, being saved: it ends with the one that's saved.
    @State private var shelfStyleSave: Task<ShelfLook.Style, Never>?
    @State private var shelfStyleError: String?
    /// The Library's pushed screens, so a second tap on its rail tab can go back to the top.
    @State private var path = NavigationPath()
    /// A shelf's own page, opened from the shelf menu's "Share this shelf".
    @State private var shelfPage: ShelfRoute?
    @State private var arrangingShelves = false
    @State private var showsOptions = false
    /// What the options were closed for: it opens once the sheet is away.
    @State private var afterOptions: AfterOptions?
    /// Bookcase look, from the options. Closing it comes back here.
    @State private var showsBookcaseLook = false
    /// Select mode: books picked to move, shelve or remove together.
    @State private var selecting: Set<UUID>?
    @State private var selected: UUID?
    /// Lending or Borrowed, opened from the same menu as your own shelves.
    @State private var openLoan: LoanShelf.Kind?
    @State private var importingBooks = false
    /// Imported books matched by title, waiting for a check.
    @State private var checkCount = 0
    @State private var showsImporter = false
    @State private var showsPlaces = false
    @State private var isImporting = false
    @State private var importError: String?
    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?
    /// A file about to be removed from this device (PhoneBookMenu asks first).
    @State private var removingBook: LocalBook?
    @State private var newShelf = false
    /// The gear at the top right: Settings, as from the You tab.
    @State private var showsSettings = false
    @Environment(\.usesSideColumn) private var usesSideColumn
    @State private var editingShelf: ShelfCollection?
    /// "Add books" is open for this shelf.
    @State private var addingTo: ShelfCollection?
    @State private var confirmDelete = false
    @State private var error: String?
    @State private var mode: LibraryMode = .books
    @State private var bookActions: BookActions
    /// Search inside your own books, and an optional status to narrow to.
    @State private var searchText = ""
    @State private var statusFilter: String?
    /// Only books or only comics (nil = both).
    @State private var kindFilter: BookcaseKind?
    /// Only the books that carry one of your tags (nil = any).
    @State private var tagFilter: String?
    /// Goes up by one each time a tag link asks for the top of the Library.
    @State private var topJump = 0
    private static let topID = "library-top"
    @FocusState private var searchFocused: Bool
    /// The search box, in the shelf name's place.
    @State private var showsSearch = false
    @State private var discoverID = UUID()
    /// Books of your series that you don't have yet, for "+ Add" slots when arranging by series.
    @State private var seriesGaps: [String: [MissingSeriesBook]] = [:]
    /// Arranged by genre: how many books are still being looked up (nil = not looking).
    @State private var findingGenres: Int?
    @Environment(DeepLinks.self) private var links

    private enum AfterOptions { case bookcaseLook, select }

    enum LibraryMode: String, CaseIterable {
        case books = "My books"
        case discover = "Discover"
    }

    init(api: AuroraAPI) {
        self.api = api
        _bookActions = State(initialValue: BookActions(api: api))
    }

    private var selectedShelf: ShelfCollection? { selected.flatMap { id in shelf.collections.first { $0.id == id } } }

    /// The open Lending or Borrowed shelf. Once it's empty it's gone, and the whole Library shows.
    private var loanShelf: LoanShelf? { openLoan.flatMap { kind in shelf.loanShelves.first { $0.id == kind } } }
    /// Every book, not one shelf of them.
    private var showsAll: Bool { selectedShelf == nil && loanShelf == nil }

    /// Folding applies to the whole Library; a search or one shelf shows every book.
    private var foldedSections: Binding<[String]>? {
        guard Bookcase.sectionsFold(shelf: !showsAll, stack: false, searching: isSearching) else { return nil }
        return Binding(get: { Bookcase.parseCollapsed(collapsedSections) },
                       set: { collapsedSections = Bookcase.serializeCollapsed($0) })
    }

    /// The tag the Library is narrowed to, while you still use it.
    private var activeTag: String? { BookTags.known(tagFilter, in: shelf.tags.all) }
    /// Offered once you have a tag.
    private var tagBinding: Binding<String?>? {
        shelf.tags.all.isEmpty ? nil : Binding(get: { activeTag }, set: { tagFilter = $0 })
    }
    private var isSearching: Bool { statusFilter != nil || activeTag != nil || !Bookcase.searchKey(searchText).isEmpty }
    /// Showing part of each section: nothing is arranged or stacked from here.
    private var isFiltering: Bool { isSearching || kindFilter != nil }
    private var visibleEntries: [ShelfEntry] {
        BookTags.filter(Bookcase.filter(shelf.entries, query: searchText, status: statusFilter, kind: kindFilter),
                        index: shelf.tags, tag: activeTag) { $0.id }
    }
    private var kindBinding: Binding<BookcaseKind?>? {
        Bookcase.offersKindFilter(shelf.entries, kind: kindFilter) ? $kindFilter : nil
    }

    private var sections: [Bookcase.Section<ShelfEntry>] {
        if let loanShelf {
            // In the order they come: with friends first, then at home.
            let byId = Dictionary(uniqueKeysWithValues: visibleEntries.map { ($0.id, $0) })
            return loanShelf.groups.compactMap { group in
                let entries = group.entryIds.compactMap { byId[$0] }
                return entries.isEmpty ? nil : Bookcase.Section(id: group.id, title: group.title, entries: entries)
            }
        }
        if let c = selectedShelf {
            let byId = Dictionary(uniqueKeysWithValues: visibleEntries.map { ($0.id, $0) })
            let entries = Bookcase.sort(c.entryIds.compactMap { byId[$0] }, by: shelfSort)
            return entries.isEmpty ? [] : [Bookcase.Section(id: c.id.uuidString, title: c.name, entries: entries)]
        }
        return librarySections(arrangement)
    }

    /// The whole Library, grouped and sorted like this.
    private func librarySections(_ arrangement: LibraryArrangement) -> [Bookcase.Section<ShelfEntry>] {
        // "+ Add" slots for missing series books would be noise in search results.
        Bookcase.arrangedSections(visibleEntries, arrangement, missing: isFiltering ? [:] : seriesGaps, libraryOrder: shelf.libraryOrder,
                                         readOrder: shelf.readOrder,
                                         shelves: shelf.collections.map { (id: $0.id, name: $0.name, entryIds: $0.entryIds) })
    }

    /// While your books aren't in your own order: why one can't be dragged to a new place, and what
    /// would let it. Not under a search or filter, which has its own line and way back.
    private var orderOffer: OrderOffer? {
        guard !isFiltering, loanShelf == nil else { return nil }
        guard selectedShelf != nil else { return arrangement.orderOffer }
        return shelfSort == .custom ? nil : OrderOffer(why: shelfSort.note)
    }

    private func take(_ offer: OrderOffer) {
        Haptics.select()
        Motion.run {
            if let new = offer.arrangement { arrangement = new } else { shelfSort = .custom }
        }
    }

    /// The custom shelf a "My shelves" section shows.
    private func shelfShown(in section: Bookcase.Section<ShelfEntry>) -> ShelfCollection? {
        guard showsAll, arrangement.by == .shelves else { return nil }
        return shelf.collections.first { Bookcase.shelfSectionId($0.id) == section.id }
    }

    /// Whether dragging rearranges the books of a section: a custom shelf in My order, or
    /// your Library in your own order (its status and year sections, or a shelf's section).
    private func rearranges(_ section: Bookcase.Section<ShelfEntry>) -> Bool {
        if selectedShelf != nil { return shelfSort == .custom }
        guard showsAll else { return false }
        guard arrangement.normalized.order == .mine else { return false }
        return Bookcase.sectionTakesDrops(section.id) || shelfShown(in: section) != nil
    }

    var body: some View {
        screenBody
            .usageScreen("Library")
            .popsToRoot(on: .shelf, path: $path)
            // The gear at the top right. On the screen, not the toolbar item: select mode
            // rebuilds the toolbar and would drop the sheet.
            .settingsSheet(isPresented: $showsSettings, api: api)
    }

    @ViewBuilder private var screenBody: some View {
        NavigationStack(path: $path) {
            // Named so a tag link can bring the Library back to its top.
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            modeRow.beforeCrease()
                            // Not while the first load or an empty Library has the page.
                            if mode == .books, !shelf.entries.isEmpty || (!shelf.isLoading && !library.books.isEmpty) {
                                ShelfDropRow(collections: shelf.collections) { shelfRow.beforeCrease() }
                            }
                        }
                        .id(Self.topID)
                        if mode == .discover {
                            DiscoverSection(api: api).id(discoverID).usageScreen("Discover")
                        } else if shelf.entries.isEmpty && shelf.isLoading {
                            // Also with book files on this phone: until the library arrives
                            // the count would read "0 books, 0 read".
                            loadingState
                        } else if shelf.entries.isEmpty && library.books.isEmpty {
                            CloudLibraryCard()
                            emptyState
                        } else {
                            if checkCount > 0 { checkBanner }
                            if isFiltering {
                                FilterNote(text: LibraryOptions.note(query: searchText, filter: filterName, shown: shownCount, total: openCount), clear: clearFilters)
                            } else if let offer = orderOffer, offer.places, shelf.entries.count > 1 {
                                FilterNote(text: offer.why, button: offer.button) { take(offer) }
                            }
                            if let d = selectedShelf?.description, !d.isEmpty {
                                Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                            if isSearching {
                                if sections.isEmpty {
                                    EmptyNote("Nothing \(showsAll ? "in your library" : "on this shelf") matches.",
                                              detail: filterName == nil ? nil : "Try clearing the filter.")
                                    searchEverything
                                }
                            } else if kindFilter != nil && showsAll {
                                if sections.isEmpty { EmptyNote("No \(kindFilter == .comics ? "comics" : "books") here yet.") }
                            } else if !showsAll {
                                if sections.isEmpty, selectedShelf != nil {
                                    EmptyNote("No books on this shelf yet.")
                                }
                            } else {
                                CloudLibraryCard()
                                if !untracked.isEmpty { notTracked }
                            }
                            if showsAll, arrangement.by == .genre, !isFiltering { genreNote }
                            // Laid out up front (exact height) unless the library is very large.
                            BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, library: shelf.entries, localCover: localCover, inApp: isInApp,
                                                 eager: shelf.entries.count <= 200, ownEntry: { $0 },
                                                 // A search shows only part of a section, so its order can't be saved from there.
                                                 // A search shows only part of a section, so nothing is arranged or stacked there.
                                                 dropOnBook: isFiltering ? nil : bookDrop(onto:in:_:intent:),
                                                 takesBookDrops: { showsAll && Bookcase.sectionTakesDrops($0.id) || rearranges($0) || orderOffer != nil },
                                                 canStack: { showsAll && Bookcase.sectionTakesDrops($0.id) },
                                                 placesBooks: rearranges,
                                                 stackLayout: stackLayout,
                                                 label: { loanShelf?.labels[$0.id] },
                                                 dropOnStack: stacking ? addToStack(_:_:) : nil,
                                                 selection: selecting == nil ? nil : Binding(get: { selecting ?? [] }, set: { selecting = $0 }),
                                                 sectionDrops: loanShelf == nil,
                                                 // One shelf has its name above, over its menu.
                                                 titled: selectedShelf == nil,
                                                 folded: foldedSections,
                                                 shelfLook: ShelfLook(stored: shelfLookStored),
                                                 // Keepsakes stand in the whole Library, not in a search or one shelf.
                                                 keepsakes: showsAll && !isFiltering,
                                                 keepsakeActions: KeepsakeActions(api: api) { update in
                                                     shelfLookStored = update(ShelfLook(stored: shelfLookStored)).stored
                                                 } said: { note in
                                                     bookActions.show(note)
                                                 })
                            if let open = selectedShelf, !isFiltering, selecting == nil {
                                Button("Add books") { addingTo = open }
                                    .buttonStyle(.pillSecondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                    .toTopOnTabTap()
                }
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: topJump) { reader.scrollTo(Self.topID, anchor: .top) }
            }
            .overlay(alignment: .bottom) {
                if let picked = selecting {
                    SelectionBar(selected: shelf.entries.filter { picked.contains($0.id) }) { selecting = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .settles(on: selecting == nil)
            .currentReadsBackdrop()
            .navigationTitle(mode == .discover ? "Library" : selecting.map { $0.isEmpty ? "Select books" : "\($0.count) selected" } ?? "Library")
            .wideTitleInline()
            .floatingNavigationBar()
            .toolbar { toolbar }
            .onChange(of: mode) { _, new in
                if new == .discover { closeSearch() }
            }
            .refreshable {
                if mode == .discover { discoverID = UUID() } else { await shelf.refresh() }
            }
            .task {
                await shelf.load()
                await loadCheckCount()
            }
            // Your shelf style and keepsakes: again each time the Library comes back, so a
            // change made in Customize your page shows without a relaunch.
            .task {
                if let look = try? await api.myShelfLook() { shelfLookStored = look.stored }
            }
            .onChange(of: mode) { selecting = nil }
            // Spines view: the website's colors for your covers (new books get theirs on the way).
            .task(id: layout == .spines ? shelf.version : -1) {
                guard layout == .spines, !shelf.entries.isEmpty else { return }
                await SpineColors.shared.load(api: api, user: nil)
            }
            .task(id: arrangement.by == .series ? shelf.version : -1) {
                guard arrangement.by == .series, !shelf.entries.isEmpty else { return }
                if let gaps = try? await api.seriesGaps(for: shelf.entries) { seriesGaps = gaps }
            }
            // Once the shelf has loaded, and again when Genre is picked.
            .task(id: arrangement.by != .genre ? -1 : shelf.entries.isEmpty ? 0 : 1) {
                guard arrangement.by == .genre else { return }
                await findGenres()
            }
            .onChange(of: links.pending, initial: true) {
                switch links.pending {
                case .discover:
                    mode = .discover
                    links.pending = nil
                case .importBooks, .importFile:
                    let route = links.pending
                    links.pending = nil
                    Task {
                        // A sheet that was just closed (What's new, Account) has to finish
                        // sliding away before another can open.
                        try? await Task.sleep(for: .milliseconds(450))
                        if route == .importFile { showsImporter = true } else { importingBooks = true }
                    }
                case .libraryTag(let tag):
                    // Your whole Library, narrowed to the tag: back from any pushed book or one shelf.
                    links.pending = nil
                    path = NavigationPath()
                    mode = .books
                    selected = nil
                    openLoan = nil
                    tagFilter = tag
                    topJump += 1
                case .lendingShelf:
                    links.pending = nil
                    path = NavigationPath()
                    mode = .books
                    clearFilters()
                    selected = nil
                    openLoan = .lending
                    topJump += 1
                default:
                    break
                }
            }
            .navigationDestination(for: ShelfEntry.self) { entry in
                BookDetailView(api: api, entryId: entry.id).growsFromCover(of: entry.bookId)
            }
            .navigationDestination(for: PhoneBooksRoute.self) { _ in PhoneBooksView(api: api) }
            .navigationDestination(for: StackRoute.self) { route in
                StackView(api: api, stackId: route.id, layout: layout, localCover: localCover, inApp: isInApp)
            }
            .navigationDestination(for: SeriesStackRoute.self) { route in
                SeriesStackView(api: api, seriesKey: route.key, kind: kindFilter, layout: layout, localCover: localCover, inApp: isInApp)
            }
            .socialDestinations(api: api)
            .notificationsDestination(path: $path)
            .overlay { if isImporting { ProgressView("Adding book…").padding().floatingBar(in: .rect(cornerRadius: 12)) } }
        }
        // On the whole stack, not the page in it: iOS says nothing when a book leaves the page for
        // the title bar, so a page's own watcher would never hear of a book let go there.
        .watchesBookDrags(bookActions)
        .bookActions(bookActions)
        .sheet(isPresented: $importingBooks, onDismiss: { Task { await loadCheckCount() } }) {
            ImportBooksView(api: api) { await shelf.refresh() }
        }
        .sheet(isPresented: $showsPlaces) {
            PlacesSheet()
        }
        .sheet(isPresented: $newShelf) {
            ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                let id = try await api.createCollection(name: name)
                await shelf.reloadCollections()
                openLoan = nil
                selected = id
            }
        }
        .sheet(item: $addingTo) { AddToShelfSheet(api: api, collection: $0) }
        .sheet(isPresented: $showsOptions, onDismiss: finishOptions) {
            LibraryOptionsSheet(
                filter: LibraryFilterOptions(status: $statusFilter, kind: kindBinding, tag: tagBinding, tags: shelf.tags.all),
                view: LibraryViewOptions(layout: $layout,
                                         arrangement: showsAll ? $arrangement : nil,
                                         sort: selectedShelf == nil ? nil : $shelfSort, ownOrder: true,
                                         shelfStyle: Binding(get: { ShelfLook(stored: shelfLookStored).shelf }, set: { pickShelfStyle($0) }),
                                         shelfStyleError: shelfStyleError,
                                         bookcaseLook: { afterOptions = .bookcaseLook },
                                         selectBooks: shelf.entries.isEmpty || selecting != nil ? nil : { afterOptions = .select })
            )
        }
        .sheet(isPresented: $showsBookcaseLook) {
            // Saving writes the look this Library keeps on the phone (shelf.look), so it shows at once.
            CustomizePageSheet(api: api, startStep: .shelfLook)
        }
        .sheet(isPresented: $arrangingShelves) {
            ArrangeShelvesSheet(collections: shelf.collections) { ids in
                try await api.reorderCollections(ids)
                shelf.setCollectionOrder(ids)
            }
        }
        .sheet(item: $editingShelf) { c in
            ShelfNameSheet(
                title: "Rename shelf",
                initialName: c.name,
                initialDescription: c.description ?? "",
                showsDescription: true,
                existing: shelf.collections.filter { $0.id != c.id }.map(\.name)
            ) { name, description in
                try await api.updateCollection(c.id, name: name, description: description)
                await shelf.reloadCollections()
            }
        }
        // Several at once: the MP3 parts of one audiobook (a single tap still picks one file).
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: BookImporter.contentTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { importBooks(urls) }
        }
        .onChange(of: IncomingFiles.shared.waiting.isEmpty, initial: true) { _, none in
            if !none { addIncoming() }
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await shelf.refresh() } }
        }
        .sheet(item: $linkingBook) { book in
            LinkBookSheet(book: book, api: api, library: library)
        }
        .removesPhoneBook($removingBook, from: library)
        .alert("Couldn't add that book", isPresented: .constant(importError != nil)) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .errorAlert($error)
    }

    // MARK: Pieces

    /// While the first load is on its way: a quiet spinner instead of "0 books, 0 read".
    private var loadingState: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Loading your library…").font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityElement(children: .combine)
    }

    // The Library's two rows, the same on every size: which list and +, then the open shelf's
    // name (the way to the others), search and the options. On the Duo the toolbar's buttons
    // stack in the side column above the tab rail, so Library's own sit on the page and never
    // move there and back.

    /// My books or Discover, and + for new ones.
    private var modeRow: some View {
        HStack(spacing: 12) {
            Picker("Library", selection: $mode) {
                ForEach(LibraryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 480)
            .layoutPriority(1)
            Spacer(minLength: 0)
            addMenu
        }
    }

    private var addMenu: some View {
        Menu {
            if mode == .books, let open = selectedShelf {
                Button("Add books to “\(open.name)”", systemImage: "plus") { addingTo = open }
            } else {
                Button("Add a book", systemImage: "plus") { links.go(.findBook) }
            }
            Divider()
            Button("Import a book, comic or audiobook", systemImage: "doc.badge.plus") { showsImporter = true }
            Button(PlacesView.title, systemImage: "externaldrive") { showsPlaces = true }
        } label: {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(.pagePrimaryInk)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.pagePrimary))
                .contentShape(Circle())
        }
        .accessibilityLabel("Add")
        .disabled(isImporting || selecting != nil)
        .opacity(selecting == nil ? 1 : 0.4)
    }

    /// The open shelf's name, search and options. Search opens in the name's place, so the row
    /// stays one row.
    private var shelfRow: some View {
        HStack(spacing: 8) {
            if showsSearch {
                searchBox(prompt: (selectedShelf?.name ?? loanShelf?.name).map { "Search \($0)" } ?? "Search your books")
                Button(action: closeSearch) {
                    Image(systemName: "xmark").modifier(RoundToolLook())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
            } else {
                ShelfNameMenu(total: shelf.entries.count, collections: shelf.collections, present: Set(shelf.entries.map(\.id)),
                              selected: $selected, loans: shelf.loanShelves, openLoan: $openLoan,
                              actions: .init(new: { newShelf = true }, reorder: { arrangingShelves = true },
                                             rename: { editingShelf = $0 }, delete: { confirmDelete = true }),
                              openPage: { shelfPage = ShelfRoute(id: $0.id) })
                    .opensPage($shelfPage)
                    // On the name, so the question points at the shelf it's about.
                    .confirmationDialog("Delete “\(selectedShelf?.name ?? "")”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete shelf", role: .destructive) { deleteSelected() }
                    } message: {
                        Text("Its books stay in your library.")
                    }
                Spacer(minLength: 4)
                Button {
                    showsSearch = true
                } label: {
                    Image(systemName: "magnifyingglass").modifier(RoundToolLook())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search your books")
            }
            OptionsButton(filter: filterName,
                          value: loanShelf != nil ? layout.label : selectedShelf == nil ? "\(layout.label), grouped by \(arrangement.summary.lowercased())" : "\(layout.label), \(shelfSort.label.lowercased())") {
                searchFocused = false
                showsOptions = true
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filterName: String? { LibraryOptions.filterName(status: statusFilter, kind: kindFilter, tag: activeTag) }
    /// How many books the open shelf (or the whole Library) holds, and how many of them show.
    private var openCount: Int {
        guard let ids = selectedShelf.map({ Set($0.entryIds) }) ?? loanShelf?.entryIds else { return shelf.entries.count }
        return shelf.entries.filter { ids.contains($0.id) }.count
    }
    private var shownCount: Int { showsAll ? visibleEntries.count : sections.reduce(0) { $0 + $1.entries.count } }

    private func closeSearch() {
        searchText = ""
        searchFocused = false
        showsSearch = false
    }

    private func clearFilters() {
        closeSearch()
        statusFilter = nil
        kindFilter = nil
        tagFilter = nil
    }

    private func searchBox(prompt: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint).accessibilityHidden(true)
            TextField(prompt, text: $searchText)
                .focused($searchFocused)
                .onAppear { searchFocused = true }
                .autocorrectionDisabled()
                .submitLabel(.search)
                // The keyboard's Search key goes to Search when none of your books match.
                .onSubmit { if isSearching && sections.isEmpty { openSearch() } }
                .accessibilityLabel("Search your books by title, author or series")
            if !searchText.isEmpty {
                Button {
                    KeyboardDismissal.keepOpen()
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.inkFaint)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.ink)
        .padding(.leading, 13)
        .padding(.trailing, searchText.isEmpty ? 13 : 4)
        .frame(minHeight: 44)
        .background(Capsule().fill(Theme.surface))
        .overlay(Capsule().stroke(Theme.fieldEdge))
        .onCard()
        .contentShape(Capsule())
        .onTapGesture { searchFocused = true }
    }

    /// A shelf style from the options: your books stand on it at once, and go back to the last one
    /// that was saved if this one can't be. One save at a time, so quick taps end on the last.
    private func pickShelfStyle(_ style: ShelfLook.Style) {
        let before = ShelfLook(stored: shelfLookStored).shelf
        guard style != before else { return }
        shelfStyleError = nil
        Haptics.select()
        showShelfStyle(style)
        let earlier = shelfStyleSave
        shelfStyleSave = Task {
            let saved = await earlier?.value ?? before
            // Another one was picked while this waited.
            guard ShelfLook(stored: shelfLookStored).shelf == style else { return saved }
            do {
                try await api.setShelfStyle(style)
                return style
            } catch {
                if ShelfLook(stored: shelfLookStored).shelf == style {
                    showShelfStyle(saved)
                    shelfStyleError = "Couldn't change your shelves. Try again."
                }
                return saved
            }
        }
    }

    private func showShelfStyle(_ style: ShelfLook.Style) {
        var look = ShelfLook(stored: shelfLookStored)
        look.shelf = style
        Motion.run { shelfLookStored = look.stored }
    }

    /// The options have slid away: open what they were closed for.
    private func finishOptions() {
        defer { afterOptions = nil }
        shelfStyleError = nil
        switch afterOptions {
        case .bookcaseLook: showsBookcaseLook = true
        case .select: selecting = []
        case nil: break
        }
    }

    /// Files on this phone not linked to a book in the library: one tap to track them.
    private var untracked: [LocalBook] { library.sortedBooks.filter { !$0.isLinked } }

    private var notTracked: some View {
        VStack(alignment: .leading, spacing: 12) {
            // "See all" shares the heading's line only, so the note below gets the full width.
            VStack(alignment: .leading, spacing: 2) {
                SectionHeaderRow {
                    Text("Not tracked yet").font(Theme.display(22)).foregroundStyle(Theme.ink)
                } trailing: {
                    NavigationLink("See all", value: PhoneBooksRoute())
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                Text("EPUBs, comics and audiobooks \(BookPlaces.shared.keepsBooksElsewhere ? "of yours" : "on this \(DeviceName.casual)"). Track one to log progress and share it with friends.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            PageRow {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(untracked.prefix(12)) { book in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { openBook = book } label: {
                                BookCoverView(title: book.title, author: book.authors.first, image: library.coverImage(for: book), width: 84)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(book.title), open in the \(book.isAudio ? "player" : "reader")")
                            Button("Track") { linkingBook = book }
                                .buttonStyle(.smallPill)
                                .accessibilityLabel("Track \(book.title)")
                        }
                        .contextMenu { PhoneBookMenu(book: book, linkingBook: $linkingBook, removing: $removingBook) }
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
            // Same words and first two buttons as the website's empty Library (src/app/(app)/shelf/page.tsx);
            // the files line and the rest are the iPhone's own reader and player.
            Text("Add what you're reading now, or bring in your history from Goodreads, StoryGraph, Hardcover or Audible. Kindle, library and paper books all count too; you log progress by hand. DRM-free EPUBs, comics (CBZ, CBR, PDF) and audiobooks (M4B, MP3) can be read or played right here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Add a book") { links.go(.findBook) }
                .buttonStyle(.pill)
            Button("Import your books") { importingBooks = true }
                .buttonStyle(.pillSecondary)
            Button("Import a book, comic or audiobook") { showsImporter = true }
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
            // Only the bell and the gear, on every size: Library's own buttons sit on the page.
            TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                           settings: { showsSettings = true })
        }
    }

    /// Under "Nothing in your library matches.": the same words in the Search tab.
    @ViewBuilder private var searchEverything: some View {
        let words = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !Bookcase.searchKey(words).isEmpty {
            Button("Search everything for “\(words)”") { openSearch() }
                .buttonStyle(.pillSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    /// What was typed, in the Search tab (books, authors, people…).
    private func openSearch() {
        let words = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Bookcase.searchKey(words).isEmpty else { return }
        searchFocused = false
        links.go(.search(words))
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

    /// Over the books while the Library is arranged by genre: the lookup in progress, or how
    /// to shelve a book that still has no genre.
    @ViewBuilder
    private var genreNote: some View {
        if let left = findingGenres {
            HStack(spacing: 8) {
                ProgressView()
                Text("Finding genres for \(left == 1 ? "1 book" : "\(left) books")… Shelves fill in as they’re found.")
            }
            .font(.footnote).foregroundStyle(Theme.inkMuted)
        } else if sections.contains(where: { $0.id == Bookcase.noGenreId }) {
            Text("To shelve a book yourself, open it and choose Genre in its ⋯ menu.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }

    /// Arranged by genre: has the website look up the books the catalog was never asked
    /// about, a few at a time, reloading the shelf as answers arrive.
    private func findGenres() async {
        let waiting = shelf.entries.filter { $0.book.needsGenreLookup }.count
        guard waiting > 0 else { return }
        findingGenres = waiting
        defer { findingGenres = nil }
        for _ in 0 ..< 60 {
            guard let result = try? await api.fillLibraryGenres(), !Task.isCancelled else { break }
            if result.checked > 0 { await shelf.refresh() }
            findingGenres = result.remaining
            // A call that checks nothing means the catalog can't be reached right now.
            if result.remaining == 0 || result.checked == 0 { break }
        }
    }

    private func loadCheckCount() async {
        if let overview = try? await api.importsOverview() { checkCount = overview.checks.count }
    }

    // MARK: Actions

    /// Your own stacks show on your whole Library's status sections, not on a shelf or in a search.
    private var stacking: Bool { showsAll && !isFiltering }
    /// Stack series also works on only your books or only your comics; a search shows every match.
    private var stackingSeries: Bool { showsAll && arrangement.stackSeries && !isSearching }

    private var stackLayout: [String: Bookcase.SectionLayout<ShelfEntry>]? {
        guard stacking || stackingSeries else { return nil }
        return Bookcase.libraryLayout(sections, stackOf: stacking ? shelf.stackOf : [:], names: shelf.stackNames,
                                      stackOrder: shelf.stackOrder, libraryOrder: shelf.libraryOrder, stackSeries: stackingSeries)
    }

    /// A book dropped on another. On your Library: on the center of the cover of a book with
    /// the same status (a Read book of any year), the two are stacked; otherwise, from another
    /// status or year section, it moves there; near an edge, in your own order, it goes before
    /// or after that book. On a custom shelf in My order, before or after. In any other order
    /// it goes back, and a note says why.
    private func bookDrop(onto target: ShelfEntry, in section: Bookcase.Section<ShelfEntry>, _ urls: [URL], intent: BookDropIntent) {
        guard let moved = bookActions.entry(dropped: urls), moved.id != target.id else {
            bookActions.endDrag()
            return
        }
        if selectedShelf == nil {
            let status = Bookcase.sectionTakesDrops(section.id)
            if status, intent == .stack, moved.status == target.status {
                bookActions.endDrag()
                Task { await bookActions.stack([target, moved], into: nil) }
                return
            }
            if status, !section.entries.contains(where: { $0.id == moved.id }) {
                _ = bookActions.drop(urls, onSection: section.id, title: section.title)
                return
            }
        }
        guard rearranges(section) else {
            bookActions.endDrag()
            if let offer = orderOffer { explain(offer, moved, onto: target, after: intent == .after, in: section) }
            return
        }
        reorder(moved, onto: target, after: intent == .after, in: section)
    }

    /// A book that went back because the books aren't in your order: says so, and one tap changes
    /// to an order where it can stay, with the book where it was dropped.
    private func explain(_ offer: OrderOffer, _ moved: ShelfEntry, onto target: ShelfEntry, after: Bool, in section: Bookcase.Section<ShelfEntry>) {
        let shelfThen = selected
        ShelfUndo.shared.show("\(offer.why), so it went back.", button: offer.button) {
            take(offer)
            // Only on the shelves it was dropped on: another may have been opened meanwhile, or a filter.
            guard offer.places, selected == shelfThen, !isFiltering else { return }
            var home: Bookcase.Section<ShelfEntry>? = section
            if let new = offer.arrangement { home = librarySections(new).first { $0.id == section.id } }
            guard let home, rearranges(home) else { return }
            // Saved before the note's own reload, which would bring the old order back.
            await reorder(moved, onto: target, after: after, in: home)?.value
            if error == nil { ShelfUndo.shared.show("Now in My order", undo: nil) }
        }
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

    /// My order: the moved book goes just before or after the target in the section (or shelf),
    /// at once. Answers with the save.
    @discardableResult
    private func reorder(_ moved: ShelfEntry, onto target: ShelfEntry, after: Bool, in section: Bookcase.Section<ShelfEntry>) -> Task<Void, Never>? {
        let collection = selectedShelf ?? shelfShown(in: section)
        let current = collection?.entryIds ?? section.entries.map(\.id)
        bookActions.endDrag()
        guard current.contains(moved.id) else { return nil }
        let ids = Self.moving(moved.id, onto: target.id, after: after, in: current)
        if let c = collection {
            Motion.run { shelf.setOrder(of: c.id, entryIds: ids) }
            Haptics.success()
            return Task {
                await perform($error) { try await api.reorderCollectionBooks(c.id, entryIds: ids) }
                if error != nil { await shelf.reloadCollections() }
            }
        } else if section.id == "finished" {
            // The one Read shelf of "Group by Status" keeps its own order, apart from the year shelves'.
            Motion.run { shelf.setReadOrder(ids) }
            Haptics.success()
            return Task {
                await perform($error) { try await api.reorderReadShelf(entryIds: ids) }
                if error != nil { await shelf.refresh() }
            }
        } else {
            Motion.run { shelf.setLibraryOrder(ids) }
            Haptics.success()
            return Task {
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
        !library.files(for: entry.id).isEmpty
    }

    private func localCover(_ entry: ShelfEntry) -> UIImage? {
        // Cover art the reader chose wins over the downloaded book's own cover.
        library.entryCover(for: entry)
    }

    private func deleteSelected() {
        guard let id = selected else { return }
        Task {
            await perform($error) { try await api.deleteCollection(id) }
            selected = nil
            await shelf.reloadCollections()
        }
    }

    /// Files opened from another app, once they have all been handed over and a reader that
    /// was open over the Library has slid away.
    private func addIncoming() {
        guard !isImporting else { return }
        isImporting = true
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            await add(IncomingFiles.shared.take())
            isImporting = false
            // One that arrived in the meantime.
            if !IncomingFiles.shared.waiting.isEmpty { addIncoming() }
        }
    }

    /// Imports what was picked.
    private func importBooks(_ urls: [URL]) {
        isImporting = true
        Task {
            await add(urls)
            isImporting = false
            if !IncomingFiles.shared.waiting.isEmpty { addIncoming() }
        }
    }

    /// Adds files to this phone. One that is surely a book you already track goes straight to
    /// it, and its page opens. One it doesn't know offers to be tracked; several wait together
    /// under "Not tracked yet", where each has its Track button.
    private func add(_ urls: [URL]) async {
        var unmatched: [LocalBook] = []
        var matched: (file: LocalBook, entry: ShelfEntry)?
        var known: LocalBook?
        for sources in BookImporter.books(in: urls) {
            do {
                let file: LocalBook
                switch try await BookImporter.importBook(from: sources, into: library) {
                case .added(let new):
                    file = new
                case .alreadyInLibrary(let old):
                    file = old
                    known = old
                }
                guard !file.isLinked else { continue }
                if let entry = await track(file) {
                    matched = (file, entry)
                } else if known?.id != file.id {
                    unmatched.append(file)
                }
            } catch {
                importError = ErrorText.reason(error)
            }
        }
        if unmatched.count > 1 {
            showNotTracked(unmatched.count)
        } else if let one = unmatched.first {
            linkingBook = one
        } else if let matched {
            show(matched.entry, for: matched.file)
        } else if let known {
            openBook = known
        }
    }

    /// Ties a file to the book in your library it surely is (FileMatch), if there is one.
    private func track(_ file: LocalBook) async -> ShelfEntry? {
        // A book added a moment ago, or on the website, counts too.
        await shelf.load()
        guard let entry = FileMatch.entry(for: file, in: shelf.entries, taken: library.taken(like: file)) else { return nil }
        library.link(file.id, to: entry, api: api)
        return entry
    }

    /// Several files that are no book you track yet: the top of the Library, where they all wait.
    private func showNotTracked(_ count: Int) {
        Haptics.success()
        selecting = nil
        mode = .books
        path = NavigationPath()
        clearFilters()
        selected = nil
        openLoan = nil
        topJump += 1
        bookActions.show("\(count) files added. Tap Track on each one to log it.")
    }

    /// The page of the book a file was just added to, ready to start.
    private func show(_ entry: ShelfEntry, for file: LocalBook) {
        Haptics.success()
        selecting = nil
        mode = .books
        path = NavigationPath()
        path.append(entry)
        bookActions.show("Added your \(file.isAudio ? "audiobook" : "ebook") to “\(entry.book.title)”.")
    }
}
