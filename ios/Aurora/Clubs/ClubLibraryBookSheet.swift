import SwiftUI

/// One book of the club's library: how you'd open it, and where everyone is (LibraryPanel on the
/// website). A free book opens for anyone. A book the club is reading opens from your own copy,
/// wherever you keep it; nobody else sees whether you have one. A book a member lends is borrowed
/// here (`BorrowCard`), and its owner looks after it here too.
struct ClubLibraryBookSheet: View {
    let model: ClubLibraryModel
    let bookId: UUID
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var ownFile = OwnFileModel()
    @State private var openBook: LocalBook?
    @State private var logging: ShelfEntry?
    /// The free ebook is on its way.
    @State private var downloading = false
    @State private var starting = false
    @State private var removing = false
    @State private var error: String?

    private var api: AuroraAPI { model.api }
    /// The club is reading it, or it's up next.
    private var read: ClubBook? { model.reads.first { $0.bookId == bookId } }
    /// It's one of the free books.
    private var free: ClubLibraryBook? { model.free.first { $0.id == bookId } }
    /// What a member lends of it.
    private var lent: [BookLending.File] { model.files(of: bookId) }
    private var book: BookSummary? { read?.book ?? free?.book.summary ?? lent.first?.book.summary }
    private var entry: ShelfEntry? { shelf.entry(bookId: bookId) }

    var body: some View {
        PageStack {
            ScrollView {
                if let book {
                    VStack(alignment: .leading, spacing: 16) {
                        header(book)
                        if let free { freeEditions(free) } else if hasOwn { yourCopies }
                        if !lent.isEmpty { BorrowCard(model: model, files: lent, open: { openBook = $0 }, reload: reload) }
                        if read != nil, free == nil, !hasOwn { yourCopies }
                        inTheClub
                        if let note {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(Theme.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    .readableColumn()
                }
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .socialDestinations(api: api)
            .ownFiles(ownFile, entry: entry, api: api)
            .asksFirst("Take \(book?.title ?? "this book") out of the club library?", isPresented: $removing, confirm: "Remove",
                       message: "Anyone reading it keeps their copy and their place.") { remove() }
            .errorAlert($error)
        }
        .bookActions(api: api)
        .sheetClose()
        .followsAppTheme()
        .fullScreenCover(item: $openBook) { file in
            OpenBookView(book: file, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await reload() } }
        }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) { await reload() }
        }
    }

    // MARK: The book

    private func header(_ book: BookSummary) -> some View {
        HStack(spacing: 14) {
            BookCoverLink(bookId: book.id, book: book, width: 72)
            VStack(alignment: .leading, spacing: 3) {
                Text(read.map { $0.status == "current" ? "The club is reading" : "Up next" } ?? (free == nil ? "To borrow" : "Free for everyone"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkMuted)
                BookTitleLink(bookId: book.id, title: book.title, size: 24)
                Text(details(book)).font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "Mary Shelley · 1818 · You're at 42%".
    private func details(_ book: BookSummary) -> String {
        let year = read == nil ? (free?.book.publishedYear ?? lent.first?.book.publishedYear).map(String.init) : nil
        return [book.authors.joined(separator: ", "), year, ClubLibrary.yourPlaceText(model.mine(bookId))]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: How you'd open it

    /// Your own files. One you borrowed is in `BorrowCard`, with the day it goes back.
    private var ebook: LocalBook? { entry.flatMap { library.readable(for: $0.id) }.flatMap { $0.isBorrowed ? nil : $0 } }
    private var audiobook: LocalBook? { entry.flatMap { library.audiobook(for: $0.id) }.flatMap { $0.isBorrowed ? nil : $0 } }
    private var hasOwn: Bool { ebook != nil || audiobook != nil }

    private var note: String? {
        if free != nil { return ClubLibrary.freeNote }
        return read == nil ? nil : ClubLibrary.ownCopyNote
    }

    /// The free ebook and audiobook. One you have already opens from where you keep it. The ebook
    /// downloads from Project Gutenberg in one tap when it's there; Standard Ebooks' nicer edition
    /// is a link to its page.
    private func freeEditions(_ free: ClubLibraryBook) -> some View {
        let reads = ebook != nil || free.book.standardEbooksPage != nil
        let listens = audiobook != nil || free.book.librivoxId != nil
        return VStack(spacing: 0) {
            if let ebook {
                ownRow(ebook, primary: true)
            } else if let page = free.book.standardEbooksPage {
                let inOneTap = free.book.gutenbergId != nil
                if inOneTap {
                    CopyRow(symbol: "book", title: "Ebook", detail: "Project Gutenberg") {
                        Button { download() } label: {
                            if downloading { ProgressView().controlSize(.small).tint(Theme.primaryInk) } else { Text("Read") }
                        }
                        .buttonStyle(.smallPill(selected: true))
                        .disabled(downloading)
                        .accessibilityLabel(downloading ? "Downloading" : "Read the ebook")
                        .accessibilityHint("Downloads it from Project Gutenberg and opens it here")
                    }
                    RowDivider()
                }
                CopyRow(symbol: "book", title: inOneTap ? "Nicer edition" : "Ebook", detail: "Standard Ebooks · download it there") {
                    linkButton("Get it", store: "standard_ebooks", page: page, primary: !inOneTap)
                        .accessibilityLabel("Get the ebook from Standard Ebooks")
                }
            }
            if reads, listens { RowDivider() }
            if let audiobook {
                ownRow(audiobook, primary: !reads)
            } else if let page = free.book.librivoxPage {
                CopyRow(symbol: "headphones", title: "Audiobook", detail: "LibriVox · read by volunteers") {
                    linkButton("Listen", store: "librivox", page: page, primary: !reads)
                        .accessibilityLabel("Listen on LibriVox")
                }
            }
        }
        .glassPanel(padding: 14)
    }

    /// A button to a free edition's own page, in the browser.
    private func linkButton(_ title: String, store: String, page: URL, primary: Bool) -> some View {
        Button {
            UsageStats.storeOpened(store)
            openURL(page)
        } label: {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "arrow.up.right").imageScale(.small)
            }
        }
        .buttonStyle(.smallPill(selected: primary))
        .accessibilityHint("Opens in your browser")
        .accessibilityAddTraits(.isLink)
    }

    /// Your own files of the club's book, or how to get one.
    @ViewBuilder
    private var yourCopies: some View {
        if hasOwn {
            BookPageCard(title: "Your copies") {
                TagBadge(text: "Only you", accent: true)
            } content: {
                VStack(spacing: 0) {
                    if let ebook { ownRow(ebook, primary: true) }
                    if ebook != nil, audiobook != nil { RowDivider() }
                    if let audiobook { ownRow(audiobook, primary: ebook == nil) }
                }
            }
        } else {
            let started = entry?.status == "reading" || entry?.status == "finished"
            BookPageCard(title: started ? "Your copy" : "You need a copy") {
                Text(started ? "Reading on paper or in another app? Log it here. An ebook or audiobook you own can open here too."
                    : "Once you add an ebook or audiobook you own, it opens from here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { copyButtons(started: started) }
                    VStack(alignment: .leading, spacing: 8) { copyButtons(started: started) }
                }
            }
        }
    }

    @ViewBuilder
    private func copyButtons(started: Bool) -> some View {
        if started, let entry {
            Button("Log progress") { logging = entry }.buttonStyle(.smallPill(selected: true))
        } else {
            NavigationLink(value: BookRoute(bookId: bookId)) { Text("Get a copy") }
                .buttonStyle(.smallPill(selected: true))
                .accessibilityHint("Shops and libraries, on the book's page")
        }
        if let entry {
            AddOwnFileButton(model: ownFile, entry: entry, api: api)
        } else {
            Button("Start reading") { start() }.buttonStyle(.smallPill).disabled(starting)
        }
    }

    private func ownRow(_ file: LocalBook, primary: Bool) -> some View {
        let place = file.home?.kind ?? .iCloud
        return CopyRow(symbol: file.isAway ? place.symbol : file.isAudio ? "headphones" : "book", title: file.isAudio ? "Audiobook" : "Ebook",
                       detail: file.isAway ? place.within : "On this \(DeviceName.casual)") {
            Button(file.isAudio ? "Listen" : "Read") { openBook = file }.buttonStyle(.smallPill(selected: primary))
        }
    }

    // MARK: Everyone

    @ViewBuilder
    private var inTheClub: some View {
        let places = ClubLibrary.places(in: bookId, model.copies)
        if !places.isEmpty || free != nil {
            BookPageCard(title: "In the club") {
                VStack(spacing: 0) {
                    if places.isEmpty {
                        Text("Nobody has started it yet.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 12)
                    }
                    ForEach(places, id: \.userId) { copy in
                        row(copy)
                        if copy.userId != places.last?.userId || free != nil { RowDivider() }
                    }
                    if let free { added(free) }
                }
            }
        }
    }

    private func row(_ copy: ClubLibrary.Copy) -> some View {
        let member = model.member(copy.userId)
        return HStack(spacing: 10) {
            PersonLink(username: member?.profile?.username) {
                HStack(spacing: 10) {
                    SmallAvatar(url: member?.profile?.avatarUrl, name: member?.name ?? "Member")
                    Text(copy.userId == model.me ? "You" : member?.name ?? "Member")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .frame(minHeight: 44)
            }
            Spacer(minLength: 8)
            Text(ClubLibrary.placeText(copy)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkMuted)
        }
        .padding(.vertical, 2)
    }

    /// "Ana added it Dec 20", with Remove for her and the admins.
    private func added(_ free: ClubLibraryBook) -> some View {
        let day = Timestamp.short(free.createdAt)
        let who = free.addedBy.flatMap { $0 == model.me ? "You" : model.member($0)?.name }
        return HStack(spacing: 10) {
            Text(who.map { "\($0) added it \(day)" } ?? "Added \(day)").font(.footnote).foregroundStyle(Theme.inkMuted)
            Spacer(minLength: 8)
            if model.canRemove(free) {
                Button("Remove") { removing = true }
                    .buttonStyle(.smallPill)
                    .accessibilityLabel("Remove \(free.book.title) from the club library")
            }
        }
        .padding(.top, 12)
    }

    // MARK: Doing it

    private func download() {
        downloading = true
        UsageStats.storeOpened("gutenberg")
        Task {
            await perform($error) {
                guard let ebook = try await api.getACopy(bookId: bookId, usStorefront: false)?.freeEbook else {
                    throw FreeEbookDownloader.Failure.unavailable("Project Gutenberg")
                }
                openBook = try await FreeEbookDownloader.add(ebook, for: bookId, via: .club, shelf: shelf, library: library, api: api)
            }
            downloading = false
        }
    }

    private func start() {
        starting = true
        Task {
            await perform($error) { _ = try await api.shelve(bookId: bookId, via: .club) }
            await reload()
            starting = false
        }
    }

    private func remove() {
        Task {
            await perform($error) { try await model.remove(bookId) }
            if book == nil { dismiss() }
        }
    }

    private func reload() async {
        await shelf.refresh()
        await model.load()
    }
}

/// A way to open a book: what it is, where it is, and its button.
struct CopyRow<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder var action: Action
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the button goes under the words, which get the width.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(Theme.accent).rowTile().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(.caption).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .padding(.vertical, 10)
    }
}
