import Supabase
import SwiftUI

/// What happens when you hold a book, anywhere it shows: a lifted preview and a menu. One of
/// your own: log, finish, move, shelve, re-cover, recommend, lend, share or remove it, without
/// opening the book page. Any other book: add it (Want to read, Reading now, Read, or straight
/// onto one of your shelves), recommend or share it. On a friend's bookcase, a book they want to
/// read can also be given to them. Every tab has `.bookActions(_:)` on its NavigationStack; a cover
/// or row takes `.bookMenu(bookId:title:…)`, `.bookMenu(entry)` where the screen has the shelf
/// entry, or `.bookMenu(candidate:…)` for a catalog's answer nobody has opened yet.
/// Mirrors the website's book menu (src/components/book-menu.tsx).
@MainActor
@Observable
final class BookActions {
    enum Sheet: Identifiable {
        case log(ShelfEntry), finishDate(ShelfEntry), cover(ShelfEntry), newShelf(ShelfEntry), lend(ShelfEntry)
        /// The finish-date sheet starting on a day (YYYY-MM-DD): a book dropped on a year.
        case finishOn(ShelfEntry, String)
        /// Recommend a book (by id and title) to friends; it needn't be in your library.
        case recommend(UUID, String)
        /// The ways to give a friend a book from their want-to-read list.
        case give(GiveBookSheet.Gift)
        /// iOS's share sheet, for a book whose link had to be made first.
        case share(URL)
        var id: String {
            switch self {
            case .share(let url): return "share-\(url)"
            case .recommend(let bookId, _): return "recommend-\(bookId)"
            case .give(let gift): return "give-\(gift.bookId)-\(gift.friend.username)"
            case .log(let e): return "log-\(e.id)"
            case .finishDate(let e): return "finish-\(e.id)"
            case .finishOn(let e, let day): return "finish-\(e.id)-\(day)"
            case .cover(let e): return "cover-\(e.id)"
            case .newShelf(let e): return "shelf-\(e.id)"
            case .lend(let e): return "lend-\(e.id)"
            }
        }
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        /// The one thing to do about it: Undo, unless `button` names something else.
        var undo: (@MainActor () async -> Void)?
        var button = "Undo"
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    /// One of your stacks, for its long-press menu (StackMenu.swift).
    struct StackTarget: Equatable {
        let id: UUID
        let name: String
        let count: Int
    }

    var sheet: Sheet?
    var removing: ShelfEntry?
    /// The stack being renamed (with the name being typed), and the one about to come apart.
    var renamingStack: StackTarget?
    var showsStackRename = false
    var stackName = ""
    var unstacking: StackTarget?
    var toast: Toast?
    var error: String?
    /// The book being dragged around the Library, while the status tray is up (BookDrag.swift).
    var dragging: ShelfEntry?
    @ObservationIgnored var endTask: Task<Void, Never>?

    @ObservationIgnored let api: AuroraAPI
    @ObservationIgnored weak var shelf: ShelfModel?
    @ObservationIgnored weak var library: LibraryStore?

    init(api: AuroraAPI) { self.api = api }

    static let statusOrder = ["reading", "want_to_read", "finished", "did_not_finish"]

    static func statusLabel(_ status: String) -> String {
        Bookcase.statusTitles[status] ?? status
    }

    /// Moves a book to another status. "Read" asks when (the finish-date sheet); the others
    /// happen at once, with Undo.
    func move(_ entry: ShelfEntry, to status: String) {
        guard status != entry.status else { return }
        if status == "finished" {
            sheet = .finishDate(entry)
            return
        }
        // On screen at once; the save follows, and the reload after it puts things right if it failed.
        Motion.run { shelf?.setStatus(status, for: [entry.id]) }
        Haptics.success()
        Task {
            let point = await api.shelfUndoPoint(entry.id)
            await perform(binding(\.error)) { try await self.api.setStatus(shelfEntryId: entry.id, status: status) }
            await shelf?.refresh()
            guard error == nil else { return }
            ShelfUndo.shared.moved(entry.id, to: status, from: point, api: api)
        }
    }

    func finishToday(_ entry: ShelfEntry) {
        // The finish moment has its own buzz.
        let stamps = FinishMoment.shared.willPlay(for: entry)
        Task {
            await perform(binding(\.error)) { try await self.api.finishToday(entry, via: .other) }
            if error == nil, !stamps { Haptics.success() }
            await shelf?.refresh()
        }
    }

    func setShelf(_ collection: ShelfCollection, entry: ShelfEntry, on: Bool) {
        Task {
            var place: [AuroraAPI.ShelfPlace] = []
            await perform(binding(\.error)) {
                if on {
                    try await self.api.setOnCollection(collection.id, entryId: entry.id, on: true)
                } else {
                    place = try await self.api.takeOff(collection.id, entryId: entry.id)
                }
            }
            await shelf?.reloadCollections()
            guard error == nil else { return }
            Haptics.success()
            let was = place
            ShelfUndo.shared.show(on ? "Added to \(collection.name)" : "Taken off \(collection.name)") {
                if on {
                    try await self.api.setOnCollection(collection.id, entryId: entry.id, on: false)
                } else {
                    try await self.api.putBack(was, on: collection.id)
                }
                await self.shelf?.reloadCollections()
            }
        }
    }

    /// Puts your copy on the lending shelf, with the reminder every copy starts with.
    func lend(_ entry: ShelfEntry) {
        Task {
            await perform(binding(\.error)) { try await self.api.setLending(copyId: entry.id, on: true, remindDays: LendingRules.remindFirst, note: "") }
            await shelf?.reloadLoans()
            guard error == nil else { return }
            Haptics.success()
            // Only me: no friend sees it yet, so say so instead of leaving them to wonder.
            let hidden = (try? await api.publicPageChoice())?.shelfVisibility == "only_me"
            show(hidden ? Lending.lentHidden : Lending.lentNow) {
                try? await self.api.setLending(copyId: entry.id, on: false, remindDays: nil, note: "")
                await self.shelf?.reloadLoans()
            }
        }
    }

    func remove(_ entry: ShelfEntry) {
        Task {
            await perform(binding(\.error)) { try await self.api.removeFromShelf(entry.id) }
            guard error == nil else { return }
            // Keep the files on this phone, but stop syncing them to an entry that's gone.
            if let library {
                for local in library.files(for: entry.id) {
                    library.update(local.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil }
                }
                AudiobookPlayer.shared.linkChanged()
            }
            Motion.run { shelf?.removeEntries([entry.id]) }
            show("Removed \(entry.book.title)")
            await shelf?.refresh()
        }
    }

    /// Puts a book that isn't in your library on it, from the short menu. "Read" doesn't ask
    /// when: a book you only now add was read some time ago.
    func add(_ book: NewBook, status: String) {
        Task {
            let saved = await performed(binding(\.error)) {
                let bookId = try await self.bookId(of: book)
                if status == "finished" {
                    try await self.api.shelveAsRead(bookId: bookId, finishedOn: nil, rating: nil, via: book.via)
                } else {
                    try await self.api.shelve(bookId: bookId, status: status, pages: book.candidate?.pageCount, via: book.via)
                }
                book.onAdded(bookId, status)
            }
            await shelf?.refresh()
            guard saved else { return }
            Haptics.success()
            show("Added to \(Self.statusLabel(status))")
        }
    }

    func add(bookId: UUID, status: String) { add(NewBook(title: "", bookId: bookId), status: status) }

    /// The same, onto one of your shelves too. It waits in Want to read.
    func add(_ book: NewBook, to collection: ShelfCollection) {
        Task {
            let saved = await performed(binding(\.error)) {
                let bookId = try await self.bookId(of: book)
                _ = try await self.api.addToCollection(collection.id, bookId: bookId, pages: book.candidate?.pageCount, via: book.via)
                book.onAdded(bookId, "want_to_read")
            }
            await shelf?.refresh()
            await shelf?.reloadCollections()
            guard saved else { return }
            Haptics.success()
            show("Added to \(collection.name)")
        }
    }

    func recommend(_ book: NewBook) {
        Task { await perform(binding(\.error)) { self.sheet = .recommend(try await self.bookId(of: book), book.title) } }
    }

    func share(_ book: NewBook) {
        Task { await perform(binding(\.error)) { self.sheet = .share(AppConfig.bookURL(try await self.bookId(of: book))) } }
    }

    /// A catalog's answer has no page until something is done with it.
    private func bookId(of book: NewBook) async throws -> UUID {
        if let bookId = book.bookId { return bookId }
        guard let candidate = book.candidate else { throw URLError(.badURL) }
        return try await api.upsertBook(candidate)
    }

    func show(_ text: String, undo: (@MainActor () async -> Void)? = nil) {
        let toast = Toast(text: text, undo: undo)
        ShelfUndo.shared.clear()
        Motion.run { self.toast = toast }
        Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 5))
            if self.toast == toast { Motion.run { self.toast = nil } }
        }
    }

    func binding<T>(_ path: ReferenceWritableKeyPath<BookActions, T>) -> Binding<T> {
        Binding(get: { self[keyPath: path] }, set: { self[keyPath: path] = $0 })
    }
}

/// A book that isn't in your library, for its menu: one Book Worms knows, or a catalog's answer.
struct NewBook {
    let title: String
    var bookId: UUID?
    var candidate: BookCandidate?
    var via = UsageStats.BookVia.other
    /// Its page and the status it got, so the row can say so where it stands.
    var onAdded: @MainActor (UUID, String) -> Void = { _, _ in }
    /// "See the book", for a row whose menu is the plainest way to say it.
    var onOpen: (@MainActor () -> Void)?
}

/// The taps a reader feels. Every one comes from here, so the same thing feels the same everywhere.
enum Haptics {
    /// Something is done: a book finished, a picture saved.
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    /// Something is lifted to be moved.
    @MainActor static func pickUp() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    /// A light tap for a small mark given or taken back (a cheer, a reaction).
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    /// The tick of moving from one choice to the next: a slider's stop, a place to drop a book.
    @MainActor static func select() { UISelectionFeedbackGenerator().selectionChanged() }
}

/// The long-press menu for one book on the reader's own shelf.
struct BookMenuItems: View {
    let entry: ShelfEntry
    /// On a friend's bookcase, a book they want to read: adds "Give to Priya".
    var gift: GiveBookSheet.Gift?
    @Environment(BookActions.self) private var actions
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        if entry.status != "finished" {
            Button("Log progress", systemImage: "plus.circle") { actions.sheet = .log(entry) }
            Button("Finished it today", systemImage: "checkmark.circle") { actions.finishToday(entry) }
        } else {
            Button("Change finish date…", systemImage: "calendar") { actions.sheet = .finishDate(entry) }
        }
        Divider()
        Menu {
            ForEach(BookActions.statusOrder, id: \.self) { status in
                if status == entry.status {
                    Label(BookActions.statusLabel(status), systemImage: "checkmark")
                } else {
                    Button(status == "finished" ? "Read…" : BookActions.statusLabel(status)) {
                        actions.move(entry, to: status)
                    }
                }
            }
        } label: {
            Label("Move to", systemImage: "arrow.right.circle")
            Text(BookActions.statusLabel(entry.status))
        }
        Menu {
            ForEach(shelf.collections) { c in
                let on = c.entryIds.contains(entry.id)
                Button {
                    actions.setShelf(c, entry: entry, on: !on)
                } label: {
                    if on { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
            if !shelf.collections.isEmpty { Divider() }
            Button("New shelf…", systemImage: "plus") { actions.sheet = .newShelf(entry) }
        } label: {
            Label("Add to shelf", systemImage: "rectangle.stack.badge.plus")
            let count = shelf.collections(containing: entry.id).count
            if count > 0 { Text(count == 1 ? "On 1 shelf" : "On \(count) shelves") }
        }
        if let stack = shelf.stackOf[entry.id], let name = shelf.stackNames[stack] {
            Button("Take out of “\(name)”", systemImage: "square.stack.3d.up.slash") { actions.unstack([entry]) }
        }
        Divider()
        Button("Choose cover art", systemImage: "photo") { actions.sheet = .cover(entry) }
        Button("Recommend to a friend", systemImage: "paperplane") { actions.sheet = .recommend(entry.bookId, entry.book.title) }
        lend
        if let gift { GiveBookButton(gift: gift) }
        ShareLink(item: AppConfig.bookURL(entry.bookId)) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button("Remove from library", systemImage: "trash", role: .destructive) { actions.removing = entry }
    }

    /// "Lend this copy": one tap puts it on the lending shelf. Once it's there, or out with a
    /// friend, the same row says so and opens everything about it.
    @ViewBuilder private var lend: some View {
        let copy = shelf.lending.first { $0.userBookId == entry.id }
        if let choice = Lending.menuChoice(copy, status: entry.status, format: entry.format, borrowed: shelf.borrowed(bookId: entry.bookId) != nil) {
            Button {
                if choice.on { actions.sheet = .lend(entry) } else { actions.lend(entry) }
            } label: {
                Label("Lend this copy", systemImage: LendingSymbol.name)
                if choice.on { Text(choice.value) }
            }
        }
    }
}

/// "Give to Priya" in either menu.
private struct GiveBookButton: View {
    let gift: GiveBookSheet.Gift
    @Environment(BookActions.self) private var actions

    var body: some View {
        Button("Give to \(gift.friend.firstName)", systemImage: "gift") { actions.sheet = .give(gift) }
    }
}

/// The long-press menu for a book that isn't in the reader's library: add it, recommend it,
/// share it, and give it to the friend whose bookcase it's on. The same as the website's short menu.
struct AddBookMenuItems: View {
    let book: NewBook
    var gift: GiveBookSheet.Gift?
    @Environment(BookActions.self) private var actions
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        Button(BookActions.statusLabel("want_to_read"), systemImage: "bookmark") { actions.add(book, status: "want_to_read") }
        Button(BookActions.statusLabel("reading"), systemImage: "book") { actions.add(book, status: "reading") }
        Button(BookActions.statusLabel("finished"), systemImage: "checkmark.circle") { actions.add(book, status: "finished") }
        if !shelf.collections.isEmpty {
            Menu {
                ForEach(shelf.collections) { c in
                    Button(c.name) { actions.add(book, to: c) }
                }
            } label: {
                Label("Add to a shelf", systemImage: "rectangle.stack.badge.plus")
            }
        }
        Divider()
        Button("Recommend to a friend", systemImage: "paperplane") { actions.recommend(book) }
        if let open = book.onOpen { Button("See the book", systemImage: "book.closed") { open() } }
        if let gift { GiveBookButton(gift: gift) }
        if let bookId = book.bookId {
            ShareLink(item: AppConfig.bookURL(bookId)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        } else {
            Button("Share", systemImage: "square.and.arrow.up") { actions.share(book) }
        }
    }
}

/// The lifted card for a book that isn't in the reader's library: the cover, title and author.
struct AddBookMenuPreview: View {
    let title: String
    var author: String?
    var coverURL: URL?

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            BookCoverView(title: title, author: author, url: coverURL, width: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(3)
                if let author {
                    Text(author).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                Text("Not in your library").font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(14)
        .background(Theme.surfaceRaised)
        .onCard()
    }
}

/// The book menu on any cover or row, given only the book: the full menu when it's in the
/// reader's library, the short one when it isn't.
private struct AnyBookMenu: ViewModifier {
    let bookId: UUID
    let title: String
    let author: String?
    let coverURL: URL?
    let image: UIImage?
    /// The reader's entry where the screen already has it (their Library), to save looking it up.
    var known: ShelfEntry?
    /// The friend who wants to read it, on their bookcase.
    var giveTo: GiftFriend?
    // Optional: a screen with no host (a sheet of its own, a preview) just has no menu.
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(BookActions.self) private var actions: BookActions?

    func body(content: Content) -> some View {
        if let shelf, actions != nil {
            let entry = known ?? shelf.entry(bookId: bookId)
            let gift = giveTo.map { GiveBookSheet.Gift(bookId: bookId, title: title, author: author, coverURL: coverURL, friend: $0) }
            content.contextMenu {
                if let entry {
                    BookMenuItems(entry: entry, gift: gift)
                } else {
                    AddBookMenuItems(book: NewBook(title: title, bookId: bookId), gift: gift)
                }
            } preview: {
                if let entry {
                    BookMenuPreview(entry: entry, image: image)
                } else {
                    AddBookMenuPreview(title: title, author: author, coverURL: coverURL)
                }
            }
        } else {
            content
        }
    }
}

/// The short menu on a catalog's answer in a list: it gets its page only when something is picked.
private struct CandidateMenu: ViewModifier {
    let book: NewBook
    let candidate: BookCandidate
    @Environment(BookActions.self) private var actions: BookActions?

    func body(content: Content) -> some View {
        if actions != nil {
            content.contextMenu {
                AddBookMenuItems(book: book)
            } preview: {
                AddBookMenuPreview(title: candidate.title, author: candidate.authors.first, coverURL: candidate.coverUrl.flatMap(URL.init(string:)))
            }
        } else {
            content
        }
    }
}

/// The ⋯ at the end of a row for a book of yours: the menu that holding the row opens, behind a
/// button you can see.
struct BookMoreButton: View {
    let entry: ShelfEntry
    @Environment(BookActions.self) private var actions: BookActions?

    var body: some View {
        if actions != nil {
            Menu { BookMenuItems(entry: entry) } label: {
                Image(systemName: "ellipsis").modifier(RowEndMark())
            }
            .accessibilityLabel("More options for \(entry.book.title)")
        }
    }
}

/// The lifted card shown above the menu: the cover, title, and where you are.
struct BookMenuPreview: View {
    let entry: ShelfEntry
    var image: UIImage?

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: image,
                          url: entry.coverUrl.flatMap(URL.init(string:)), width: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.book.title).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(3)
                if let author = entry.book.authors.first {
                    Text(author).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                if entry.status == "reading" {
                    AuroraProgressBar(fraction: entry.progressPercent / 100, height: 4)
                    Text("\(Percent.whole(entry.progressPercent))% read").font(.caption).foregroundStyle(Theme.inkMuted)
                } else {
                    Text(BookActions.statusLabel(entry.status)).font(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(14)
        .background(Theme.surfaceRaised)
        .onCard()
    }
}

extension View {
    /// Long-press for the book menu, on a cover or row of the reader's own shelf.
    func bookMenu(_ entry: ShelfEntry, image: UIImage? = nil) -> some View {
        contextMenu {
            BookMenuItems(entry: entry)
        } preview: {
            BookMenuPreview(entry: entry, image: image)
        }
    }

    /// Long-press for the book menu on any cover or row that stands for a book, yours or not.
    func bookMenu(bookId: UUID, title: String, author: String? = nil, coverURL: URL? = nil, image: UIImage? = nil,
                  known entry: ShelfEntry? = nil, giveTo: GiftFriend? = nil) -> some View {
        modifier(AnyBookMenu(bookId: bookId, title: title, author: author, coverURL: coverURL, image: image, known: entry, giveTo: giveTo))
    }

    /// Long-press for the menu of a book from a catalog that isn't in your library and has no page
    /// yet. `onAdded` gets its page's id and the status it was given.
    func bookMenu(candidate: BookCandidate, via: UsageStats.BookVia = .search, onOpen: @escaping @MainActor () -> Void,
                  onAdded: @escaping @MainActor (UUID, String) -> Void) -> some View {
        modifier(CandidateMenu(book: NewBook(title: candidate.title, candidate: candidate, via: via, onAdded: onAdded, onOpen: onOpen),
                               candidate: candidate))
    }

    /// Hosts the sheets, the remove confirmation and the Undo toast for book menus on this
    /// screen. Put it on the screen's NavigationStack.
    func bookActions(_ actions: BookActions) -> some View {
        modifier(BookActionsHost(actions: actions))
    }

    /// The same host for a tab that needs nothing else from it (Social, You, Search): it
    /// keeps its own `BookActions`.
    func bookActions(api: AuroraAPI) -> some View {
        modifier(OwnBookActions(api: api))
    }
}

private struct OwnBookActions: ViewModifier {
    @State private var actions: BookActions

    init(api: AuroraAPI) { _actions = State(initialValue: BookActions(api: api)) }

    func body(content: Content) -> some View { content.bookActions(actions) }
}

private struct BookActionsHost: ViewModifier {
    @Bindable var actions: BookActions
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    private var moves: ShelfUndo { .shared }

    private func toast(for note: ShelfUndo.Note) -> BookActions.Toast {
        guard let undo = note.undo else { return .init(text: note.text) }
        return .init(text: note.text, undo: { await takeBack(undo) }, button: note.button)
    }

    private func takeBack(_ undo: @escaping ShelfUndo.Undo) async {
        await perform($actions.error) { try await undo() }
        await shelf.refresh()
        moves.takenBack()
    }

    func body(content: Content) -> some View {
        content
            .environment(actions)
            .onAppear {
                actions.shelf = shelf
                actions.library = library
            }
            .sheet(item: $actions.sheet) { sheet in
                switch sheet {
                case .log(let entry):
                    LogProgressSheet(api: actions.api, entry: entry, via: .other) { await shelf.refresh() }
                case .finishDate(let entry):
                    FinishDateSheet(api: actions.api, entry: entry) { await shelf.refresh() }
                case .finishOn(let entry, let day):
                    FinishDateSheet(api: actions.api, entry: entry, suggested: day) { await shelf.refresh() }
                case .cover(let entry):
                    CoverPickerSheet(api: actions.api, bookId: entry.bookId, title: entry.book.title,
                                     onPicked: { shelf.setOwnCover(bookId: entry.bookId, url: $0) },
                                     file: library.fileCover(for: entry)) {
                        await shelf.refresh()
                    }
                case .newShelf(let entry):
                    ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                        try await actions.api.createCollection(name: name, entryId: entry.id)
                        await shelf.reloadCollections()
                    }
                case .lend(let entry):
                    LendSheet(api: actions.api, entry: entry)
                case .recommend(let bookId, let title):
                    ShareWithFriendsSheet(api: actions.api, bookId: bookId, title: title,
                                          startPercent: shelf.entry(bookId: bookId)?.progressPercent)
                case .give(let gift):
                    GiveBookSheet(api: actions.api, gift: gift)
                case .share(let url):
                    SystemShareSheet(items: [url]).presentationDetents([.medium, .large])
                }
            }
            .alert("Rename stack", isPresented: $actions.showsStackRename) {
                TextField("Name", text: $actions.stackName)
                Button("Save") {
                    if let stack = actions.renamingStack { actions.rename(stack, to: actions.stackName) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Leave it empty to name the stack after its series or author.")
            }
            .screenConfirmation(
                "Unstack “\(actions.unstacking?.name ?? "")”?",
                isPresented: Binding(get: { actions.unstacking != nil }, set: { if !$0 { actions.unstacking = nil } })
            ) {
                Button("Unstack all", role: .destructive) {
                    if let stack = actions.unstacking { actions.unstackAll(stack) }
                }
            } message: {
                Text("Every book stays in your library.")
            }
            .screenConfirmation(
                "Remove “\(actions.removing?.book.title ?? "")” from your library?",
                isPresented: Binding(get: { actions.removing != nil }, set: { if !$0 { actions.removing = nil } })
            ) {
                Button("Remove", role: .destructive) {
                    if let entry = actions.removing { actions.remove(entry) }
                }
            } message: {
                Text("Its progress history, rating and review go too. Books on this \(DeviceName.casual) stay in the reader.")
            }
            .overlay(alignment: .bottom) {
                if let toast = actions.toast {
                    UndoToast(toast: toast) { actions.toast = nil }
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let note = moves.note {
                    UndoToast(toast: toast(for: note)) { moves.clear() }
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            // One note at a time: the newest.
            .onChange(of: moves.note?.id) { _, new in
                if new != nil { actions.toast = nil }
            }
            .errorAlert($actions.error)
    }
}

/// iOS's own share sheet, where `ShareLink` can't be used: what is shared had to be made first.
private struct SystemShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// "Moved to Read · Undo" at the bottom of the screen.
struct UndoToast: View {
    let toast: BookActions.Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.text).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(3)
            if let undo = toast.undo {
                Button(toast.button) {
                    dismiss()
                    Task { await undo() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .floatingBar(in: Capsule())
        // Over a card of the same tone the glass alone hardly shows.
        .overlay(Capsule().stroke(Theme.fieldEdge).onCard())
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Several books at once (Select in the Library)

extension BookActions {
    func move(_ entries: [ShelfEntry], to status: String) async {
        let changing = entries.filter { $0.status != status }
        // On screen at once (a plain status; "Read" also needs the date the save sets).
        if status != "finished" { Motion.run { shelf?.setStatus(status, for: changing.map(\.id)) } }
        var moves: [MovedBook] = []
        await perform(binding(\.error)) { moves = try await self.api.moveBooks(changing.map(\.id), to: status) }
        await shelf?.refresh()
        guard error == nil else { return }
        Haptics.success()
        let label = status == "finished" ? "Read" : Self.statusLabel(status)
        var undo: (@MainActor () async -> Void)?
        if !moves.isEmpty {
            undo = { [moves] in
                await perform(self.binding(\.error)) { try await self.api.undoMoves(moves) }
                await self.shelf?.refresh()
            }
        }
        show("Moved \(Bookcase.countLabel(changing.count)) to \(label)", undo: undo)
    }

    func addToShelf(_ entries: [ShelfEntry], _ collection: ShelfCollection) async {
        let adding = entries.filter { !collection.entryIds.contains($0.id) }
        await perform(binding(\.error)) {
            for entry in adding { try await self.api.setOnCollection(collection.id, entryId: entry.id, on: true) }
        }
        await shelf?.reloadCollections()
        guard error == nil else { return }
        Haptics.success()
        show("Added \(Bookcase.countLabel(adding.count)) to \(collection.name)", undo: {
            for entry in adding { try? await self.api.setOnCollection(collection.id, entryId: entry.id, on: false) }
            await self.shelf?.reloadCollections()
        })
    }

    /// How these books were read, or nil for "not set". Undo gives each the format it had.
    func setFormat(_ format: ReadingFormat?, for entries: [ShelfEntry]) async {
        let was = Dictionary(grouping: entries, by: { $0.format.flatMap(ReadingFormat.init) }).mapValues { $0.map(\.id) }
        shelf?.setFormat(format, for: entries.map(\.id))
        await perform(binding(\.error)) { try await self.api.setFormat(format, for: entries.map(\.id)) }
        await shelf?.refresh()
        guard error == nil else { return }
        Haptics.success()
        let count = Bookcase.countLabel(entries.count)
        show(format.map { "Set \(count) to \($0.label)" } ?? "Took the format off \(count)", undo: {
            await perform(self.binding(\.error)) {
                for (format, ids) in was { try await self.api.setFormat(format, for: ids) }
            }
            await self.shelf?.refresh()
        })
    }

    func remove(_ entries: [ShelfEntry]) async {
        await perform(binding(\.error)) {
            for entry in entries { try await self.api.removeFromShelf(entry.id) }
        }
        if let library {
            let ids = Set(entries.map(\.id))
            for local in library.books where local.shelfEntryId.map(ids.contains) == true {
                library.update(local.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil }
            }
        }
        if error == nil {
            Motion.run { shelf?.removeEntries(entries.map(\.id)) }
            show("Removed \(Bookcase.countLabel(entries.count))")
        }
        await shelf?.refresh()
    }
}

/// The bar along the bottom while books are selected: move, shelve, stack or remove them
/// together, or say how they were read.
struct SelectionBar: View {
    let selected: [ShelfEntry]
    let done: () -> Void
    @Environment(BookActions.self) private var actions
    @Environment(ShelfModel.self) private var shelf
    @State private var confirmRemove = false
    @State private var working = false
    @State private var namesShelf = false
    /// The shelf just made here, which the picked books go on once its sheet has slid away.
    @State private var made: UUID?

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button(BookActions.statusLabel("reading")) { run { await actions.move(selected, to: "reading") } }
                Button(BookActions.statusLabel("want_to_read")) { run { await actions.move(selected, to: "want_to_read") } }
                Button("Read, date unknown") { run { await actions.move(selected, to: "finished") } }
                Button(BookActions.statusLabel("did_not_finish")) { run { await actions.move(selected, to: "did_not_finish") } }
            } label: {
                Text("Move to…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.pill)
            Menu {
                ForEach(shelf.collections) { c in
                    Button(c.name) { run { await actions.addToShelf(selected, c) } }
                }
                if !shelf.collections.isEmpty { Divider() }
                Button("New shelf…", systemImage: "plus") { namesShelf = true }
            } label: {
                Text("Add to shelf…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.pillSecondary)
            Menu {
                Menu("Format", systemImage: "book") {
                    ForEach(ReadingFormat.allCases) { format in
                        Button(format.label) { run { await actions.setFormat(format, for: selected) } }
                    }
                    Divider()
                    Button("Not set") { run { await actions.setFormat(nil, for: selected) } }
                }
                Button("Stack", systemImage: "square.stack.3d.up", action: stack)
                    .disabled(selected.count < 2)
            } label: {
                Image(systemName: "ellipsis")
            }
            .buttonStyle(.pillSecondary)
            .accessibilityLabel("More")
            Button(role: .destructive) { confirmRemove = true } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.pillSecondary)
            .accessibilityLabel("Remove from library")
        }
        .disabled(selected.isEmpty || working)
        .opacity(working ? 0.6 : 1)
        .padding(10)
        .floatingBar(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 560)
        .sheet(isPresented: $namesShelf, onDismiss: fillShelf) {
            ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                made = try await actions.api.createCollection(name: name)
                await shelf.reloadCollections()
            }
        }
        .confirmationDialog("Remove \(Bookcase.countLabel(selected.count)) from your library?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { run { await actions.remove(selected) } }
        } message: {
            Text("Their progress history, ratings and reviews go too.")
        }
    }

    /// Stacks the picked books, if they share a status (Read books can be from different years).
    private func stack() {
        guard Set(selected.map(\.status)).count == 1 else {
            actions.show("Stacks hold books with one status, like all Read.")
            return
        }
        // A stack among them takes the others in.
        let stacks = Set(selected.map { shelf.stackOf[$0.id] })
        let into = stacks.compactMap { $0 }.first
        guard into == nil || stacks.count > 1 else {
            actions.show("Those are one stack already.")
            return
        }
        run { await actions.stack(selected, into: into) }
    }

    /// Puts the picked books on the shelf that was just named; closing the sheet without one does nothing.
    private func fillShelf() {
        guard let id = made else { return }
        made = nil
        guard let collection = shelf.collections.first(where: { $0.id == id }) else {
            actions.show("The shelf is made, but the books aren't on it yet. Pick it under “Add to shelf…”.")
            return
        }
        run { await actions.addToShelf(selected, collection) }
    }

    private func run(_ work: @escaping () async -> Void) {
        working = true
        Task {
            await work()
            working = false
            done()
        }
    }
}

// MARK: - Stacks

extension BookActions {
    /// Stacks books together: into `stack`, else the stack the first one (dropped on) is in,
    /// else a new stack named after the series or author they share.
    func stack(_ entries: [ShelfEntry], into stack: UUID?) async {
        guard let first = entries.first else { return }
        let target = stack ?? shelf?.stackOf[first.id]
        let name = target == nil ? Bookcase.stackName(entries) : nil
        let ids = entries.map(\.id)
        // The books this puts in the stack, for Undo. Not when one leaves another stack for it:
        // taking it out again wouldn't bring it back there.
        let joining = ids.filter { target == nil || shelf?.stackOf[$0] != target }
        let canUndo = !joining.isEmpty && joining.allSatisfy { shelf?.stackOf[$0] == nil }
        var made: UUID?
        await perform(binding(\.error)) { made = try await self.api.stackBooks(ids, name: name, into: target) }
        if error == nil, let made {
            // The stack shows as soon as it's saved; the reload (and its automatic name) follows.
            Motion.run { shelf?.setStack(made, name: name, for: ids) }
            Haptics.success()
            var undo: ShelfUndo.Undo?
            if canUndo { undo = { try await self.takeOut(joining) } }
            ShelfUndo.shared.show(target == nil ? "Stacked \(Bookcase.countLabel(entries.count))" : "Added to the stack", undo: undo)
        }
        await shelf?.refresh()
    }

    /// A stack's new name; empty names it after its series or author again.
    func rename(_ stack: StackTarget, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await perform(binding(\.error)) { try await self.api.renameStack(stack.id, name: String(trimmed.prefix(60))) }
            await shelf?.refresh()
        }
    }

    /// Takes a whole stack apart (after asking); every book stays in the library.
    func unstackAll(_ stack: StackTarget) {
        Task {
            await perform(binding(\.error)) { try await self.api.deleteStack(stack.id) }
            if error == nil {
                Haptics.success()
                show("Unstacked \(Bookcase.countLabel(stack.count))")
            }
            await shelf?.refresh()
        }
    }

    /// Takes books out of their stack; Undo puts them back where they stood.
    func unstack(_ entries: [ShelfEntry]) {
        let stack = entries.first.flatMap { shelf?.stackOf[$0.id] }
        let name = stack.flatMap { shelf?.stackNames[$0] } ?? ""
        let stood = stack.flatMap { shelf?.entries(inStack: $0) } ?? []
        let arranged = stood.contains { shelf?.stackOrder[$0.id] != nil }
        Task {
            await perform(binding(\.error)) { try await self.takeOut(entries.map(\.id)) }
            if error == nil {
                var undo: ShelfUndo.Undo?
                if let stack { undo = { try await self.restack(stood, into: stack, named: name, arranged: arranged) } }
                ShelfUndo.shared.show("Taken out of the stack", undo: undo)
            }
            await shelf?.refresh()
        }
    }

    private func takeOut(_ ids: [UUID]) async throws {
        // On screen at once; the caller's reload after the save puts things right if it failed.
        Motion.run { shelf?.clearStack(for: ids) }
        try await api.unstack(ids)
    }

    /// Undo for a book taken out: the stack as it stood. One that came apart (it had two books)
    /// is made again, with a name typed for it kept.
    private func restack(_ stood: [ShelfEntry], into stack: UUID, named name: String, arranged: Bool) async throws {
        let ids = stood.map(\.id)
        let gone = shelf?.stackNames[stack] == nil
        let made = try await api.stackBooks(ids, name: gone ? name : nil, into: gone ? nil : stack)
        if gone, name != Bookcase.stackName(stood) { try await api.renameStack(made, name: name) }
        if arranged { try await api.reorderStack(made, entryIds: ids) }
        Motion.run {
            shelf?.setStack(made, name: name, for: ids)
            if arranged { shelf?.setStackOrder(ids) }
        }
        Haptics.success()
    }
}

// MARK: - Swipe actions (every row of a book of yours)

extension View {
    /// Swipe a row right to log (or start) it, left for Move to and Remove. Like Mail's rows.
    /// On every row that shows a book of yours: the Library's list view, stack pages, your
    /// profile, Home's "Also reading" and your books in Search.
    @ViewBuilder
    func bookSwipeActions(ifOwn entry: ShelfEntry?) -> some View {
        if let entry { modifier(BookSwipeHost(entry: entry)) } else { self }
    }
}

/// Finds the screen's `BookActions`; a screen with none (a sheet of its own) has no swipe.
private struct BookSwipeHost: ViewModifier {
    let entry: ShelfEntry
    @Environment(BookActions.self) private var actions: BookActions?

    func body(content: Content) -> some View {
        if let actions { content.modifier(BookSwipeActions(entry: entry, actions: actions)) } else { content }
    }
}

/// Slides the row and sizes the strips behind it from one animated value. As separate
/// animations the strip ran a few frames behind the row when a slide was let go or turned
/// round, and the cover or the chevron crossed a button.
private struct RowSlide<Leading: View, Trailing: View>: ViewModifier, Animatable {
    var offset: CGFloat
    let gap: CGFloat
    let leadingWidth: CGFloat
    let trailingWidth: CGFloat
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        // Each strip is cut to a rounded shape, so the edge beside the row is round all
        // through the slide, not only once the row has settled.
        let corner = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .offset(x: offset)
            .background(alignment: .leading) {
                leading
                    .frame(width: max(leadingWidth, offset - gap))
                    .frame(width: max(offset - gap, 0), alignment: .leading)
                    .clipShape(corner)
                    // Out of VoiceOver's way while it is the other side that shows.
                    .accessibilityHidden(offset <= gap)
            }
            .background(alignment: .trailing) {
                trailing
                    .frame(width: trailingWidth)
                    .frame(width: max(-offset - gap, 0), alignment: .trailing)
                    .clipShape(corner)
                    .accessibilityHidden(-offset <= gap)
            }
    }
}

/// The row's clip: its own width plus a little at each side, and well clear above and below,
/// so a cover's shadow is never cut to a hard edge.
private struct RowClip: Shape {
    var sides: CGFloat

    var animatableData: CGFloat {
        get { sides }
        set { sides = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -sides, dy: -40))
    }
}

private struct BookSwipeActions: ViewModifier {
    let entry: ShelfEntry
    let actions: BookActions
    @State private var offset: CGFloat = 0
    @State private var base: CGFloat = 0
    /// The buttons are in place: from the first sideways move until the row has slid all the
    /// way back. They leave after the slide, not at its start, so nothing pops mid-animation.
    @State private var open = false

    private let leadingWidth: CGFloat = 84
    /// Room between the sliding row and the button it uncovers, so the cover and its shadow
    /// never sit on the button.
    private let gap: CGFloat = 6
    private let trailingWidth: CGFloat = 156
    private let fullSwipe: CGFloat = 170

    /// Right swipe: Log progress while reading, Start for books not begun; nothing once read.
    private var leading: (title: String, icon: String, run: () -> Void)? {
        switch entry.status {
        case "reading": return ("Log", "plus.circle.fill", { actions.sheet = .log(entry) })
        case "want_to_read", "did_not_finish": return ("Start", "book.fill", { actions.move(entry, to: "reading") })
        default: return nil
        }
    }

    func body(content: Content) -> some View {
        content
            .background(Color.clear)
            // While open, a tap on the row itself just closes it. On the row before it slides,
            // so it moves with it: laid over the whole width it also sat on the buttons the
            // swipe uncovers, and a tap on Log, Move or Remove only closed the row.
            .overlay {
                if offset != 0 {
                    Color.clear.contentShape(Rectangle()).onTapGesture { settle(0) }
                }
            }
            // The row is see-through, so each button shows only in the strip the row has left
            // behind: at full size from the first point of the slide, the cover drew over
            // "Log" until the row had moved clear of it.
            .modifier(RowSlide(offset: offset, gap: gap, leadingWidth: leadingWidth, trailingWidth: trailingWidth) {
                if let leading, open {
                    Button {
                        settle(0, then: leading.run)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: leading.icon)
                            Text(leading.title).font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Theme.accentInk)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } trailing: {
                if open {
                    HStack(spacing: 6) {
                        Menu {
                            ForEach(BookActions.statusOrder, id: \.self) { status in
                                if status != entry.status {
                                    Button(status == "finished" ? "Read…" : BookActions.statusLabel(status)) {
                                        settle(0)
                                        actions.move(entry, to: status)
                                    }
                                }
                            }
                        } label: {
                            swipeButton("Move", icon: "arrow.right.circle.fill", tint: Theme.surfaceRaised, ink: Theme.ink)
                        }
                        Button {
                            settle(0, then: { actions.removing = entry })
                        } label: {
                            swipeButton("Remove", icon: "trash.fill", tint: Theme.danger, ink: Theme.dangerInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
            })
            // A sideways pan of its own (see `SidewaysSwipe`): once it begins it takes the touch
            // from the row, so letting go no longer also opens the book, and up-and-down drags
            // stay with the page.
            .modifier(SidewaysSwipe(changed: { dx in
                if !open { open = true }
                let maxRight: CGFloat = leading == nil ? 0 : fullSwipe + 30
                offset = min(max(base + dx, -trailingWidth - 30), maxRight)
            }, ended: { _, predicted in
                // Where a flick would carry the row, so a short quick one opens or closes it
                // too. Only if this drag moved the row at all. Speed alone can close an open
                // row but not swing it past closed to the other side: the finger has to drag
                // it there.
                let carried = base + predicted
                let projected = offset == base ? offset
                    : base > 0 ? max(carried, min(offset, 0))
                    : base < 0 ? min(carried, max(offset, 0))
                    : carried
                if offset > fullSwipe, let leading {
                    Haptics.success()
                    settle(0, then: leading.run)
                } else if projected > leadingWidth * 0.6, leading != nil {
                    settle(leadingWidth + gap)
                } else if projected < -trailingWidth * 0.4 {
                    settle(-trailingWidth - gap)
                } else {
                    settle(0)
                }
            }))
            // Clipped close to the row's width while it is slid aside, so it stays inside its
            // card, with room for the cover's shadow at the sides and above and below.
            .clipShape(RowClip(sides: open ? 8 : 40))
    }

    /// `then` runs once the row is back in place: a sheet opened in the same breath cut the
    /// slide short, and the row snapped shut.
    private func settle(_ x: CGFloat, then: (() -> Void)? = nil) {
        Motion.run {
            offset = x
        } completion: {
            // Back at rest (and not already on its way out again): the buttons can go.
            if x == 0, offset == 0 { open = false }
            then?()
        }
        base = x
    }

    private func swipeButton(_ title: String, icon: String, tint: Color, ink: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
            Text(title).font(.caption.weight(.semibold))
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
