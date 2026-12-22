import SwiftUI
import UniformTypeIdentifiers

/// Books as a bookcase: sections of covers standing on shelves, or a list. Used for the
/// reader's own Library tab and for profiles (what friends see). `route` says where a tap goes.
struct BookcaseSectionsView<Item: BookcaseItem, Route: Hashable>: View {
    let sections: [Bookcase.Section<Item>]
    let layout: BookcaseLayout
    let route: (Item) -> Route
    /// Covers stored on this phone, for EPUBs the reader imported.
    var localCover: (Item) -> UIImage? = { _ in nil }
    /// Books you can read in the app (an EPUB on this phone is linked to them).
    var inApp: (Item) -> Bool = { _ in false }
    /// Lay out every cover up front instead of lazily. Use this when the bookcase sits inside
    /// other content in a ScrollView (a profile): lazy stacks there size themselves from
    /// estimates, and when the real covers are taller the whole page is drawn shifted up
    /// (on the iPhone Duo the profile's photo and name slid under the back button).
    var eager = false
    /// The reader's own shelf entry behind an item, for the long-press book menu (nil on
    /// someone else's bookcase: no menu).
    var ownEntry: (Item) -> ShelfEntry? = { _ in nil }
    /// A book dropped on another (your Library): on the middle of the cover it stacks with it
    /// (where stacking applies); near an edge it goes before or after it (Custom order). From
    /// another section it moves to that section.
    var dropOnBook: ((_ target: Item, _ section: Bookcase.Section<Item>, _ urls: [URL], _ intent: BookDropIntent) -> Void)?
    /// Which sections' books take drops, and where dropping on the middle of a cover stacks.
    var takesBookDrops: (Bookcase.Section<Item>) -> Bool = { _ in true }
    var canStack: (Bookcase.Section<Item>) -> Bool = { _ in false }
    /// Your Library: each section's tiles with stacks folded in, by section id (nil: books
    /// only). A stack shows once, in the year of its latest finish; see Bookcase.libraryLayout.
    var stackLayout: [String: Bookcase.SectionLayout<Item>]?
    /// A small line under a cover or in a row ("#2 · 2025" inside a stack).
    var caption: (Item) -> String? = { _ in nil }
    /// A book dropped on a stack tile: add it.
    var dropOnStack: ((_ stack: UUID, _ urls: [URL]) -> Bool)?
    /// Someone's profile: the page a stack of theirs opens (read-only). Nil in your own
    /// Library, where a stack opens StackView or SeriesStackView by its route.
    var stackDestination: ((Bookcase.StackRef) -> AnyView)?
    /// Select mode: taps pick books (by id) instead of opening them.
    var selection: Binding<Set<UUID>>?
    /// Your own Library: a book dropped on a status or year section moves there.
    var sectionDrops = false
    /// Section ids folded shut on this phone (your Library's, or a profile's). When set, a tap
    /// on a section's title folds it to just its title and count. A folded status or year section still
    /// takes dropped books. Matches the website (SectionFold).
    var folded: Binding<[String]>?
    /// The owner's shelf style and keepsakes: with a style, every row of covers stands on a board.
    var shelfLook = ShelfLook()
    /// The whole bookcase (not a search, or one shelf, stack or series): the keepsakes stand
    /// among the books, where they were put, else one at the end of each section that has any.
    var keepsakes = false
    /// Your own bookcase: a keepsake can be dragged, and its sheet can move it to another shelf
    /// or put it away (nil: someone else's, where the sheet only shows it).
    var keepsakeActions: KeepsakeActions? = nil
    /// The keepsake shown up close (KeepsakeSheet).
    @State private var inspecting: Keepsake?
    /// The keepsake being dragged over this bookcase.
    @State private var carry = KeepsakeCarry()
    @State private var moveError: String?
    /// iPad (and other regular-width windows): bigger covers, so a wide shelf isn't a row of
    /// thumbnails in one corner.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var coverMin: CGFloat { sizeClass == .regular ? 124 : 92 }
    private var spineShelf: CGFloat { Spines.shelfHeight(regular: sizeClass == .regular) }
    private var spineColors = SpineColors.shared
    private var coverMax: CGFloat { sizeClass == .regular ? 180 : 150 }

    var body: some View {
        Group {
            if eager {
                VStack(alignment: .leading, spacing: 26) { sectionViews }
            } else {
                LazyVStack(alignment: .leading, spacing: 26) { sectionViews }
            }
        }
        .sheet(item: $inspecting) { keepsake in
            let shelves = keepsakeShelves
            KeepsakeSheet(keepsake: keepsake, style: shelfLook.shelf,
                          standsOn: shelves.first { standingKeepsakes(inSectionId: $0.id).contains(keepsake) }?.id,
                          chosen: (shelfLook.spots[keepsake]?.section).flatMap { section in shelves.contains { $0.id == section } ? section : nil },
                          shelves: shelves, actions: keepsakeActions)
                .presentationDetents(keepsakeActions == nil ? [.medium] : [.large])
        }
        .errorAlert($moveError)
        #if DEBUG
        .task {
            // Showcase harness: `-showcaseKeepsake <name>` opens its sheet.
            guard let k = Showcase.openKeepsake, keepsakes, shelfLook.keepsakes.contains(k) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            inspecting = k
        }
        #endif
    }

    /// The sections a keepsake can stand in: the ones with books, in order.
    private var keepsakeShelves: [KeepsakeSheet.Shelf] {
        sections.filter { !items($0).isEmpty || !$0.missing.isEmpty }.map { KeepsakeSheet.Shelf(id: $0.id, title: $0.title) }
    }

    private var sectionViews: some View {
        ForEach(sections) { section in
            let isFolded = folded?.wrappedValue.contains(section.id) == true
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader(section, isFolded: isFolded)
                if let summary = section.summary {
                    Text(summary).font(.footnote).foregroundStyle(Theme.inkMuted).padding(.top, -8)
                }
                if isFolded {
                    // Folded: the title and count stand on an empty shelf.
                    Capsule().fill(Theme.line).frame(height: 1).padding(.top, -6)
                } else if items(section).isEmpty && section.missing.isEmpty {
                    // Every book of this section sits in a stack shown in another one.
                    EmptyView()
                } else if layout == .spines && section.id != BookcaseLayout.faceOutSection {
                    // Spines view: every section but Reading now stands spine-out.
                    SpineShelf(shelf: spineShelf, board: shelfLook.shelf.material, pieces: spinePieces(section))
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
                                bookLink(item, in: section) { BookcaseRow(item: item, image: localCover(item), inApp: inApp(item), caption: caption(item)) }
                                    .bookSwipeActions(ifOwn: selection == nil ? ownEntry(item) : nil)
                            case .stack(let ref, let name, let entries):
                                stackLink(ref) { StackRow(name: name, entries: entries, image: localCover) }
                            }
                            if tile.id != tiles.last?.id || !section.missing.isEmpty { RowDivider() }
                        }
                        ForEach(section.missing) { book in
                            NavigationLink(value: BookRoute(bookId: book.id)) {
                                HStack {
                                    Text("\(book.position.map { "#\(seriesNumber($0)) " } ?? "")\(book.title)")
                                        .font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(2)
                                    Spacer()
                                    Text("+ Add").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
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
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.snappy(duration: 0.25)) {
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

    /// A book that opens its page; on your own Library it also has the long-press menu, can
    /// be dragged, and (custom order) takes drops. While selecting, a tap picks it instead.
    @ViewBuilder
    private func bookLink<Content: View>(_ item: Item, in section: Bookcase.Section<Item>, keepsakes: KeepsakeTarget? = nil, @ViewBuilder label: () -> Content) -> some View {
        if let selection {
            let on = selection.wrappedValue.contains(item.id)
            Button {
                if on { selection.wrappedValue.remove(item.id) } else { selection.wrappedValue.insert(item.id) }
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                label()
                    .opacity(on ? 1 : 0.6)
                    .overlay(alignment: .topTrailing) { SelectionMark(on: on).padding(6) }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
        } else {
            NavigationLink(value: route(item)) { label() }
                .buttonStyle(.plain)
                .bookMenu(ifOwn: ownEntry(item), image: localCover(item))
                .bookDrag(ifOwn: ownEntry(item), image: localCover(item))
                .modifier(BookDropTarget(enabled: dropOnBook != nil && takesBookDrops(section), canStack: canStack(section),
                                         vertical: layout == .list, tile: Self.tile(.book(item)), keepsakes: keepsakes) { urls, intent in
                    dropOnBook?(item, section, urls, intent)
                })
        }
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

    /// A keepsake let go somewhere: it stands there at once, and goes back if that can't be saved.
    private func move(_ keepsake: Keepsake, to spot: ShelfLook.Spot, with actions: KeepsakeActions) {
        let before = shelfLook.spots[keepsake]
        withAnimation(.snappy) { actions.changed { $0.moving(keepsake, to: spot) } }
        Haptics.success()
        Task {
            do {
                try await actions.api.moveKeepsake(keepsake, to: spot)
            } catch {
                withAnimation(.snappy) { actions.changed { $0.moving(keepsake, to: before) } }
                moveError = "Couldn't move the \(keepsake.name.lowercased()). Try again."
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

    /// A stack tile: opens the stack. One of your own stacks takes a book with the same
    /// status dropped on it; a series stack fills itself.
    @ViewBuilder
    private func stackLink<Content: View>(_ ref: Bookcase.StackRef, tile: ShelfLook.Tile? = nil, keepsakes: KeepsakeTarget? = nil, @ViewBuilder label: () -> Content) -> some View {
        if selection != nil {
            label().opacity(0.4)
        } else if case .own(let id) = ref {
            stackNavigation(ref, label: label)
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
    private func spinePieces(_ section: Bookcase.Section<Item>) -> [SpinePiece] {
        let shelf = spineShelf
        func layoutOf(_ item: Item) -> Spines.Layout {
            Spines.layout(title: item.bookcaseTitle, author: item.bookcaseAuthors.first,
                          pages: Spines.pages(item.bookcasePages, nil), genre: item.bookcaseGenre)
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
                    item.rating.map { "rated \(Double($0) / 2) of 5" },
                ].compactMap { $0 }.joined(separator: ", ")
                return SpinePiece(id: item.id.uuidString, width: shelf * layout.width, content: AnyView(
                    bookLink(item, in: section, keepsakes: target) {
                        SpineView(layout: layout, palette: spineColors.palette(for: item), shelf: shelf)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(label)
                    }
                ))
            case .item(.stack(let ref, let name, let entries)):
                let shown = Array(entries.prefix(12))
                let layouts = shown.map(layoutOf)
                let width = layouts.reduce(0) { $0 + shelf * $1.width } + CGFloat(max(0, shown.count - 1))
                return SpinePiece(id: "stack-\(piece.id)", width: width, content: AnyView(
                    stackLink(ref, tile: piece.tile, keepsakes: target) {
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
                let layout = Spines.layout(title: book.title, author: nil, pages: Spines.defaultPages, genre: nil)
                return SpinePiece(id: piece.id, width: shelf * max(layout.width, 0.16), content: AnyView(
                    NavigationLink(value: BookRoute(bookId: book.id)) {
                        MissingSpineView(title: book.title, layout: layout, shelf: shelf)
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(book.position.map { "#\(seriesNumber($0)) " } ?? "")\(book.title), not in your library")
                            .accessibilityHint("Opens the book to add it")
                    }
                    .buttonStyle(.plain)
                    .keepsakeNeighbor(piece.tile, on: target)
                ))
            case .keepsake(let keepsake, let last):
                // Between two books a keepsake has a width of its own. After the last one it squeezes
                // into what's left of the row (down to 15% of the shelf's height, drawn smaller), so it
                // rarely drops onto a board of its own. Same rule as `.spine-keepsake` on the web.
                return SpinePiece(id: piece.id, width: shelf * (last ? 0.15 : 0.4), content: AnyView(
                    KeepsakeView(keepsake: keepsake, decorative: true)
                        .frame(minWidth: shelf * (last ? 0.15 : 0.4), maxWidth: shelf * (last ? 0.5 : 0.4))
                        .frame(height: shelf * 0.75)
                        .frame(height: shelf, alignment: .bottom)
                        .contentShape(ReachRight())
                        .keepsakeTap(keepsake, movable: keepsakeActions != nil, onTap: selection == nil ? { inspecting = keepsake } : nil)
                        .keepsakeDrag(keepsake, carry: keepsakeSource)
                        .keepsakeNeighbor(piece.tile, on: target)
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
                              number: numbered ? SeriesShelf.placement(item.bookcaseSeries)?.position : nil,
                              caption: caption(item))
                }
                .shelfTile()
            case .item(.stack(let ref, let name, let entries)):
                stackLink(ref, tile: tile.tile, keepsakes: target) { StackTile(name: name, entries: entries, image: localCover) }
                    .shelfTile()
            case .missing(let book):
                NavigationLink(value: BookRoute(bookId: book.id)) { MissingSeriesTile(book: book) }
                    .buttonStyle(.plain)
                    .shelfTile()
                    .keepsakeNeighbor(tile.tile, on: target)
            case .keepsake(let keepsake, _):
                KeepsakeTile(keepsake: keepsake, index: index, firstKeepsake: standing.count - last.count, all: last, plain: material == nil,
                             onTap: selection == nil ? { inspecting = keepsake } : nil, movable: keepsakeActions != nil)
                    .keepsakeDrag(keepsake, carry: keepsakeSource)
                    .keepsakeNeighbor(tile.tile, on: target)
            }
        }
        CoverGrid(minimum: coverMin, maximum: coverMax, eager: eager, board: material) { tiles }
            // Room under each cover for the board, before its progress bar or stars.
            .environment(\.shelfGap, material == nil ? 0 : ShelfLook.boardHeight + 2)
    }
}

/// A grid of covers, as many columns as fit (like `GridItem(.adaptive)`). `eager` lays it
/// out up front (`CoverGridLayout`) instead of lazily. On a Duo half open like a book the
/// columns split either side of the crease, with the crease as the gutter between them.
struct CoverGrid<Tiles: View>: View {
    let minimum: CGFloat
    let maximum: CGFloat
    var eager = false
    /// Shelf look: a board under every row (the tiles say where they stand with `shelfTile`).
    var board: ShelfLook.Material? = nil
    @ViewBuilder var tiles: Tiles
    @Environment(\.foldPosture) private var posture
    @State private var frame: CGRect = .zero

    var body: some View {
        let crease = CreaseGridColumns(posture, in: frame, minimum: minimum, maximum: maximum, spacing: 14)
        // How many columns there are, for tiles that need to know their row (0 before the first measure).
        let columns = crease?.xs.count ?? (frame.width > 0 ? Self.columns(width: frame.width, minimum: minimum, spacing: 14) : 0)
        Group {
            if eager {
                CoverGridLayout(minimum: minimum, maximum: maximum, spacing: 14, rowSpacing: 22, crease: crease) { tiles }
            } else if let crease {
                LazyVGrid(columns: crease.gridItems, alignment: .leading, spacing: 22) { tiles }
                    .frame(width: crease.totalWidth, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum, maximum: maximum), spacing: 14, alignment: .top)], alignment: .leading, spacing: 22) { tiles }
            }
        }
        .environment(\.coverGridColumns, columns)
        .frame(maxWidth: .infinity, alignment: .leading)
        .backgroundPreferenceValue(ShelfTileKey.self) { standing in
            if let board { ShelfBoards(material: board, tiles: standing) }
        }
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
struct StackRoute: Hashable { let id: UUID }

/// Opens one series of your Library on its own, from its automatic stack (SeriesStackView).
struct SeriesStackRoute: Hashable { let key: String }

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
    /// List rows: top half before, bottom half after (and the middle stacks).
    let vertical: Bool
    /// Your own bookcase: a keepsake can be let go beside it (KeepsakeDrag.swift).
    let tile: ShelfLook.Tile
    var keepsakes: KeepsakeTarget? = nil
    let drop: ([URL], BookDropIntent) -> Void
    @State private var size: CGSize = .zero
    @State private var intent: BookDropIntent?

    func body(content: Content) -> some View {
        if enabled || keepsakes != nil {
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
                .onDrop(of: (enabled ? [.url] : []) + (keepsakes != nil ? [.auroraKeepsake] : []), delegate: BookDropDelegate(
                    takesBooks: enabled, tile: tile, width: size.width, keepsakes: keepsakes,
                    intentAt: { point in
                        guard size.width > 0, size.height > 0 else { return .after }
                        return .at(x: point.x / size.width, y: point.y / size.height, vertical: vertical, canStack: canStack)
                    },
                    show: { new in
                        if new != intent, new != nil { UISelectionFeedbackGenerator().selectionChanged() }
                        intent = new
                    },
                    drop: drop
                ))
        } else {
            content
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
    let takesBooks: Bool
    let tile: ShelfLook.Tile
    let width: CGFloat
    let keepsakes: KeepsakeTarget?
    let intentAt: (CGPoint) -> BookDropIntent
    let show: (BookDropIntent?) -> Void
    let drop: ([URL], BookDropIntent) -> Void

    private func keepsake(_ info: DropInfo) -> KeepsakeTarget? { keepsakes.flatMap { $0.carries(info) ? $0 : nil } }

    func validateDrop(info: DropInfo) -> Bool { keepsake(info) != nil || (takesBooks && info.hasItemsConforming(to: [.url])) }
    func dropEntered(info: DropInfo) { hover(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) {
        show(nil)
        keepsakes?.leave(tile)
    }

    private func hover(_ info: DropInfo) {
        if let keepsakes = keepsake(info) { keepsakes.hover(info, over: tile, width: width) } else { show(intentAt(info.location)) }
    }

    func performDrop(info: DropInfo) -> Bool {
        if let keepsakes = keepsake(info) { return keepsakes.drop(info, over: tile, width: width) }
        // Decided by where the book is let go, not by any state the exit may have cleared.
        let intent = intentAt(info.location)
        show(nil)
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
    @State private var targeted = false
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let keepsakes = tile == nil ? nil : self.keepsakes
        if enabled || keepsakes != nil {
            content
                .keepsakeFrame(tile ?? .book(""), on: keepsakes)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
                .scaleEffect(targeted ? 1.08 : 1)
                .animation(.snappy(duration: 0.18), value: targeted)
                .onDrop(of: (enabled ? [.url] : []) + (keepsakes != nil ? [.auroraKeepsake] : []), delegate: BookDropDelegate(
                    takesBooks: enabled, tile: tile ?? .book(""), width: width, keepsakes: keepsakes,
                    intentAt: { _ in .stack },
                    show: { intent in
                        let on = intent != nil
                        guard on != targeted else { return }
                        targeted = on
                        if on { UISelectionFeedbackGenerator().selectionChanged() }
                    },
                    drop: { urls, _ in _ = drop(urls) }
                ))
        } else {
            content
        }
    }
}

/// A stack in the Library: its first covers fanned out, its name and how many books.
private struct StackTile<Item: BookcaseItem>: View {
    let name: String
    let entries: [Item]
    let image: (Item) -> UIImage?
    @Environment(\.shelfGap) private var shelfGap

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                let shown = Array(entries.prefix(3))
                ForEach(Array(shown.enumerated().reversed()), id: \.element.id) { i, item in
                    // The front cover stands on the shelf; the ones behind it peek out to the
                    // right, leaning on their bottom-right corner (Bookcase.stackFan), so on a
                    // board none of them floats above it. Same as the website.
                    let fan = Bookcase.stackFan(back: i)
                    BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image(item), url: item.bookcaseCoverURL)
                        .scaleEffect(fan.scale, anchor: .bottomLeading)
                        // The scaled cover's bottom-right corner, in the tile's own frame.
                        .rotationEffect(.degrees(fan.tilt), anchor: UnitPoint(x: fan.scale, y: 1))
                        .visualEffect { content, proxy in content.offset(x: proxy.size.width * fan.shift) }
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
            }
            .padding(.bottom, shelfGap)
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(entries.count)").font(.caption2).foregroundStyle(Theme.inkFaint)
            }
            // Read over more than one year: "2024–26".
            if let years = Bookcase.stackYears(entries) {
                Text(years).font(.caption2).foregroundStyle(Theme.inkFaint).padding(.top, -5)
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

    private func columns(for width: CGFloat) -> (count: Int, width: CGFloat) {
        if let crease { return (crease.xs.count, crease.columnWidth) }
        let count = max(1, Int((width + spacing) / (minimum + spacing)))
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

private struct CoverTile<Item: BookcaseItem>: View {
    let item: Item
    let image: UIImage?
    var inApp = false
    /// The book's number in its series, when sorting by series.
    var number: Double? = nil
    /// A small line under the cover ("#2 · 2025" inside a stack).
    var caption: String? = nil
    @Environment(\.shelfGap) private var shelfGap

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            BookCoverView(title: item.bookcaseTitle, author: item.bookcaseAuthors.first, image: image, url: item.bookcaseCoverURL)
                .overlay(alignment: .topTrailing) { if inApp { InAppBadge().padding(5) } }
                .padding(.bottom, shelfGap)
            if let number {
                Text("#\(seriesNumber(number))").font(.caption2).foregroundStyle(Theme.inkFaint).padding(.bottom, -4)
            } else if let caption {
                Text(caption).font(.caption2).foregroundStyle(Theme.inkFaint).padding(.bottom, -4)
            }
            if item.status == "reading" {
                AuroraProgressBar(fraction: item.progressPercent / 100, height: 3)
            } else if let rating = item.rating {
                Stars(rating: rating, size: 10)
            }
        }
        .contentShape(Rectangle())
        // A pointer (iPad trackpad or mouse) lifts the cover it's over.
        .hoverEffect(.lift)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibility: String {
        var parts = [item.bookcaseTitle]
        if let number { parts.append("book \(seriesNumber(number))") } else if let caption { parts.append(caption) }
        if let author = item.bookcaseAuthors.first { parts.append("by \(author)") }
        if item.status == "reading" { parts.append("\(Int(item.progressPercent.rounded(.down)))% read") }
        if let rating = item.rating { parts.append(Review.formatStars(rating)) }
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
                        Text("\(Int(item.progressPercent.rounded(.down)))%").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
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

/// "All books" plus each custom shelf, as a row of pills.
struct ShelfChips: View {
    let total: Int
    let collections: [ShelfCollection]
    /// Entry ids that exist, so counts skip books since removed.
    let present: Set<UUID>
    @Binding var selected: UUID?
    var onNew: (() -> Void)?
    /// Your own Library: shelf pills take dragged books.
    var acceptsDrops = false
    /// "All comics" while only comics are showing.
    var allLabel = "All books"
    /// The page's side margin, when the row should run to the screen edge (Library).
    var bleed: CGFloat = 0

    var body: some View {
        PageRow(inset: bleed) {
            HStack(spacing: 8) {
                chip(allLabel, count: total, on: selected == nil) { selected = nil }
                ForEach(collections) { c in
                    if acceptsDrops {
                        chip(c.name, count: c.entryIds.filter(present.contains).count, on: selected == c.id) { selected = c.id }
                            .modifier(ShelfDropTarget(collection: c))
                    } else {
                        chip(c.name, count: c.entryIds.filter(present.contains).count, on: selected == c.id) { selected = c.id }
                    }
                }
                if let onNew {
                    Button(action: onNew) { Label("New shelf", systemImage: "plus") }
                        .buttonStyle(.smallPill)
                }
            }
            .padding(.vertical, 2)
            // Filter pills, like the segmented control above them, stop growing at the first
            // accessibility size: at AX5 one pill ("All books 15") filled the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private func chip(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)").opacity(0.6).monospacedDigit()
            }
        }
        .buttonStyle(.smallPill(selected: on))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Drag the reader's shelves into the order their pills show in (Library and profile).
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
            .navigationTitle("Arrange shelves")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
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

/// The Library options menu's Shelves section: arrange the shelves, and edit or delete the
/// selected one. A nil action is left out.
struct ShelfMenuActions {
    var edit: (() -> Void)?
    var arrange: (() -> Void)?
    /// Asks for confirmation before deleting.
    var delete: (() -> Void)?

    var isEmpty: Bool { edit == nil && arrange == nil && delete == nil }
}

/// The Shelves section, shared by both Library options menus.
struct ShelvesMenuSection: View {
    let actions: ShelfMenuActions?

    var body: some View {
        if let actions, !actions.isEmpty {
            Section("Shelves") {
                if let edit = actions.edit { Button("Edit shelf", systemImage: "pencil", action: edit) }
                if let arrange = actions.arrange {
                    Button("Arrange shelves", systemImage: "arrow.up.arrow.down", action: arrange)
                }
                // Asks first.
                if let delete = actions.delete {
                    Button("Delete shelf", systemImage: "trash", role: .destructive, action: delete)
                }
            }
        }
    }
}

/// Sort and covers/list, as one toolbar menu.
struct BookcaseOptionsMenu: View {
    @Binding var sort: BookcaseSort
    @Binding var layout: BookcaseLayout
    /// On a custom shelf: offer "Custom order" (drag covers to arrange them).
    var allowsCustom = false
    /// The owner's Library can also narrow to one status (nil = any).
    var status: Binding<String?>? = nil
    /// Only books or only comics (nil = both); offered when the bookcase holds both.
    var kind: Binding<BookcaseKind?>? = nil
    /// Your own Library can also narrow to one of your tags (nil = any).
    var tag: Binding<String?>? = nil
    var tags: [BookTags.Count] = []
    /// Off for a profile's whole bookcase, which its owner arranged.
    var showsSort = true
    /// The Library's Shelves section, first in the menu.
    var shelfActions: ShelfMenuActions? = nil
    /// A small pill that says what it opens, for a place on the page (a profile's bookcase)
    /// instead of an icon in the toolbar.
    var asPill = false
    /// The icon in a small pill, for a row on the page (Library's count row on the Duo).
    var iconPill = false

    private var narrowed: Bool { status?.wrappedValue != nil || kind?.wrappedValue != nil || tag?.wrappedValue != nil }
    private var title: String { shelfActions.map { !$0.isEmpty } == true ? "Shelves, sort and view" : showsSort ? "Sort and view" : "View" }

    var body: some View {
        Menu {
            ShelvesMenuSection(actions: shelfActions)
            if let kind {
                Picker("Show", selection: kind) {
                    Text("Books and comics").tag(BookcaseKind?.none)
                    ForEach(BookcaseKind.allCases) { Text("Only \($0.label.lowercased())").tag(BookcaseKind?.some($0)) }
                }
            }
            if let status {
                Picker("Filter by status", selection: status) {
                    Text("Any status").tag(String?.none)
                    ForEach(Bookcase.statusFilters, id: \.self) { s in
                        Text(Bookcase.statusTitles[s] ?? s).tag(String?.some(s))
                    }
                }
            }
            if let tag { TagFilterPicker(tag: tag, tags: tags).pickerStyle(.menu) }
            Picker("Show as", selection: $layout) {
                Label("Covers", systemImage: "square.grid.3x2").tag(BookcaseLayout.covers)
                Label("Spines", systemImage: "books.vertical").tag(BookcaseLayout.spines)
                Label("List", systemImage: "list.bullet").tag(BookcaseLayout.list)
            }
            if showsSort {
                Picker("Sort by", selection: $sort) {
                    if allowsCustom { Text(BookcaseSort.custom.label).tag(BookcaseSort.custom) }
                    ForEach(BookcaseSort.general) { Text($0.label).tag($0) }
                }
            }
        } label: {
            if asPill {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").accessibilityHidden(true)
                    Text(title)
                }
                .modifier(SmallPillLook(selected: narrowed))
            } else if iconPill {
                Image(systemName: "line.3.horizontal.decrease").modifier(SmallPillLook(selected: narrowed))
            } else {
                Image(systemName: narrowed ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .foregroundStyle(Theme.ink)
                    .toolbarGlyph()
            }
        }
        .accessibilityLabel(title)
    }
}

/// Narrows your Library to the books that carry one of your tags, most used first.
struct TagFilterPicker: View {
    @Binding var tag: String?
    let tags: [BookTags.Count]

    var body: some View {
        Picker("Filter by tag", selection: $tag) {
            Text("Any tag").tag(String?.none)
            ForEach(tags) { t in
                Text("\(t.tag) (\(t.books))").tag(String?.some(t.tag))
            }
        }
    }
}

/// Your whole Library's menu: how it's arranged (Arrange by, Stack series, the order inside
/// each shelf) and covers or a list. Matches the website's Arrange menu.
struct LibraryOptionsMenu: View {
    @Binding var arrangement: LibraryArrangement
    @Binding var layout: BookcaseLayout
    /// Narrow to one status (nil = any).
    @Binding var status: String?
    /// Only books or only comics (nil = both); offered when the Library holds both.
    var kind: Binding<BookcaseKind?>? = nil
    /// Only the books that carry one of your tags (nil = any); offered once you have a tag.
    var tag: Binding<String?>? = nil
    var tags: [BookTags.Count] = []

    /// The Shelves section, first in the menu (Arrange shelves with more than one).
    var shelfActions: ShelfMenuActions? = nil
    /// The icon in a small pill, for a row on the page (Library's count row on the Duo).
    var iconPill = false
    /// Opens Bookcase look (shelf style and keepsakes) in Customize your page.
    var bookcaseLook: (() -> Void)? = nil

    private var narrowed: Bool { status != nil || kind?.wrappedValue != nil || tag?.wrappedValue != nil }

    private var by: Binding<ArrangeBy> {
        Binding(get: { arrangement.by },
                set: { arrangement = LibraryArrangement(by: $0, order: arrangement.order, stackSeries: arrangement.stackSeries).normalized })
    }

    var body: some View {
        Menu {
            ShelvesMenuSection(actions: shelfActions)
            Section {
                // Submenus, so the menu stays short enough for a folded Duo: with the six
                // ways to arrange listed here, the last rows sat below the screen. Each row
                // names its current choice, which iOS doesn't add to a submenu by itself.
                Picker(selection: by) {
                    ForEach(ArrangeBy.allCases) { Text($0.label).tag($0) }
                } label: {
                    Text("Arrange by: \(arrangement.by.label)")
                }
                .pickerStyle(.menu)
                Toggle(isOn: $arrangement.stackSeries) {
                    Label("Stack series", systemImage: "square.stack")
                }
                if !arrangement.by.orders.isEmpty {
                    Picker(selection: $arrangement.order) {
                        ForEach(arrangement.by.orders) { Text($0.label).tag($0) }
                    } label: {
                        Text("Order inside: \(arrangement.order.label)")
                    }
                    .pickerStyle(.menu)
                }
                if let bookcaseLook {
                    // The boards and keepsakes, a tap away from how the shelves are arranged.
                    Button("Bookcase look", systemImage: "books.vertical") { bookcaseLook() }
                }
            }
            Picker("Show as", selection: $layout) {
                Label("Covers", systemImage: "square.grid.3x2").tag(BookcaseLayout.covers)
                Label("Spines", systemImage: "books.vertical").tag(BookcaseLayout.spines)
                Label("List", systemImage: "list.bullet").tag(BookcaseLayout.list)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Section {
                Picker("Filter by status", selection: $status) {
                    Text("Any status").tag(String?.none)
                    ForEach(Bookcase.statusFilters, id: \.self) { s in
                        Text(Bookcase.statusTitles[s] ?? s).tag(String?.some(s))
                    }
                }
                .pickerStyle(.menu)
                if let kind {
                    Picker("Books and comics", selection: kind) {
                        Text("Books and comics").tag(BookcaseKind?.none)
                        ForEach(BookcaseKind.allCases) { Text("Only \($0.label.lowercased())").tag(BookcaseKind?.some($0)) }
                    }
                    .pickerStyle(.menu)
                }
                if let tag { TagFilterPicker(tag: tag, tags: tags).pickerStyle(.menu) }
            }
        } label: {
            if iconPill {
                Image(systemName: "line.3.horizontal.decrease").modifier(SmallPillLook(selected: narrowed))
            } else {
                Image(systemName: narrowed ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .foregroundStyle(Theme.ink)
                    .toolbarGlyph()
            }
        }
        .accessibilityLabel(shelfActions.map { !$0.isEmpty } == true ? "Shelves, arrange and view" : "Arrange and view")
        .accessibilityValue(arrangement.summary)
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
    @State private var error: String?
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
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: submit).disabled(saving) }
            }
            .onAppear {
                name = initialName
                description = initialDescription
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium])
    }

    private func submit() {
        switch Bookcase.validateShelfName(name, existing: existing) {
        case .failure(let e):
            error = e.localizedDescription
        case .success(let clean):
            saving = true
            let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                do {
                    try await save(clean, desc.isEmpty ? nil : String(desc.prefix(300)))
                    dismiss()
                } catch {
                    self.error = "Couldn't save that shelf. \(error.localizedDescription)"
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
