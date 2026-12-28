import SwiftUI
import UniformTypeIdentifiers

/// Books as a bookcase: sections of covers standing on shelves, or a list. Used for the
/// reader's own Library tab and for profiles (what friends see). `route` says where a tap goes:
/// `Codable`, or the stack it's pushed on can't be kept for the next launch (LastPlace).
struct BookcaseSectionsView<Item: BookcaseItem, Route: Hashable & Codable>: View {
    let sections: [Bookcase.Section<Item>]
    let layout: BookcaseLayout
    let route: (Item) -> Route
    /// Every book of the library the sections come from, when they show only some of them (one shelf,
    /// a search, a stack): a series' spines match, so they share the genre most of its books have.
    var library: [Item]?
    /// Covers stored on this phone, for EPUBs the reader imported.
    var localCover: (Item) -> UIImage? = { _ in nil }
    /// Books you can read in the app (an EPUB on this phone is linked to them).
    var inApp: (Item) -> Bool = { _ in false }
    /// Lay out every cover up front instead of lazily. Use this when the bookcase sits inside
    /// other content in a ScrollView (a profile): lazy stacks there size themselves from
    /// estimates, and when the real covers are taller the whole page is drawn shifted up
    /// (on the iPhone Duo the profile's photo and name slid under the back button).
    var eager = false
    /// The reader's own shelf entry behind an item (their Library and their own profile): it
    /// can be dragged and swiped. Every book has the long-press menu either way: the full one
    /// when it's in the reader's library, the short one (add, recommend, share) when it isn't.
    var ownEntry: (Item) -> ShelfEntry? = { _ in nil }
    /// A friend's bookcase: the books they want to read can be given to them, from the book menu.
    var giveTo: GiftFriend?
    /// A book dropped on another (your Library): on the middle of the cover it stacks with it
    /// (where stacking applies); near an edge it goes before or after it (My order). From
    /// another section it moves to that section.
    var dropOnBook: ((_ target: Item, _ section: Bookcase.Section<Item>, _ urls: [URL], _ intent: BookDropIntent) -> Void)?
    /// Which sections' books take drops, and where dropping on the middle of a cover stacks.
    var takesBookDrops: (Bookcase.Section<Item>) -> Bool = { _ in true }
    var canStack: (Bookcase.Section<Item>) -> Bool = { _ in false }
    /// Where a book dropped near a cover's edge goes beside it. Elsewhere it goes back, so no bar shows.
    var placesBooks: (Bookcase.Section<Item>) -> Bool = { _ in true }
    /// Your Library: each section's tiles with stacks folded in, by section id (nil: books
    /// only). A stack shows once, in the year of its latest finish; see Bookcase.libraryLayout.
    var stackLayout: [String: Bookcase.SectionLayout<Item>]?
    /// A book's number and year, on its shelf label, in a row, or as a small line under a cover
    /// with no shelf style ("#2 · 2025" inside a stack).
    var note: (Item) -> BookNote = { _ in BookNote() }
    /// What a book's shelf label says instead of your stars or place: who has a copy you lent,
    /// or when one you borrowed goes back. Nil for every other book.
    var label: (Item) -> ShelfLabel? = { _ in nil }
    /// A book dropped on a stack tile: add it.
    var dropOnStack: ((_ stack: UUID, _ urls: [URL]) -> Bool)?
    /// Someone's profile: the page a stack of theirs opens (read-only). Nil in your own
    /// Library, where a stack opens StackView or SeriesStackView by its route.
    var stackDestination: ((Bookcase.StackRef) -> AnyView)?
    /// Select mode: taps pick books (by id) instead of opening them.
    var selection: Binding<Set<UUID>>?
    /// Your own Library: a book dropped on a status or year section moves there.
    var sectionDrops = false
    /// Off where the screen draws the heading itself (one shelf opened in the Library).
    var titled = true
    /// Section ids folded shut on this phone (your Library's, or a profile's). When set, a tap
    /// on a section's title folds it to just its title and count. A folded status or year section still
    /// takes dropped books. Matches the website (SectionFold).
    var folded: Binding<[String]>?
    /// The owner's shelf style and keepsakes: with a style, every row of covers stands on a board.
    var shelfLook = ShelfLook()
    /// The whole bookcase (not a search, or one shelf, stack or series): the keepsakes stand
    /// among the books, where they were put, else one at the end of each section that has any.
    var keepsakes = false
    /// Your own bookcase: a keepsake can be dragged, and holding it opens a menu to move it to
    /// another shelf or put it away (nil: someone else's, where a tap only shows it).
    var keepsakeActions: KeepsakeActions? = nil
    /// The keepsake shown up close (KeepsakeSheet).
    @State private var inspecting: Keepsake?
    /// The keepsake being dragged over this bookcase.
    @State private var carry = KeepsakeCarry()
    @State private var keepsakeError: String?
    /// Bookcase look, opened from a keepsake's menu.
    @State private var customizing = false
    /// iPad (and other regular-width windows): bigger covers, so a wide shelf isn't a row of
    /// thumbnails in one corner.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var spineShelf: CGFloat { Spines.shelfHeight(regular: sizeClass == .regular) }
    private var spineColors = SpineColors.shared

    var body: some View {
        Group {
            if eager {
                VStack(alignment: .leading, spacing: 26) { sectionViews }
            } else {
                LazyVStack(alignment: .leading, spacing: 26) { sectionViews }
            }
        }
        // What's behind each row of books and keepsakes (Bookcase look > Shelf back).
        .shelfBack(shelfLook)
        .sheet(item: $inspecting) { keepsake in
            KeepsakeSheet(keepsake: keepsake, style: shelfLook.shelf)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $customizing) {
            if let api = keepsakeActions?.api { CustomizePageSheet(api: api, startStep: .shelfLook) }
        }
        .errorAlert($keepsakeError)
        #if DEBUG
        // The shelf can take a moment to load, so this looks again when its keepsakes change.
        .task(id: shelfLook.keepsakes) {
            // Showcase harness: `-showcaseKeepsake <name>` opens its sheet.
            guard let k = Showcase.openKeepsake, keepsakes, shelfLook.keepsakes.contains(k) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { inspecting = k }
        }
        #endif
    }

    /// The sections a keepsake can stand in: the ones with books, in order.
    private var keepsakeShelves: [KeepsakeMenu.Shelf] {
        sections.filter { !items($0).isEmpty || !$0.missing.isEmpty }.map { KeepsakeMenu.Shelf(id: $0.id, title: $0.title) }
    }

    /// A keepsake's menu on your own bookcase (not while selecting books).
    private func keepsakeMenu(_ keepsake: Keepsake, in section: Bookcase.Section<Item>) -> KeepsakeMenu? {
        guard let keepsakeActions, selection == nil else { return nil }
        let shelves = keepsakeShelves
        let chosen = shelfLook.spots[keepsake]?.section
        return KeepsakeMenu(standsOn: section.id, chosen: shelves.contains { $0.id == chosen } ? chosen : nil, shelves: shelves) { shelf in
            move(keepsake, to: shelf.map { ShelfLook.Spot(section: $0.id) }, with: keepsakeActions,
                 said: shelf.map { "\(keepsake.name) moved to \($0.title)" } ?? "\(keepsake.name) finds its own shelf now")
        } putAway: {
            putAway(keepsake, with: keepsakeActions)
        } customize: {
            customizing = true
        }
    }

    private var sectionViews: some View {
        let genres = layout == .spines ? SeriesShelf.seriesGenres(library ?? sections.flatMap(\.entries)) : [:]
        return ForEach(sections) { section in
            let isFolded = folded?.wrappedValue.contains(section.id) == true
            VStack(alignment: .leading, spacing: 14) {
                // Over the shelf: the glow and soft shade behind its first row reach up to here.
                if titled { sectionHeader(section, isFolded: isFolded).zIndex(1) }
                if let summary = section.summary {
                    Text(summary).font(.footnote).foregroundStyle(Theme.inkMuted).padding(.top, -8).zIndex(1)
                }
                if isFolded {
                    // Folded: the title and count stand on an empty shelf.
                    Capsule().fill(Theme.line).frame(height: 1).padding(.top, -6)
                } else if items(section).isEmpty && section.missing.isEmpty {
                    // Every book of this section sits in a stack shown in another one.
                    EmptyView()
                } else if layout == .spines && section.id != BookcaseLayout.faceOutSection {
                    // Spines view: every section but Reading now stands spine-out.
                    SpineShelf(shelf: spineShelf, board: shelfLook.shelf.material, pieces: spinePieces(section, genres: genres))
                } else if layout != .list {
                    coverGrid(section, numbered: section.summary != nil)
                        // The shelf the covers stand on: a line, unless each row has its board.
                        .padding(.bottom, 6)
                        .overlay(alignment: .bottom) {
                            if shelfLook.shelf.material == nil { Capsule().fill(Theme.line).frame(height: 1) }
                        }
                } else {
                    VStack(spacing: 0) {
                        let tiles = items(section)
                        ForEach(tiles) { tile in
                            switch tile {
                            case .book(let item):
                                bookLink(item, in: section, swipe: ownEntry(item)) { BookcaseRow(item: item, image: localCover(item), inApp: inApp(item), caption: label(item)?.words ?? note(item).text) }
                            case .stack(let ref, let name, let entries):
                                stackLink(ref, name: name, entries: entries) { StackRow(name: name, entries: entries, image: localCover) }
                            }
                            if tile.id != tiles.last?.id || !section.missing.isEmpty { RowDivider() }
                        }
                        ForEach(section.missing) { book in
                            HStack(spacing: 0) {
                                NavigationLink(value: BookRoute(bookId: book.id)) {
                                    Text("\(book.position.map { "#\(seriesNumber($0)) " } ?? "")\(book.title)")
                                        .font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(2)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                AddMissingBook(book: book) {
                                    Text("+ Add").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .padding(.leading, 12)
                                }
                            }
                            .missingBookMenu(book, enabled: selection == nil)
                            if book.id != section.missing.last?.id { RowDivider() }
                        }
                    }
                    .glassPanel(padding: 14)
                }
                if !isFolded, let elsewhere = stackLayout?[section.id]?.elsewhere, !elsewhere.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(elsewhere) { stack in
                            stackNavigation(stack.ref) {
                                Label(Bookcase.elsewhereLabel(stack, alone: items(section).isEmpty,
                                                              homeTitle: sections.first { $0.id == stack.home }?.title,
                                                              own: stackDestination == nil),
                                      systemImage: "square.stack")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.inkMuted)
                                    .multilineTextAlignment(.leading)
                                    .contentShape(Rectangle())
                            }
                            .disabled(selection != nil)
                        }
                    }
                }
            }
            .modifier(SectionDropTarget(id: section.id, title: section.title, enabled: sectionDrops && selection == nil,
                                        keepsakes: keepsakeTarget(section, standingTiles(section), folded: isFolded)))
        }
    }

    /// A section's title and count; with `folded` set, a button that folds or unfolds it.
    @ViewBuilder
    private func sectionHeader(_ section: Bookcase.Section<Item>, isFolded: Bool) -> some View {
        let row = SectionHeaderRow {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(section.title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                if folded != nil {
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .rotationEffect(.degrees(isFolded ? -90 : 0))
                        .accessibilityHidden(true)
                }
            }
        } trailing: {
            if section.summary == nil {
                Text(section.count ?? Bookcase.countLabel(section.entries.count)).font(.footnote).foregroundStyle(Theme.inkFaint)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
        }
        if let folded {
            Button {
                Haptics.select()
                Motion.run {
                    folded.wrappedValue = Bookcase.toggleCollapsed(folded.wrappedValue, section.id, collapsed: !isFolded)
                }
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
            .accessibilityHint(isFolded ? "Shows this section's books" : "Hides this section's books")
        } else {
            row
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// A book that opens its page, with the long-press book menu. In your own Library and on
    /// your own profile it can also be dragged, and (My order) takes drops. While selecting, a
    /// tap picks it instead.
    /// `swipe`: the reader's own entry on a list row, for the sideways swipe. It goes on before
    /// the hold menu, so the menu wraps the row and its buttons as one (see Home's `alsoReading`).
    @ViewBuilder
    private func bookLink<Content: View>(_ item: Item, in section: Bookcase.Section<Item>, keepsakes: KeepsakeTarget? = nil, swipe: ShelfEntry? = nil, @ViewBuilder label: () -> Content) -> some View {
        if let selection {
            pickable([item.id], in: selection, label: label)
        } else {
            NavigationLink(value: route(item)) { label() }
                .zoomsFromCover(of: item.bookcaseBookId)
                .bookSwipeActions(ifOwn: swipe)
                .bookMenu(bookId: item.bookcaseBookId, title: item.bookcaseTitle, author: item.bookcaseAuthors.first,
                          coverURL: item.bookcaseCoverURL, image: localCover(item), known: ownEntry(item),
                          giveTo: GiftFriend.canGive(status: item.status, isComic: item.bookcaseIsComic) ? giveTo : nil)
                .bookDrag(ifOwn: ownEntry(item), image: localCover(item))
                .modifier(BookDropTarget(enabled: dropOnBook != nil && takesBookDrops(section), canStack: canStack(section), places: placesBooks(section),
                                         vertical: layout == .list, tile: Self.tile(.book(item)), keepsakes: keepsakes) { urls, intent in
                    dropOnBook?(item, section, urls, intent)
                })
        }
    }

    /// While selecting: a tap picks these books, or drops them when all of them are picked. One
    /// book, or every book of a stack.
    private func pickable<Content: View>(_ ids: [UUID], in selection: Binding<Set<UUID>>, @ViewBuilder label: () -> Content) -> some View {
        let on = selection.wrappedValue.isSuperset(of: ids)
        return Button {
            if on { selection.wrappedValue.subtract(ids) } else { selection.wrappedValue.formUnion(ids) }
            Haptics.select()
        } label: {
            label()
                .opacity(on ? 1 : 0.6)
                .overlay(alignment: .topTrailing) { SelectionMark(on: on).padding(6) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func items(_ section: Bookcase.Section<Item>) -> [Bookcase.SectionItem<Item>] {
        stackLayout?[section.id]?.items ?? section.entries.map { .book($0) }
    }

    /// One tile of a section as it is drawn.
    private enum Standing: Identifiable {
        case item(Bookcase.SectionItem<Item>)
        case missing(MissingSeriesBook)
        /// `last`: it stands after the section's last book.
        case keepsake(Keepsake, last: Bool)

        var id: String {
            switch self {
            case .item(let item): item.id
            case .missing(let book): "missing-\(book.id)"
            case .keepsake(let keepsake, _): "keepsake-\(keepsake.rawValue)"
            }
        }

        var tile: ShelfLook.Tile {
            switch self {
            case .item(let item): BookcaseSectionsView.tile(item)
            case .missing(let book): .book("\(book.id)".lowercased())
            case .keepsake(let keepsake, _): .keepsake(keepsake)
            }
        }
    }

    private static func tile(_ item: Bookcase.SectionItem<Item>) -> ShelfLook.Tile { .book(bookIds(item).first ?? "") }

    /// The ids of the books in a tile: one, or every book of a stack.
    private static func bookIds(_ item: Bookcase.SectionItem<Item>) -> [String] {
        switch item {
        case .book(let book): [book.id.uuidString.lowercased()]
        case .stack(_, _, let entries): entries.map { $0.id.uuidString.lowercased() }
        }
    }

    /// Everything standing in a section, in order: its books, stacks and empty series slots,
    /// with the keepsakes among them (see `ShelfLook.gaps`).
    private func standingTiles(_ section: Bookcase.Section<Item>) -> [Standing] {
        let books = items(section).map { (ids: Self.bookIds($0), tile: Standing.item($0)) }
            + section.missing.map { (ids: ["\($0.id)".lowercased()], tile: Standing.missing($0)) }
        let keepsakes = standingKeepsakes(inSectionId: section.id)
        guard !keepsakes.isEmpty else { return books.map(\.tile) }
        let gaps = ShelfLook.gaps(section: section.id, tiles: books.map(\.ids), standing: keepsakes, spots: shelfLook.spots)
        return gaps.enumerated().flatMap { i, gap in
            gap.map { Standing.keepsake($0, last: i == books.count) } + (i < books.count ? [books[i].tile] : [])
        }
    }

    /// Lets the drop areas of a shelf take a keepsake; nil where they can't be moved.
    private func keepsakeTarget(_ section: Bookcase.Section<Item>, _ tiles: [Standing], folded: Bool = false) -> KeepsakeTarget? {
        guard let keepsakeActions, keepsakes, selection == nil, !tiles.isEmpty, !shelfLook.keepsakes.isEmpty, layout != .list else { return nil }
        let spines = layout == .spines && section.id != BookcaseLayout.faceOutSection
        return KeepsakeTarget(section: section.id, tiles: tiles.map(\.tile), gap: spines ? 2 : 14, folded: folded, look: shelfLook, carry: carry) { keepsake, spot in
            move(keepsake, to: spot, with: keepsakeActions)
        }
    }

    /// A keepsake let go somewhere, or sent to a shelf from its menu (nil: Automatic): it stands
    /// there at once, and goes back if that can't be saved.
    private func move(_ keepsake: Keepsake, to spot: ShelfLook.Spot?, with actions: KeepsakeActions, said note: String? = nil) {
        let before = shelfLook.spots[keepsake]
        Motion.run { actions.changed { $0.moving(keepsake, to: spot) } }
        Haptics.success()
        Task {
            do {
                try await actions.api.moveKeepsake(keepsake, to: spot)
                if let note { actions.said(note) }
            } catch {
                Motion.run { actions.changed { $0.moving(keepsake, to: before) } }
                keepsakeError = "Couldn't move the \(keepsake.name.lowercased()). Try again."
            }
        }
    }

    /// Off the shelf at once, and back in its place if that can't be saved.
    private func putAway(_ keepsake: Keepsake, with actions: KeepsakeActions) {
        let place = shelfLook.keepsakes.firstIndex(of: keepsake) ?? 0
        Motion.run {
            actions.changed { look in
                var next = look
                next.keepsakes.removeAll { $0 == keepsake }
                return next
            }
        }
        Haptics.success()
        Task {
            do {
                try await actions.api.setKeepsake(keepsake, on: false)
                actions.said("\(keepsake.name) put away")
            } catch {
                Motion.run {
                    actions.changed { look in
                        guard !look.keepsakes.contains(keepsake) else { return look }
                        var next = look
                        next.keepsakes.insert(keepsake, at: min(place, next.keepsakes.count))
                        return next
                    }
                }
                if case SocialError.message(let text) = error { keepsakeError = text }
                else { keepsakeError = "Couldn't put the \(keepsake.name.lowercased()) away. Try again." }
            }
        }
    }

    /// Picked up from here, on your own bookcase (not while selecting books).
    private var keepsakeSource: KeepsakeCarry? { keepsakeActions != nil && selection == nil ? carry : nil }

    private func standingKeepsakes(inSectionId id: String) -> [Keepsake] {
        guard keepsakes, !shelfLook.keepsakes.isEmpty else { return [] }
        let standing = sections.filter { !items($0).isEmpty || !$0.missing.isEmpty }.map(\.id)
        guard let at = standing.firstIndex(of: id) else { return [] }
        return ShelfLook.spots(sections: standing, keepsakes: shelfLook.keepsakes, chosen: shelfLook.spots)[at]
    }

    /// A stack tile: opens the stack, or while selecting picks every book in it. One of your own
    /// stacks takes a book with the same status dropped on it; a series stack fills itself.
    @ViewBuilder
    private func stackLink<Content: View>(_ ref: Bookcase.StackRef, name: String, entries: [Item], tile: ShelfLook.Tile? = nil, keepsakes: KeepsakeTarget? = nil, @ViewBuilder label: () -> Content) -> some View {
        if let selection {
            pickable(entries.map(\.id), in: selection, label: label)
        } else if case .own(let id) = ref {
            stackNavigation(ref, label: label)
                // Your own stack in your Library (not one on someone's profile): hold it to rename or unstack.
                .stackMenu(stackDestination == nil ? BookActions.StackTarget(id: id, name: name, count: entries.count) : nil)
                .modifier(StackDropTarget(enabled: dropOnStack != nil, tile: tile, keepsakes: keepsakes) { urls in dropOnStack?(id, urls) ?? false })
        } else {
            stackNavigation(ref, label: label)
                .modifier(StackDropTarget(enabled: false, tile: tile, keepsakes: keepsakes) { _ in false })
        }
    }

    /// Opens one of your stacks (StackView), or a series stacked by itself (SeriesStackView).
    @ViewBuilder
    private func stackNavigation<Content: View>(_ ref: Bookcase.StackRef, @ViewBuilder label: () -> Content) -> some View {
        if let stackDestination {
            NavigationLink { stackDestination(ref) } label: { label() }.buttonStyle(.plain)
        } else {
            switch ref {
            case .own(let id):
                NavigationLink(value: StackRoute(id: id)) { label() }.buttonStyle(.plain)
            case .series(let key):
                NavigationLink(value: SeriesStackRoute(key: key)) { label() }.buttonStyle(.plain)
            }
        }
    }

    /// A section's books as spines, with its stacks, empty series slots and keepsakes.
    /// - Parameter genres: each series' genre, by its key.
    private func spinePieces(_ section: Bookcase.Section<Item>, genres: [String: String]) -> [SpinePiece] {
        let shelf = spineShelf
        func layoutOf(_ item: Item) -> Spines.Layout {
            let series = SeriesShelf.placement(item.bookcaseSeries)?.key
            return Spines.layout(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, pages: Spines.pages(item.bookcasePages, nil),
                                 genre: series.flatMap { genres[$0] } ?? item.bookcaseGenre, series: series)
        }
        let standing = standingTiles(section)
        let target = keepsakeTarget(section, standing)
        return standing.map { piece in
            switch piece {
            case .item(.book(let item)):
                let layout = layoutOf(item)
                let number = section.summary != nil ? SeriesShelf.placement(item.bookcaseSeries)?.position : nil
                let label = [
                    "\(number.map { "#\(seriesNumber($0)) " } ?? "")\(item.bookcaseTitle)\(item.bookcaseAuthors.first.map { " by \($0)" } ?? "")",
                    self.label(item)?.words,
                    item.rating.map { "rated \(Double($0) / 2) of 5" },
                ].compactMap { $0 }.joined(separator: ", ")
                return SpinePiece(id: item.id.uuidString, width: shelf * layout.width, height: shelf * layout.height, content: AnyView(
                    bookLink(item, in: section, keepsakes: target) {
                        SpineView(layout: layout, palette: spineColors.palette(for: item), shelf: shelf)
                            .coverZoomSource()
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(label)
                    }
                ))
            case .item(.stack(let ref, let name, let entries)):
                let shown = Array(entries.prefix(12))
                let layouts = shown.map(layoutOf)
                let width = layouts.reduce(0) { $0 + shelf * $1.width } + CGFloat(max(0, shown.count - 1))
                return SpinePiece(id: "stack-\(piece.id)", width: width, height: shelf * (layouts.map(\.height).max() ?? 0), content: AnyView(
                    stackLink(ref, name: name, entries: entries, tile: piece.tile, keepsakes: target) {
                        HStack(alignment: .bottom, spacing: 1) {
                            ForEach(shown.indices, id: \.self) { i in
                                SpineView(layout: layouts[i], palette: spineColors.palette(for: shown[i]), shelf: shelf)
                            }
                        }
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(name), stack of \(Bookcase.countLabel(entries.count))")
                    }
                ))
            case .missing(let book):
                let layout = Spines.layout(title: book.title, author: nil, pages: Spines.defaultPages, genre: nil, series: section.seriesKey)
                return SpinePiece(id: piece.id, width: shelf * max(layout.width, 0.16), height: shelf * layout.height, content: AnyView(
                    NavigationLink(value: BookRoute(bookId: book.id)) {
                        MissingSpineView(title: book.title, layout: layout, shelf: shelf)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(book.position.map { "#\(seriesNumber($0)) " } ?? "")\(book.title), not in your library")
                            .accessibilityHint("Opens the book to add it")
                    }
                    .buttonStyle(.plain)
                    .missingBookMenu(book, enabled: selection == nil)
                    .keepsakeFrame(piece.tile, on: target)
                ))
            case .keepsake(let keepsake, let last):
                // Between two books a keepsake has a width of its own. After the last one it squeezes
                // into what's left of the row (down to 15% of the shelf's height, drawn smaller), so it
                // rarely drops onto a board of its own. Same rule as `.spine-keepsake` on the web.
                return SpinePiece(id: piece.id, width: shelf * (last ? 0.15 : 0.4), height: 0, content: AnyView(
                    KeepsakeView(keepsake: keepsake, decorative: true)
                        .frame(minWidth: shelf * (last ? 0.15 : 0.4), maxWidth: shelf * (last ? 0.5 : 0.4))
                        .frame(height: shelf * 0.75)
                        .shelfShade()
                        .frame(height: shelf, alignment: .bottom)
                        .contentShape(ReachRight())
                        .keepsakeTap(keepsake, onTap: selection == nil ? { inspecting = keepsake } : nil)
                        .keepsakeMenu(keepsake, keepsakeMenu(keepsake, in: section))
                        .keepsakeDrag(keepsake, carry: keepsakeSource)
                        .keepsakeFrame(piece.tile, on: target)
                ))
            }
        }
    }

    @ViewBuilder
    private func coverGrid(_ section: Bookcase.Section<Item>, numbered: Bool = false) -> some View {
        let material = shelfLook.shelf.material
        let standing = standingTiles(section)
        let target = keepsakeTarget(section, standing)
        // The keepsakes after the last book: they may fill rows of their own.
        let last = standing.compactMap { tile -> Keepsake? in if case .keepsake(let k, last: true) = tile { k } else { nil } }
        let tiles = ForEach(Array(standing.enumerated()), id: \.element.id) { index, tile in
            switch tile {
            case .item(.book(let item)):
                bookLink(item, in: section, keepsakes: target) {
                    CoverTile(item: item, image: localCover(item), inApp: inApp(item),
                              note: numbered ? BookNote(number: SeriesShelf.placement(item.bookcaseSeries)?.position) : note(item), loan: label(item))
                }
                .shelfTile(glow: item.status == "reading" ? item.coverPicture(localCover(item)) : nil)
            case .item(.stack(let ref, let name, let entries)):
                stackLink(ref, name: name, entries: entries, tile: tile.tile, keepsakes: target) { StackTile(name: name, entries: entries, image: localCover) }
                    .shelfTile(shade: Bookcase.stackOutline)
            case .missing(let book):
                MissingSeriesTile(book: book)
                    .missingBookMenu(book, enabled: selection == nil)
                    .shelfTile()
                    .keepsakeFrame(tile.tile, on: target)
            case .keepsake(let keepsake, _):
                KeepsakeTile(keepsake: keepsake, index: index, firstKeepsake: standing.count - last.count, all: last, plain: material == nil,
                             onTap: selection == nil ? { inspecting = keepsake } : nil)
                    .keepsakeMenu(keepsake, keepsakeMenu(keepsake, in: section))
                    .keepsakeDrag(keepsake, carry: keepsakeSource)
                    .keepsakeFrame(tile.tile, on: target)
            }
        }
        let size = CoverSize(sizeClass)
        CoverGrid(minimum: size.minimum, maximum: size.maximum, eager: eager, shelf: shelfLook.shelf, edge: shelfLook.edge) { tiles }
    }
}

/// How wide a cover stands on a shelf: bigger on iPad (and other regular-width windows).
struct CoverSize {
    let minimum: CGFloat
    let maximum: CGFloat

    init(_ sizeClass: UserInterfaceSizeClass?) {
        minimum = sizeClass == .regular ? 124 : 92
        maximum = sizeClass == .regular ? 180 : 150
    }
}

/// A grid of covers, as many columns as fit (like `GridItem(.adaptive)`). `eager` lays it
/// out up front (`CoverGridLayout`) instead of lazily. On a Duo half open like a book the
/// columns split either side of the crease, with the crease as the gutter between them.
struct CoverGrid<Tiles: View>: View {
    let minimum: CGFloat
    let maximum: CGFloat
    var eager = false
    /// Shelf look: with a style, a board under every row (the tiles say where they stand with
    /// `shelfTile`), with their labels set into it or a thin edge (`shelfFace`).
    var shelf: ShelfLook.Style = .plain
    var edge: ShelfLook.Edge = .labels
    @ViewBuilder var tiles: Tiles
    @Environment(\.foldPosture) private var posture
    /// Shelf back: behind every row that has a board.
    @Environment(\.shelfBackPaint) private var shelfBack
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var frame: CGRect = .zero

    var body: some View {
        let face = ShelfFace(style: shelf, edge: edge, typeSize: typeSize)
        let back = face == nil ? nil : shelfBack
        let rowSpacing = face?.rowSpacing(back: back) ?? 22
        let crease = CreaseGridColumns(posture, in: frame, minimum: minimum, maximum: maximum, spacing: 14)
        // How many columns there are, for tiles that need to know their row (0 before the first measure).
        let columns = crease?.xs.count ?? (frame.width > 0 ? Self.columns(width: frame.width, minimum: minimum, spacing: 14) : 0)
        Group {
            if eager {
                CoverGridLayout(minimum: minimum, maximum: maximum, spacing: 14, rowSpacing: rowSpacing, crease: crease) { tiles }
            } else if let crease {
                LazyVGrid(columns: crease.gridItems, alignment: .leading, spacing: rowSpacing) { tiles }
                    .frame(width: crease.totalWidth, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: 14, alignment: .top)], alignment: .leading, spacing: rowSpacing) { tiles }
            }
        }
        .environment(\.coverGridColumns, columns)
        .environment(\.shelfFace, face)
        .frame(maxWidth: .infinity, alignment: .leading)
        .backgroundPreferenceValue(ShelfTileKey.self) { standing in
            ShelfBoards(material: face == nil ? nil : shelf.material, height: face?.height ?? 0, edge: edge, tiles: standing, back: back)
        }
        // Room above the first row for its back.
        .padding(.top, back?.rise ?? 0)
        .onGeometryChange(for: CGRect.self, of: { CreaseGutter.across($0.frame(in: .global)) }) { frame = $0 }
    }

    /// As many columns of at least `minimum` as fit in `width` (what `GridItem(.adaptive)` and `CoverGridLayout` do).
    static func columns(width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }
}

/// Cover grid columns either side of the crease: the same column width on both sides, the
/// left ones ending before the crease and the right ones starting after it (`CreaseGutter`).
struct CreaseGridColumns: Equatable {
    let columnWidth: CGFloat
    /// Each column's leading x, from the grid's leading edge.
    let xs: [CGFloat]
    let spacing: CGFloat

    init?(_ posture: FoldPosture, in frame: CGRect, minimum: CGFloat, maximum: CGFloat, spacing: CGFloat) {
        guard let gutter = CreaseGutter(posture, in: frame, minimumColumn: minimum) else { return nil }
        let left = gutter.leadingWidth
        let rightStart = left + gutter.spacing
        let right = frame.width - rightStart
        func count(_ w: CGFloat) -> Int { max(1, Int((w + spacing) / (minimum + spacing))) }
        let nLeft = count(left), nRight = count(right)
        let width = min(maximum,
                        (left - spacing * CGFloat(nLeft - 1)) / CGFloat(nLeft),
                        (right - spacing * CGFloat(nRight - 1)) / CGFloat(nRight))
        columnWidth = width
        self.spacing = spacing
        xs = (0..<nLeft).map { CGFloat($0) * (width + spacing) }
            + (0..<nRight).map { rightStart + CGFloat($0) * (width + spacing) }
    }

    var totalWidth: CGFloat { (xs.last ?? 0) + columnWidth }

    /// Fixed columns for a `LazyVGrid`, with the wide gap after the last left-hand column.
    var gridItems: [GridItem] {
        xs.indices.map { i in
            let next = i + 1 < xs.count ? xs[i + 1] - xs[i] - columnWidth : 0
            return GridItem(.fixed(columnWidth), spacing: next, alignment: .top)
        }
    }
}

private struct SelectionMark: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().fill(on ? Theme.primary : Color.black.opacity(0.35))
            Circle().strokeBorder(.white.opacity(on ? 0 : 0.85), lineWidth: 1.5)
            if on { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.primaryInk) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// Opens one stack of your Library (StackView).
struct StackRoute: Hashable, Codable { let id: UUID }

/// Opens one series of your Library on its own, from its automatic stack (SeriesStackView).
struct SeriesStackRoute: Hashable, Codable { let key: String }

/// Where a book dropped on another goes: stacked with it, or just before or after it.
enum BookDropIntent: Equatable { case stack, before, after }

extension BookDropIntent {
    /// Only the direct center of a cover stacks (where stacking applies): the middle 30% across
    /// and middle half down. Anywhere else places the book before or after it, by side, so
    /// rearranging has wide margins. Rows in a list split top and bottom, stacking in the
    /// middle third. `x` and `y` are fractions of the target's size. Mirrors dropIntent in
    /// src/domain/bookcase.ts.
    static func at(x: CGFloat, y: CGFloat, vertical: Bool, canStack: Bool) -> BookDropIntent {
        if vertical {
            if canStack && y > 1 / 3 && y < 2 / 3 { return .stack }
            return y < 0.5 ? .before : .after
        }
        if canStack && x > 0.35 && x < 0.65 && y > 0.25 && y < 0.75 { return .stack }
        return x < 0.5 ? .before : .after
    }
}

/// A cover (or row) that takes another book dropped on it. While a book hovers, it shows
/// what letting go will do: a bar on the side it will go (rearrange), or an outline around
/// the cover with it lifted (stack, on the middle of the cover).
private struct BookDropTarget: ViewModifier {
    let enabled: Bool
    let canStack: Bool
    let places: Bool
    /// List rows: top half before, bottom half after (and the middle stacks).
    let vertical: Bool
    /// Your own bookcase: a keepsake can be let go beside it (KeepsakeDrag.swift).
    let tile: ShelfLook.Tile
    var keepsakes: KeepsakeTarget? = nil
    let drop: ([URL], BookDropIntent) -> Void
    @Environment(BookActions.self) private var actions: BookActions?
    @State private var size: CGSize = .zero
    @State private var intent: BookDropIntent?

    func body(content: Content) -> some View {
        if enabled {
            content
                .keepsakeFrame(tile, on: keepsakes)
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onAppear { size = g.size }
                            .onChange(of: g.size) { _, new in size = new }
                    }
                }
                .overlay(alignment: vertical ? .top : .leading) {
                    if intent == .before { bar.offset(x: vertical ? 0 : -9, y: vertical ? -2 : 0) }
                }
                .overlay(alignment: vertical ? .bottom : .trailing) {
                    if intent == .after { bar.offset(x: vertical ? 0 : 9, y: vertical ? 2 : 0) }
                }
                .overlay {
                    if intent == .stack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 3)
                            .padding(-4)
                            .transition(.opacity)
                    }
                }
                .scaleEffect(intent == .stack ? 1.08 : 1)
                .animation(.snappy(duration: 0.18), value: intent)
                .onDrop(of: [.url] + (keepsakes != nil ? [.auroraKeepsake] : []), delegate: BookDropDelegate(
                    tile: tile, width: size.width, keepsakes: keepsakes, actions: actions,
                    intentAt: { point in
                        guard size.width > 0, size.height > 0 else { return .after }
                        return .at(x: point.x / size.width, y: point.y / size.height, vertical: vertical, canStack: canStack)
                    },
                    show: { over in
                        let new = places || over == .stack ? over : nil
                        if new != intent, new != nil { Haptics.select() }
                        intent = new
                    },
                    drop: drop
                ))
        } else {
            content.keepsakeFrame(tile, on: keepsakes)
        }
    }

    private var bar: some View {
        Capsule().fill(Theme.accent)
            .frame(width: vertical ? nil : 4, height: vertical ? 3 : nil)
            .padding(vertical ? .horizontal : .vertical, 4)
            .transition(.opacity)
    }
}

private struct BookDropDelegate: DropDelegate {
    let tile: ShelfLook.Tile
    let width: CGFloat
    let keepsakes: KeepsakeTarget?
    let actions: BookActions?
    let intentAt: (CGPoint) -> BookDropIntent
    let show: (BookDropIntent?) -> Void
    let drop: ([URL], BookDropIntent) -> Void

    private func keepsake(_ info: DropInfo) -> KeepsakeTarget? { keepsakes.flatMap { $0.carries(info) ? $0 : nil } }

    func validateDrop(info: DropInfo) -> Bool { keepsake(info) != nil || info.hasItemsConforming(to: [.url]) }
    func dropEntered(info: DropInfo) { hover(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) {
        show(nil)
        keepsakes?.leave(tile)
        actions?.endDragSoon()
    }

    private func hover(_ info: DropInfo) {
        if let keepsakes = keepsake(info) { return keepsakes.hover(info, over: tile, width: width) }
        show(intentAt(info.location))
        actions?.keepDragging(info)
    }

    func performDrop(info: DropInfo) -> Bool {
        if let keepsakes = keepsake(info) { return keepsakes.drop(info, over: tile, width: width) }
        // Decided by where the book is let go, not by any state the exit may have cleared.
        let intent = intentAt(info.location)
        show(nil)
        actions?.endDrag()
        guard let provider = info.itemProviders(for: [.url]).first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in drop([url], intent) }
        }
        return true
    }
}

/// A stack tile that takes a book dropped on it (one of your own stacks), and a keepsake
/// beside it.
private struct StackDropTarget: ViewModifier {
    let enabled: Bool
    let tile: ShelfLook.Tile?
    let keepsakes: KeepsakeTarget?
    let drop: ([URL]) -> Bool
    @Environment(BookActions.self) private var actions: BookActions?
    @State private var targeted = false
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let keepsakes = tile == nil ? nil : self.keepsakes
        if enabled {
            content
                .keepsakeFrame(tile ?? .book(""), on: keepsakes)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
                .scaleEffect(targeted ? 1.08 : 1)
                .animation(.snappy(duration: 0.18), value: targeted)
                .onDrop(of: [.url] + (keepsakes != nil ? [.auroraKeepsake] : []), delegate: BookDropDelegate(
                    tile: tile ?? .book(""), width: width, keepsakes: keepsakes, actions: actions,
                    intentAt: { _ in .stack },
                    show: { intent in
                        let on = intent != nil
                        guard on != targeted else { return }
                        targeted = on
                        if on { Haptics.select() }
                    },
                    drop: { urls, _ in _ = drop(urls) }
                ))
        } else {
            content.keepsakeFrame(tile ?? .book(""), on: keepsakes)
        }
    }
}

/// A stack in the Library: its first covers fanned out, its name and how many books.
private struct StackTile<Item: BookcaseItem>: View {
    let name: String
    let entries: [Item]
    let image: (Item) -> UIImage?
    @Environment(\.shelfFace) private var face

    var body: some View {
        VStack(alignment: .leading, spacing: face?.edge == .labels ? 0 : 8) {
            ZStack {
                let shown = Array(entries.prefix(3))
                ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { i, item in
                    // The front cover stands on the shelf; the ones behind it peek out to the
                    // right, leaning on their bottom-right corner (Bookcase.stackFan), so on a
                    // board none of them floats above it. Same as the website.
                    let fan = Bookcase.stackFan(back: i)
                    BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image(item), url: item.bookcaseCoverURL, lit: true)
                        .scaleEffect(fan.scale, anchor: .bottomLeading)
                        // The scaled cover's bottom-right corner, in the tile's own frame.
                        .rotationEffect(.degrees(fan.tilt), anchor: UnitPoint(x: fan.scale, y: 1))
                        .visualEffect { content, proxy in content.offset(x: proxy.size.width * fan.shift) }
                }
            }
            .stands(on: face, mirroring: entries.first.map { $0.coverPicture(image($0)) })
            // Read over more than one year: "2024–26".
            let years = Bookcase.stackYears(entries)
            if let face, face.edge == .labels {
                ShelfEdgeLabel(label: .stack(name, count: entries.count, years: years), face: face)
                    .mirrors(entries.first.map { $0.coverPicture(image($0)) }, in: face)
            } else if face?.edge == .names {
                ThinName(title: name, count: entries.count)
            } else if face != nil {
                // Thin, with ratings: their average, so its row says one kind of thing.
                if let rating = ShelfLabel.stackRating(entries.map(\.rating)) { Stars(rating: rating, size: 10) }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(entries.count)").font(.caption2).foregroundStyle(Theme.inkFaint)
                }
                if let years {
                    Text(years).font(.caption2).foregroundStyle(Theme.inkFaint).padding(.top, -5)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stack \(name), \(Bookcase.countLabel(entries.count))" + (Bookcase.stackYears(entries).map { ", read \($0)" } ?? ""))
        .accessibilityAddTraits(.isButton)
    }
}

private struct StackRow<Item: BookcaseItem>: View {
    let name: String
    let entries: [Item]
    let image: (Item) -> UIImage?

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .leading) {
                ForEach(Array(entries.prefix(3).enumerated().reversed()), id: \.element.id) { i, item in
                    BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image(item), url: item.bookcaseCoverURL, width: 40)
                        .rotationEffect(.degrees(Double(i - 1) * 4))
                        .offset(x: CGFloat(i) * 6)
                }
            }
            .frame(width: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                Text("Stack of \(Bookcase.countLabel(entries.count))" + (Bookcase.stackYears(entries).map { ", read \($0)" } ?? ""))
                    .font(.caption).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Same columns as `GridItem(.adaptive(minimum:maximum:))`, but laid out up front with exact
/// sizes, so a page that holds it knows its real height.
struct CoverGridLayout: Layout {
    let minimum: CGFloat
    let maximum: CGFloat
    let spacing: CGFloat
    let rowSpacing: CGFloat
    /// Half open like a book: the columns either side of the crease (see `CoverGrid`).
    var crease: CreaseGridColumns? = nil
    /// Four or eight to a row (see `eight`), instead of as many as fit. Not a closure: as the
    /// last property, one would swallow the `{ tiles }` after `CoverGridLayout(…)`.
    var fourOrEight = false

    /// Up to eight covers on someone's page: four to a row, or all eight on a wide screen, as on
    /// the website, so a row is never left with one or two.
    static var eight: CoverGridLayout {
        CoverGridLayout(minimum: 0, maximum: .infinity, spacing: 12, rowSpacing: 14, fourOrEight: true)
    }

    private func columns(for width: CGFloat) -> (count: Int, width: CGFloat) {
        if let crease { return (crease.xs.count, crease.columnWidth) }
        let count = fourOrEight ? (width >= 600 ? 8 : 4) : max(1, Int((width + spacing) / (minimum + spacing)))
        let w = min(maximum, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        return (count, w)
    }

    private func rows(_ subviews: Subviews, columnWidth: CGFloat, count: Int) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: count).map { start in
            subviews[start..<min(start + count, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (minimum * 3 + spacing * 2)
        let (count, columnWidth) = columns(for: width)
        let heights = rows(subviews, columnWidth: columnWidth, count: count)
        let height = heights.reduce(0, +) + rowSpacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (count, columnWidth) = columns(for: bounds.width)
        let heights = rows(subviews, columnWidth: columnWidth, count: count)
        var y = bounds.minY
        for (row, rowHeight) in heights.enumerated() {
            for column in 0..<count {
                let index = row * count + column
                guard index < subviews.count else { break }
                let x = bounds.minX + (crease?.xs[column] ?? CGFloat(column) * (columnWidth + spacing))
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: columnWidth, height: nil))
            }
            y += rowHeight + rowSpacing
        }
    }
}

private extension BookcaseItem {
    /// Its cover, to draw again as a reflection or a glow; `image` is the one on this device.
    func coverPicture(_ image: UIImage?) -> CoverPicture {
        CoverPicture(title: bookcaseTitle, image: image, url: bookcaseCoverURL)
    }
}

/// A book standing on a shelf: its cover, with a label set into the board under it. `plain` is what
/// goes under the cover instead, on a thin board without names or with no board.
struct LabeledCover<Plain: View>: View {
    let title: String
    let author: String?
    var image: UIImage? = nil
    let url: URL?
    let label: ShelfLabel
    /// It opens in the app.
    var inApp = false
    /// Out with somebody: it stands back a little.
    var faded = false
    /// `plain` matters more than the name, so it shows on a thin board with names too.
    var overName = false
    @ViewBuilder var plain: Plain
    @Environment(\.colorScheme) private var scheme
    @Environment(\.shelfFace) private var face

    var body: some View {
        let picture = CoverPicture(title: title, image: image, url: url)
        VStack(alignment: .leading, spacing: face?.edge == .labels ? 0 : 8) {
            BookCoverView(title: title, author: author, image: image, url: url, lit: true)
                .overlay(alignment: .topTrailing) { if inApp { InAppBadge().padding(5) } }
                .opacity(faded ? Theme.fadedOpacity(scheme) : 1)
                .stands(on: face, mirroring: picture)
            if let face, face.edge == .labels {
                ShelfEdgeLabel(label: label, face: face)
                    .mirrors(picture, in: face)
            } else if face?.edge == .names, !overName {
                ThinName(number: label.number, title: label.title)
            } else {
                plain
            }
        }
        .contentShape(Rectangle())
        // A pointer (iPad trackpad or mouse) lifts the cover it's over.
        .hoverEffect(.lift)
    }
}

/// Who has a lent book, or whose it is, under its cover where there's no label on the shelf's edge.
struct LoanWords: View {
    let label: ShelfLabel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Text(label.words).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .dynamicTypeSize(...ShelfFace.largestType)
    }
}

private struct CoverTile<Item: BookcaseItem>: View {
    let item: Item
    let image: UIImage?
    var inApp = false
    /// Its number in the series, when sorting by series or inside a stack, and there the year it was read.
    var note = BookNote()
    /// A lent or borrowed copy's own label, instead of your stars or place in it.
    var loan: ShelfLabel?

    var body: some View {
        LabeledCover(
            title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image, url: item.bookcaseCoverURL,
            label: loan ?? .book(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, status: item.status,
                                 percent: item.progressPercent, rating: item.rating, note: note),
            inApp: inApp, overName: loan != nil
        ) {
            if let loan {
                LoanWords(label: loan)
            } else {
                if let caption = note.text {
                    Text(caption).font(.caption2).foregroundStyle(Theme.inkFaint).padding(.bottom, -4)
                }
                if item.status == "reading" {
                    AuroraProgressBar(fraction: item.progressPercent / 100, height: 3)
                } else if let rating = item.rating {
                    Stars(rating: rating, size: 10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibility: String {
        var parts = [item.bookcaseTitle]
        if let number = note.number { parts.append("book \(seriesNumber(number))") }
        if let year = note.year { parts.append("read in \(year)") }
        if let author = item.bookcaseAuthors.first { parts.append("by \(author)") }
        if let loan { parts.append(loan.words) }
        if loan == nil, item.status == "reading" { parts.append("\(Percent.whole(item.progressPercent))% read") }
        if loan == nil, let rating = item.rating { parts.append(Review.formatStars(rating)) }
        if inApp { parts.append("readable in the app") }
        return parts.joined(separator: ", ")
    }
}

private struct BookcaseRow<Item: BookcaseItem>: View {
    let item: Item
    let image: UIImage?
    var inApp = false
    /// A small extra line ("#2 · 2025" inside a stack).
    var caption: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image, url: item.bookcaseCoverURL, width: 44)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.bookcaseTitle).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(item.bookcaseAuthors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                if let caption {
                    Text(caption).font(.caption2).foregroundStyle(Theme.inkFaint)
                }
                if inApp {
                    Label("Read in app", systemImage: "book.fill").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                if item.status == "reading" {
                    HStack(spacing: 8) {
                        AuroraProgressBar(fraction: item.progressPercent / 100)
                        Text(Percent.text(item.progressPercent)).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                    }
                } else if let rating = item.rating {
                    Stars(rating: rating, size: 11)
                } else if item.status == "finished", let day = item.finishedOn {
                    Text(FinishDateSheet.describe(day))
                        .font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Drag the reader's shelves into the order they're listed in (Library and profile).
struct ArrangeShelvesSheet: View {
    let collections: [ShelfCollection]
    let save: ([UUID]) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var order: [ShelfCollection] = []
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(order) { c in
                        Text(c.name).foregroundStyle(Theme.ink)
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Drag the handles. Friends see your shelves in this order too.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .themedForm()
            .navigationTitle("Reorder shelves")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Done") {
                        saving = true
                        Task {
                            await perform($error) { try await save(order.map(\.id)) }
                            saving = false
                            if error == nil { dismiss() }
                        }
                    }
                    .disabled(saving)
                }
            }
            .onAppear { if order.isEmpty { order = collections } }
            .errorAlert($error)
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }
}

/// Name a new shelf (or rename one), with the same checks as the database.
struct ShelfNameSheet: View {
    let title: String
    var initialName = ""
    var initialDescription = ""
    var showsDescription = false
    let existing: [String]
    let save: (_ name: String, _ description: String?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var error: FormError?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Favorites, Cozy fantasy…", text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(submit)
                } footer: {
                    Text("Friends who can see your library see your shelves too.")
                }
                if showsDescription {
                    Section("Description") {
                        TextField("Optional", text: $description, axis: .vertical).lineLimit(2 ... 5)
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton("Save", action: submit).disabled(saving) }
            }
            .onAppear {
                name = initialName
                description = initialDescription
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(description, from: initialDescription))
        .presentationDetents([.medium])
    }

    private func submit() {
        switch Bookcase.validateShelfName(name, existing: existing) {
        case .failure(let e):
            error = FormError(e.localizedDescription)
        case .success(let clean):
            saving = true
            let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                do {
                    try await save(clean, desc.isEmpty ? nil : String(desc.prefix(300)))
                    dismiss()
                } catch {
                    self.error = FormError("Couldn't save that shelf. \(ErrorText.reason(error))")
                }
                saving = false
            }
        }
    }
}

/// Marks a cover you can open in the app's reader.
private struct InAppBadge: View {
    var body: some View {
        Image(systemName: "book.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Theme.primaryInk)
            .padding(5)
            .background(Theme.accent, in: Circle())
            .accessibilityHidden(true)
    }
}
