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

    /// How your whole Library is arranged on this phone: Arrange by, Stack series and the order
    /// inside each shelf. It starts from the sort this phone used before Arrange by.
    @AppStorage("library.arrange") private var arrangement: LibraryArrangement = .migrated()
    @AppStorage("shelf.layout") private var layout: BookcaseLayout = .covers
    /// Custom shelves have their own sort, Custom order by default (drag covers to arrange).
    @AppStorage("shelf.collectionSort") private var shelfSort: BookcaseSort = .custom
    /// Library sections folded shut on this phone (a JSON list of section ids).
    @AppStorage("library.collapsed") private var collapsedSections = "[]"
    /// Your shelf style and keepsakes as last loaded ("oak|plant,cat"), so the boards are
    /// there from the first frame. Chosen in Customize your page.
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    /// The Library's pushed screens, so a second tap on its rail tab can go back to the top.
    @State private var path = NavigationPath()
    @State private var arrangingShelves = false
    /// Customize your page, open at Bookcase look (from the options menu).
    @State private var showsBookcaseLook = false
    /// Select mode: books picked to move, shelve or remove together.
    @State private var selecting: Set<UUID>?
    @State private var selected: UUID?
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
    /// The gear at the top right: Settings, as from the You tab.
    @State private var showsSettings = false
    @Environment(\.usesSideColumn) private var usesSideColumn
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
    /// Only the books that carry one of your tags (nil = any).
    @State private var tagFilter: String?
    /// Goes up by one each time a tag link asks for the top of the Library.
    @State private var topJump = 0
    private static let topID = "library-top"
    @State private var showsSearch = false
    @State private var discoverID = UUID()
    /// Books of your series that you don't have yet, for "+ Add" slots when arranging by series.
    @State private var seriesGaps: [String: [MissingSeriesBook]] = [:]
    /// Arranged by genre: how many books are still being looked up (nil = not looking).
    @State private var findingGenres: Int?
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
        if let c = selectedShelf {
            let byId = Dictionary(uniqueKeysWithValues: visibleEntries.map { ($0.id, $0) })
            let entries = Bookcase.sort(c.entryIds.compactMap { byId[$0] }, by: shelfSort)
            return entries.isEmpty ? [] : [Bookcase.Section(id: c.id.uuidString, title: c.name, entries: entries)]
        }
        // "+ Add" slots for missing series books would be noise in search results.
        return Bookcase.arrangedSections(visibleEntries, arrangement, missing: isFiltering ? [:] : seriesGaps, libraryOrder: shelf.libraryOrder,
                                         readOrder: shelf.readOrder,
                                         shelves: shelf.collections.map { (id: $0.id, name: $0.name, entryIds: $0.entryIds) })
    }

    /// The custom shelf a "My shelves" section shows.
    private func shelfShown(in section: Bookcase.Section<ShelfEntry>) -> ShelfCollection? {
        guard selectedShelf == nil, arrangement.by == .shelves else { return nil }
        return shelf.collections.first { Bookcase.shelfSectionId($0.id) == section.id }
    }

    /// Whether dragging rearranges the books of a section: a custom shelf in Custom order, or
    /// your Library in your own order (its status and year sections, or a shelf's section).
    private func rearranges(_ section: Bookcase.Section<ShelfEntry>) -> Bool {
        if selectedShelf != nil { return shelfSort == .custom }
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
                        Picker("Library", selection: $mode) {
                            ForEach(LibraryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 480)
                        .beforeCrease()
                        .id(Self.topID)
                        if mode == .discover {
                            DiscoverSection(api: api).id(discoverID).usageScreen("Discover")
                        } else if shelf.entries.isEmpty && shelf.isLoading {
                            // Also with book files on this phone: until the library arrives
                            // the count would read "0 books, 0 read".
                            loadingState
                        } else if shelf.entries.isEmpty && library.books.isEmpty {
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
                                allLabel: kindFilter == .comics ? "All comics" : "All books",
                                bleed: 20
                            )
                            // The row bleeds 20pt past its frame, so it then ends at the crease.
                            .beforeCrease(margin: 20)
                            if isFiltering { filterNote }
                            if isSearching {
                                if sections.isEmpty {
                                    EmptyNote("Nothing in your library matches.", detail: activeTag == nil ? "Try fewer words, or another status." : "Try fewer words, another status or another tag.")
                                    searchEverything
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
                            if selectedShelf == nil, arrangement.by == .genre, !isFiltering { genreNote }
                            // Laid out up front (exact height) unless the library is very large.
                            BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, localCover: localCover, inApp: isInApp,
                                                 eager: shelf.entries.count <= 200, ownEntry: { $0 },
                                                 // A search shows only part of a section, so its order can't be saved from there.
                                                 // A search shows only part of a section, so nothing is arranged or stacked there.
                                                 dropOnBook: isFiltering ? nil : bookDrop(onto:in:_:intent:),
                                                 takesBookDrops: { selectedShelf == nil && Bookcase.sectionTakesDrops($0.id) || rearranges($0) },
                                                 canStack: { selectedShelf == nil && Bookcase.sectionTakesDrops($0.id) },
                                                 stackLayout: stackLayout,
                                                 dropOnStack: stacking ? addToStack(_:_:) : nil,
                                                 selection: selecting == nil ? nil : Binding(get: { selecting ?? [] }, set: { selecting = $0 }),
                                                 sectionDrops: true,
                                                 folded: foldedSections,
                                                 shelfLook: ShelfLook(stored: shelfLookStored),
                                                 // Keepsakes stand in the whole Library, not in a search or one shelf.
                                                 keepsakes: selectedShelf == nil && !isFiltering,
                                                 keepsakeActions: KeepsakeActions(api: api) { update in
                                                     shelfLookStored = update(ShelfLook(stored: shelfLookStored)).stored
                                                 })
                        }
                    }
                    // The filter box above ends where the books do, not at the Duo's side column.
                    .navigationBarFollowsColumn()
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
                .onChange(of: topJump) { reader.scrollTo(Self.topID, anchor: .top) }
            }
            .watchesBookDrags(bookActions)
            .overlay(alignment: .bottom) {
                if let picked = selecting {
                    SelectionBar(selected: shelf.entries.filter { picked.contains($0.id) }) { selecting = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: selecting == nil)
            .ambientBackground()
            .navigationTitle(mode == .discover ? "Library" : selecting.map { $0.isEmpty ? "Select books" : "\($0.count) selected" } ?? selectedShelf?.name ?? "Library")
            .wideTitleInline()
            .floatingNavigationBar()
            .toolbar { toolbar }
            // Filters your own books, so only on My books: Discover has none to filter, and
            // typing there did nothing (Sean, 2026-12-19). Searching for books is the Search tab.
            .modifier(LibraryFilterBox(enabled: mode == .books, text: $searchText, isPresented: $showsSearch))
            // The keyboard's Search key goes to Search when none of your books match.
            .onSubmit(of: .search) {
                if isSearching && sections.isEmpty { openSearch() }
            }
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
                case .importBooks, .importFile, .folders:
                    let route = links.pending
                    links.pending = nil
                    Task {
                        // A sheet that was just closed (What's new, Account) has to finish
                        // sliding away before another can open.
                        try? await Task.sleep(for: .milliseconds(450))
                        switch route {
                        case .importFile: showsImporter = true
                        case .folders: showsFolders = true
                        default: importingBooks = true
                        }
                    }
                case .libraryTag(let tag):
                    // Your whole Library, narrowed to the tag: back from any pushed book or one shelf.
                    links.pending = nil
                    path = NavigationPath()
                    mode = .books
                    selected = nil
                    tagFilter = tag
                    topJump += 1
                default:
                    break
                }
            }
            .navigationDestination(for: ShelfEntry.self) { entry in BookDetailView(api: api, entryId: entry.id) }
            .navigationDestination(for: PhoneBooksRoute.self) { _ in PhoneBooksView(api: api) }
            .navigationDestination(for: StackRoute.self) { route in
                StackView(api: api, stackId: route.id, layout: layout, localCover: localCover, inApp: isInApp)
            }
            .navigationDestination(for: SeriesStackRoute.self) { route in
                SeriesStackView(api: api, seriesKey: route.key, kind: kindFilter, layout: layout, localCover: localCover, inApp: isInApp)
            }
            .socialDestinations(api: api)
            .notificationsDestination(path: $path)
            .overlay { if isImporting { ProgressView("Adding book…").padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
        }
        .bookActions(bookActions)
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
        // Several at once: the MP3 parts of one audiobook (a single tap still picks one file).
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: BookImporter.contentTypes, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { importBooks(urls) }
        }
        .onChange(of: incomingFile, initial: true) { _, url in
            if let url {
                incomingFile = nil
                importBooks([url])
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

    /// While the first load is on its way: a quiet spinner instead of "0 books, 0 read".
    private var loadingState: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Loading your library…").font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        let read = shelf.finished.count
        return HStack(alignment: .center, spacing: 10) {
            Text("\(Bookcase.countLabel(shelf.entries.count)), \(read) read")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
            Spacer()
            // On the Duo the toolbar's buttons stack in the side column above the tab rail and
            // Search; Library's own two sit here instead, so the column never runs into the rail.
            let onPage = LibraryToolbarPlan.pageItems(booksMode: mode == .books, column: usesSideColumn)
            if selecting == nil {
                if onPage.contains(.options) { optionsMenu(iconPill: true) }
                if onPage.contains(.add) { addMenu(iconPill: true) }
            }
            if let username = shelf.username {
                ShareLink(item: AppConfig.webURL.appending(path: "people/\(username)")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.smallPill)
                .accessibilityLabel("Share my profile")
            }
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
                Text("EPUBs, comics and audiobooks on this \(DeviceName.casual). Track one to log progress and share it with friends.")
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
            // Same words and first two buttons as the website's empty Library (src/app/(app)/shelf/page.tsx);
            // the files line and the rest are the iPhone's own reader and player.
            Text("Add what you're reading now, or bring in your history from Goodreads, StoryGraph, Hardcover or Audible. Kindle, library and paper books all count too; you log progress by hand. DRM-free EPUBs, comics (CBZ, CBR, PDF) and audiobooks (M4B, MP3) can be read or played right here.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkMuted)
            Button("Add a book") { links.pending = .findBook }
                .buttonStyle(.pill)
            Button("Import your books") { importingBooks = true }
                .buttonStyle(.pillSecondary)
            Button("Import a book, comic or audiobook") { showsImporter = true }
                .buttonStyle(.pillSecondary)
            if usesSideColumn {
                // On the Duo the + menu sits in the count row, which an empty Library hasn't got.
                Button("Read from a folder") { showsFolders = true }
                    .buttonStyle(.pillSecondary)
            }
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
        // In the Duo's side column only the bell and the gear: options and + sit in the
        // count row on the page there (see `header`).
        let plan = LibraryToolbarPlan.toolbarItems(booksMode: mode == .books, column: usesSideColumn)
        TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                       settings: { showsSettings = true }) {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if plan.contains(.options) {
                    optionsMenu(iconPill: false).columnToolbarMeasured("options")
                }
                if plan.contains(.add) {
                    addMenu(iconPill: false).columnToolbarMeasured("add")
                }
            }
        }
    }

    /// Arrange, filter and view: the whole Library's menu, or a shelf's.
    @ViewBuilder private func optionsMenu(iconPill: Bool) -> some View {
        if selectedShelf != nil {
            BookcaseOptionsMenu(
                sort: $shelfSort, layout: $layout, allowsCustom: true, status: $statusFilter, kind: kindBinding,
                tag: tagBinding, tags: shelf.tags.all,
                shelfActions: shelfActions, iconPill: iconPill
            )
        } else {
            LibraryOptionsMenu(arrangement: $arrangement, layout: $layout, status: $statusFilter, kind: kindBinding,
                               tag: tagBinding, tags: shelf.tags.all,
                               shelfActions: shelfActions, iconPill: iconPill,
                               bookcaseLook: { showsBookcaseLook = true })
        }
    }

    /// The options menu's Shelves section, the one place to arrange shelves or edit or
    /// delete the selected one.
    private var shelfActions: ShelfMenuActions {
        let plan = LibraryToolbarPlan.shelfActions(shelfSelected: selectedShelf != nil, shelfCount: shelf.collections.count)
        let c = selectedShelf
        return ShelfMenuActions(
            edit: plan.contains(.edit) ? { editingShelf = c } : nil,
            arrange: plan.contains(.arrange) ? { arrangingShelves = true } : nil,
            delete: plan.contains(.delete) ? { confirmDelete = true } : nil
        )
    }

    private func addMenu(iconPill: Bool) -> some View {
        Menu {
            Button("Import a book, comic or audiobook", systemImage: "doc.badge.plus") { showsImporter = true }
            Button("Read from a folder", systemImage: "folder") { showsFolders = true }
            Divider()
            if !shelf.entries.isEmpty {
                Button("Select books", systemImage: "checkmark.circle") { selecting = [] }
            }
            Button("New shelf", systemImage: "rectangle.stack.badge.plus") { newShelf = true }
        } label: {
            if iconPill {
                Image(systemName: "plus").modifier(SmallPillLook())
            } else {
                Image(systemName: "plus").foregroundStyle(Theme.ink).toolbarGlyph()
            }
        }
        .accessibilityLabel("Add")
        .disabled(isImporting)
    }

    /// What the search or status filter left, with a way back to everything.
    private var filterNote: some View {
        HStack(spacing: 10) {
            let count = sections.reduce(0) { $0 + $1.entries.count }
            let ofKind = Bookcase.filter(shelf.entries, kind: kindFilter)
            // Inside one shelf, "3 of 6" counts against that shelf, not the whole Library.
            let onShelf = selectedShelf.map { Set($0.entryIds) }
            let total = onShelf.map { ids in ofKind.filter { ids.contains($0.id) }.count } ?? ofKind.count
            let counted = Bookcase.countLabel(count, kind: kindFilter) + (isSearching ? " of \(total)" : "")
            Text([statusFilter.flatMap { Bookcase.statusTitles[$0] }, activeTag.map { "Tagged \($0)" }, counted]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
            Spacer()
            Button("Clear") {
                searchText = ""
                statusFilter = nil
                kindFilter = nil
                tagFilter = nil
                showsSearch = false
            }
            .buttonStyle(.smallPill)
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
        showsSearch = false
        links.pending = .search(words)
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

    /// Under the chips while the Library is arranged by genre: the lookup in progress, or how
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
    private var stacking: Bool { selectedShelf == nil && !isFiltering }
    /// Stack series also works on only your books or only your comics; a search shows every match.
    private var stackingSeries: Bool { selectedShelf == nil && arrangement.stackSeries && !isSearching }

    private var stackLayout: [String: Bookcase.SectionLayout<ShelfEntry>]? {
        guard stacking || stackingSeries else { return nil }
        return Bookcase.libraryLayout(sections, stackOf: stacking ? shelf.stackOf : [:], names: shelf.stackNames,
                                      stackOrder: shelf.stackOrder, libraryOrder: shelf.libraryOrder, stackSeries: stackingSeries)
    }

    /// A book dropped on another. On your Library: on the center of the cover of a book with
    /// the same status (a Read book of any year), the two are stacked; otherwise, from another
    /// status or year section, it moves there; near an edge, in your own order, it goes before
    /// or after that book. On a custom shelf in Custom order, before or after.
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
            guard rearranges(section) else {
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
        let collection = selectedShelf ?? shelfShown(in: section)
        let current = collection?.entryIds ?? section.entries.map(\.id)
        bookActions.endDrag()
        guard current.contains(moved.id) else { return }
        let ids = Self.moving(moved.id, onto: target.id, after: after, in: current)
        if let c = collection {
            withAnimation(.snappy) { shelf.setOrder(of: c.id, entryIds: ids) }
            Haptics.success()
            Task {
                await perform($error) { try await api.reorderCollectionBooks(c.id, entryIds: ids) }
                if error != nil { await shelf.reloadCollections() }
            }
        } else if section.id == "finished" {
            // The one Read shelf of "Arrange by Status" keeps its own order, apart from the year shelves'.
            withAnimation(.snappy) { shelf.setReadOrder(ids) }
            Haptics.success()
            Task {
                await perform($error) { try await api.reorderReadShelf(entryIds: ids) }
                if error != nil { await shelf.refresh() }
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

    /// Imports what was picked or shared. The last new book offers to be tracked; the
    /// others wait under "Not tracked yet".
    private func importBooks(_ urls: [URL]) {
        isImporting = true
        Task {
            defer { isImporting = false }
            for sources in BookImporter.books(in: urls) {
                do {
                    switch try await BookImporter.importBook(from: sources, into: library) {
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
}

/// The Library's filter box, shown only where there's a list of your own books to filter.
private struct LibraryFilterBox: ViewModifier {
    let enabled: Bool
    @Binding var text: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if enabled {
            // A box under the title on every device. Left to iOS, iPad and the upright Duo
            // folded it into a magnifier button, which sat beside the app's own Search button.
            content.searchable(text: $text, isPresented: $isPresented,
                               placement: .navigationBarDrawer(displayMode: .always),
                               prompt: "Title, author or series")
        } else {
            content
        }
    }
}
