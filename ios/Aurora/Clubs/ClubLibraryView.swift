import SwiftUI

/// The club's books in one place (the website's /clubs/[id]/library matches): the ones it's reading,
/// which each member opens from their own copy, and free ones anyone in it can open. A book opens a
/// sheet that says how you'd read it and where everyone is (ClubLibraryBookSheet).
struct ClubLibraryView: View {
    @State private var model: ClubLibraryModel
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    @State private var opened: OpenedBook?
    @State private var adding = false
    @State private var sharing = false

    private struct OpenedBook: Identifiable { let id: UUID }

    init(api: AuroraAPI, clubId: UUID) {
        _model = State(initialValue: ClubLibraryModel(api: api, clubId: clubId))
    }

    /// Your bookcase's boards and their edge. A library has shelves: walnut when your own bookcase has none.
    private var look: ShelfLook {
        let mine = ShelfLook(stored: shelfLookStored)
        return mine.shelf == .plain ? ShelfLook(shelf: .walnut, back: .plain) : mine
    }

    var body: some View {
        ScrollView {
            if model.club != nil {
                VStack(alignment: .leading, spacing: 30) {
                    section("The club is reading", count: model.reads.count) {
                        if model.reads.isEmpty {
                            EmptyNote("No book picked yet", detail: "The club's next read stands here once an admin chooses it.")
                        } else {
                            grid {
                                ForEach(model.reads) { read in
                                    tile(read.book, label: ClubLibrary.clubReadLabel(read.book.title, mine: model.mine(read.bookId), files: files(read.bookId),
                                                                                    canBorrow: BookLending.canBorrow(model.files(of: read.bookId), me: model.me)))
                                }
                            }
                        }
                    }
                    if model.lending.canLend { toBorrow }
                    section("Free for everyone", count: model.free.count) {
                        if model.free.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                EmptyNote("Nothing here yet", detail: "Classics with a free ebook or audiobook that everyone in the club can open.")
                                Button("Add a free book") { adding = true }.buttonStyle(.smallPill(selected: true))
                            }
                        } else {
                            grid {
                                ForEach(model.free) { free in
                                    tile(free.book.summary, label: ClubLibrary.freeBookLabel(free.book.title, mine: model.mine(free.id),
                                                                                           readers: model.readers(of: free.id), editions: free.book.editions))
                                }
                            }
                        }
                    }
                    Text(model.lending.canLend ? ClubLibrary.lendingLibraryNote : ClubLibrary.libraryNote)
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 1180, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else if model.loaded {
                ContentUnavailableView("Club not found", systemImage: "person.3", description: Text("You may have left this club.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Club library")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.club != nil {
                    Group {
                        if model.lending.canLend {
                            Menu {
                                Group {
                                    Button("Share one of your books", systemImage: "person.2") { sharing = true }
                                    Button("Add a free book", systemImage: "book") { adding = true }
                                }
                                .columnMenuItems()
                            } label: { Image(systemName: "plus").columnGlyph() }
                                .accessibilityLabel("Add a book")
                        } else {
                            Button { adding = true } label: { Image(systemName: "plus").columnGlyph() }
                                .accessibilityLabel("Add a free book")
                        }
                    }
                    .columnToolbarMeasured("club-library-add")
                }
            }
        }
        .task {
            await shelf.load()
            await model.load()
        }
        // Your bookcase's look, which only the Library asks for otherwise: this page may be the
        // first one opened on a new phone, or since a change made on the website.
        .task {
            if let look = try? await model.api.myShelfLook() { shelfLookStored = look.stored }
        }
        .refreshable { await model.load() }
        // One of your books got to your iCloud, or you stopped it on its way.
        .onChange(of: coming) { was, now in
            guard now.count < was.count else { return }
            Task { await model.load() }
        }
        .sheet(item: $opened) { ClubLibraryBookSheet(model: model, bookId: $0.id) }
        .sheet(isPresented: $adding) { AddFreeBookSheet(model: model) }
        .sheet(isPresented: $sharing) { ShareBookSheet(model: model) }
        .errorAlert($model.error)
        .usageScreen("Club library")
    }

    /// What members lend each other, from their own iCloud.
    private var toBorrow: some View {
        section("To borrow", count: model.toBorrow.count) {
            if !coming.isEmpty {
                VStack(spacing: 0) { DividedRows(coming) { SharingRow(item: $0) } }.glassPanel(padding: 14)
            }
            if model.toBorrow.isEmpty, coming.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    EmptyNote("No books to borrow yet", detail: "Share a book you own. A clubmate can open it whenever a copy is free.")
                    Button("Share a book") { sharing = true }.buttonStyle(.smallPill(selected: true))
                }
            } else if !model.toBorrow.isEmpty {
                grid {
                    ForEach(model.toBorrow, id: \.id) { book in
                        tile(book.summary, label: ShelfLabel(title: book.title, second: .text(BookLending.label(model.files(of: book.id), me: model.me))))
                    }
                }
            }
        }
    }

    /// Your own books on their way to your iCloud, for this club.
    private var coming: [BookLending.Sharing] { BookPlaces.shared.lending.sharing.filter { $0.clubId == model.clubId } }

    private func section<Books: View>(_ title: String, count: Int, @ViewBuilder books: () -> Books) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text(title).font(Theme.display(22)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            } trailing: {
                if count > 0 { Text(Bookcase.countLabel(count)).font(.footnote).foregroundStyle(Theme.inkFaint) }
            }
            books()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func grid<Tiles: View>(@ViewBuilder _ tiles: () -> Tiles) -> some View {
        let size = CoverSize(sizeClass)
        return CoverGrid(minimum: size.minimum, maximum: size.maximum, eager: true, shelf: look.shelf, edge: look.edge, tiles: tiles)
            .shelfBack(look)
    }

    private func tile(_ book: BookSummary, label: ShelfLabel) -> some View {
        Button { opened = OpenedBook(id: book.id) } label: {
            LabeledCover(title: book.title, author: book.authors.first, url: book.coverURL, label: label) { under(label.second) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([book.title, book.authors.first, spoken(label.second)].compactMap { $0 }.joined(separator: ", "))
        }
        .buttonStyle(.plain)
        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        .shelfTile(glow: model.mine(book.id)?.status == "reading" ? CoverPicture(title: book.title, image: nil, url: book.coverURL) : nil)
    }

    /// On a thin shelf edge without names the label's second line stands on the page, under the board.
    @ViewBuilder
    private func under(_ second: ShelfLabel.Second) -> some View {
        switch second {
        case .progress(let percent): AuroraProgressBar(fraction: percent / 100, height: 3)
        case .stars(let rating): Stars(rating: rating, size: 10)
        case .text(let words): Text(words).font(.caption2).foregroundStyle(Theme.inkMuted).lineLimit(2)
        }
    }

    private func spoken(_ second: ShelfLabel.Second) -> String {
        switch second {
        case .progress(let percent): "\(Percent.whole(percent))% read"
        case .stars(let rating): Review.formatStars(rating)
        case .text(let words): words
        }
    }

    /// Your own files of a book. Only this device knows.
    private func files(_ bookId: UUID) -> ClubLibrary.Editions {
        guard let entry = shelf.entry(bookId: bookId) else { return ClubLibrary.Editions() }
        return ClubLibrary.Editions(ebook: library.readable(for: entry.id) != nil, audiobook: library.audiobook(for: entry.id) != nil)
    }
}
