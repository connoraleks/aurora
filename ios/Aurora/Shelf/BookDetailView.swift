import SwiftUI

/// Where a book opens from anywhere a book id is all we have (search, a friend's bookcase,
/// a series, "More like this"): the one book page, whether or not it's in your library.
struct BookRouteView: View {
    let api: AuroraAPI
    let bookId: UUID

    var body: some View {
        BookDetailView(api: api, bookId: bookId)
    }
}

/// The book page, the same one for every book, in four cards. A compact header, then where
/// you are and what to do next (or, for a book that isn't in your library, a way to add it),
/// what the book is about (with what readers say folded in), your people, and "More":
/// quotes, shelves, chapters, the spoiler shield, where to get a copy and your reading log,
/// one row each. Adding the book changes the page in place. Matches the website's book page.
struct BookDetailView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let api: AuroraAPI
    /// Opened from your library: your copy of the book.
    private let openedEntryId: UUID?
    /// Opened from anywhere else: the book, in your library or not.
    private let openedBookId: UUID?
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.foldPosture) private var posture
    @Environment(DeepLinks.self) private var links
    @State private var model = BookPageModel()
    @State private var events: [ProgressEvent] = []
    @State private var comic: BookComic?
    @State private var series: BookSeries?
    /// For a trade: the single issues it collects and how many were read that way.
    @State private var collects: CollectsProgress?
    @State private var backdrop: UIImage?
    @State private var width: CGFloat = 0
    /// The ratings line in "About this book": a tap on the header's rating opens it.
    @State private var readersOpen = false
    /// Finish times in "With your people": open once you've finished it, until you say otherwise.
    @State private var timesOpen: Bool?
    /// Counts the taps on the pace note, which goes there.
    @State private var showsTimes = 0
    @State private var sheet: Sheet?
    @State private var openBook: LocalBook?
    @State private var confirmRemove = false
    /// Adding your own file for this book, and the menu of the ones already here.
    @State private var ownFile = OwnFileModel()
    /// "Recommend to a friend" in the share menu: opens the sheet on the Friends row.
    @State private var sharingWithFriends = false
    @State private var error: String?
    /// The catalog's record of a book that isn't in your library.
    @State private var catalogBook: BookSummary?
    @State private var catalogLoaded = false
    @State private var adding = false
    @State private var showsAlreadyRead = false
    /// This page is on its way out (the book was removed), so it isn't closed twice.
    @State private var leaving = false

    init(api: AuroraAPI, entryId: UUID) {
        self.api = api
        openedEntryId = entryId
        openedBookId = nil
    }

    init(api: AuroraAPI, bookId: UUID) {
        self.api = api
        openedEntryId = nil
        openedBookId = bookId
    }

    private enum Sheet: String, Identifiable {
        case review, log, finishDate, finishBy, cover, details, newShelf, sharePicture
        var id: String { rawValue }
    }

    private var entry: ShelfEntry? {
        if let openedEntryId { return shelf.entry(id: openedEntryId) }
        return openedBookId.flatMap { shelf.entry(bookId: $0) }
    }
    private var entryId: UUID? { entry?.id }
    private var bookId: UUID? { entry?.bookId ?? openedBookId }
    /// Opened on your copy of a book that isn't in your library anymore: removed on the
    /// website or another device, and then the app reopened on this page (LastPlace).
    private var copyIsGone: Bool { openedEntryId != nil && entry == nil && shelf.loadedAt != nil }
    /// Your library hasn't come in yet (a first launch, straight onto this page), so the book
    /// can't be called missing from it. A saved copy that has the book is answer enough.
    private var awaitsLibrary: Bool { entry == nil && shelf.loadedAt == nil }
    /// The EPUB or comic of this book on this device, and its audiobook: a book can have both.
    /// Tied to your copy, or (before the book is added) to the book.
    private var local: LocalBook? {
        if let entry { return library.readable(for: entry.id) }
        guard let openedBookId else { return nil }
        return library.books.first { $0.auroraBookId == openedBookId && !$0.isAudio }
    }
    private var audio: LocalBook? {
        if let entry { return library.audiobook(for: entry.id) }
        guard let openedBookId else { return nil }
        return library.books.first { $0.auroraBookId == openedBookId && $0.isAudio }
    }
    /// The cover from the file on this device, unless you chose cover art for your copy.
    private var deviceCover: UIImage? {
        if let entry { return library.entryCover(for: entry) }
        return local.flatMap(library.coverImage)
    }
    /// What the page shows: your copy when the book is in your library, else the catalog's record.
    private var pageBook: PageBook? {
        if let entry { return PageBook(entry: entry) }
        return catalogBook.map(PageBook.init(book:))
    }
    private var isIssue: Bool { comic?.kind == .issue }
    private var today: String { shelf.stats?.today ?? FinishDateSheet.localDay.string(from: Date()) }

    var body: some View {
        screenBody
            .usageScreen("Book")
    }

    @ViewBuilder private var screenBody: some View {
        ScrollViewReader { proxy in
            if case .laptop(let crease) = posture, let book = pageBook {
                laptopPage(book, crease: crease, proxy: proxy)
            } else {
                ScrollView {
                    // Wait for the width, so the page isn't built once narrow and again wide.
                    if let book = pageBook, width > 0 {
                        VStack(alignment: .leading, spacing: 0) {
                            page(book, proxy: proxy)
                            card(.moreLike, book)
                        }
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                            .padding(.bottom, 40)
                            .frame(maxWidth: 1180)
                            .frame(maxWidth: .infinity)
                    } else if entry == nil, catalogLoaded, catalogBook == nil {
                        ContentUnavailableView("Book not found", systemImage: "book.closed").padding(.top, 60)
                    } else if openedEntryId != nil, awaitsLibrary, let failure = shelf.error {
                        TryAgainView(message: failure) { await shelf.load() }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    } else if awaitsLibrary || (entry == nil && openedBookId != nil) {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    } else {
                        // An empty scroll view has no width to report, so the page would never appear.
                        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        // Pull down for the latest, as on every other screen: your place and log, and what
        // friends, clubs and the catalogs say about the book. In a task of its own: the shelf
        // refresh redraws this page, which cancels the pull's own task, and a canceled load
        // came back empty ("None of your friends or clubs have this one yet").
        .refreshable { await Task { await reload() }.value }
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let entry {
                    moreMenu(entry)
                        .columnToolbarMeasured("book-more")
                } else if bookId != nil {
                    Menu {
                        Group { shareItems }.columnMenuItems()
                    } label: {
                        Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("Share")
                    .columnToolbarMeasured("book-share")
                }
            }
        }
        // Opened from a notification or a link, this may be the first page to ask for your library.
        .task { if shelf.loadedAt == nil { await shelf.load() } }
        .task(id: bookId) {
            guard let bookId else { return }
            async let page: Void = model.load(api: api, bookId: bookId)
            if entry == nil {
                catalogBook = try? await api.book(bookId)
                catalogLoaded = true
            }
            await loadFacts(bookId)
            if let image = deviceCover {
                backdrop = image
            } else if let url = pageBook?.coverURL {
                backdrop = await CoverLoader.image(for: url)
            }
            await page
        }
        // The log reloads whenever the shelf does (after logging, finishing, undoing, adding).
        .task(id: "\(shelf.version)|\(entryId?.uuidString ?? "")") {
            guard let entryId else {
                events = []
                return
            }
            events = (try? await api.progressEvents(shelfEntryId: entryId)) ?? events
        }
        // Finishing it, or starting it again, changes the finish times and your speed.
        .task(id: "\(shelf.version)|\(bookId?.uuidString ?? "")|\(entry?.status ?? "")") {
            guard let bookId else { return }
            await model.loadTimes(api: api, bookId: bookId, finished: entry?.status == "finished")
        }
        // A move taken back changes where you are among the readers of this book.
        .onChange(of: ShelfUndo.shared.undone) {
            guard let bookId else { return }
            Task { await model.reloadPeople(api: api, bookId: bookId) }
        }
        // A friend's copy asked for on the page over this one, or given back here.
        .onChange(of: shelf.borrowing) {
            guard let bookId else { return }
            Task { await model.loadBorrowOffers(api: api, bookId: bookId) }
        }
        // Nothing to show of a copy that's gone: back to where the page was opened from.
        .onChange(of: copyIsGone, initial: true) { _, gone in
            guard gone, !leaving else { return }
            leaving = true
            dismiss()
        }
        .sheet(item: $sheet) { which in
            if let entry { sheetContent(which, entry) }
        }
        .sheet(isPresented: $showsAlreadyRead) {
            if let bookId {
                AlreadyReadSheet(api: api, bookId: bookId, title: pageBook?.title ?? "it") { await shelf.refresh() }
            }
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
                .onDisappear { Task { await shelf.refresh() } }
        }
        .screenConfirmation("Remove this book from your library?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { remove() }
        } message: {
            Text("Its progress history, rating and review go too. Books on this \(DeviceName.casual) stay in the reader.")
        }
        .ownFiles(ownFile, entry: entry, api: api)
        .errorAlert($error)
    }

    private func reload() async {
        // The shelf first: the reading log follows `shelf.version` by itself.
        await shelf.refresh()
        guard let bookId else { return }
        if entry == nil, let fresh = try? await api.book(bookId) { catalogBook = fresh }
        await model.load(api: api, bookId: bookId, force: true)
    }

    // MARK: Layout

    private enum Card { case state, borrowed, about, copy, people, comic, more, moreLike }

    /// One card of the page. Every card goes through here, because each has to be boxed: with
    /// all of them inside the page's own value, building it ran an iPhone out of stack (`boxed`).
    private func card(_ card: Card, _ book: PageBook) -> AnyView {
        switch card {
        case .state: stateCard(book).boxed()
        case .borrowed: borrowedCard(book).boxed()
        case .about: aboutCard(book).boxed()
        case .copy: getCopyCard(book).boxed()
        case .people: peopleCard(book).boxed()
        case .comic: comicCard(book).boxed()
        case .more: moreCard(book).boxed()
        case .moreLike: moreLike(book).boxed()
        }
    }

    /// Half open like a laptop: the book and what it's about on the top half, and where you
    /// are with it (Continue, Log progress) and everything else below the crease, so no
    /// button lands on the fold. Each half scrolls on its own.
    private func laptopPage(_ book: PageBook, crease: CGRect, proxy: ScrollViewProxy) -> some View {
        CreaseSplit(crease: crease) {
            ScrollView {
                VStack(spacing: 16) {
                    hero(book, proxy: proxy, wide: false)
                    card(.about, book)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        } second: {
            ScrollView {
                VStack(spacing: 16) {
                    card(.state, book)
                    card(.borrowed, book)
                    card(.copy, book)
                    card(.people, book)
                    card(.comic, book)
                    card(.more, book)
                    card(.moreLike, book)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
        }
    }

    /// "More like this" and "More by <author>" at the foot of the page (not for comics).
    @ViewBuilder
    private func moreLike(_ book: PageBook) -> some View {
        if comic == nil {
            DiscoverSection(api: api, like: MoreLikeRef(bookId: book.id, title: book.title, authors: book.authors), embedded: true)
                .padding(.top, 32)
        }
    }

    /// The header and where you are with the book, then what it's about before anything
    /// else, so nobody scrolls past other cards to find the summary.
    @ViewBuilder
    private func page(_ book: PageBook, proxy: ScrollViewProxy) -> some View {
        switch BookPageLayout(width: width, largeText: typeSize.isAccessibilitySize) {
        case .single:
            VStack(spacing: 16) {
                hero(book, proxy: proxy, wide: false)
                card(.state, book)
                card(.borrowed, book)
                allCards(book)
            }
        case .twoCards:
            VStack(spacing: 16) {
                hero(book, proxy: proxy, wide: true)
                card(.state, book)
                card(.borrowed, book)
                cardColumns(book)
            }
        case .sideBySide(let twoCards):
            // Half open like a book, the gutter between the two sides sits on the crease.
            PageColumns {
                VStack(spacing: 16) {
                    hero(book, proxy: proxy, wide: false)
                    card(.state, book)
                    card(.borrowed, book)
                    // With one column of cards beside the header (the unfolded Duo held
                    // sideways), "More" goes under the progress card: the two sides come out
                    // about the same height, so the left half isn't empty as you scroll.
                    if !twoCards { card(.more, book) }
                }
            } trailing: {
                if twoCards {
                    cardColumns(book)
                } else {
                    VStack(spacing: 16) {
                        card(.about, book)
                        card(.copy, book)
                        card(.people, book)
                        card(.comic, book)
                    }
                }
            }
        }
    }

    /// The cards in reading order, for one column.
    @ViewBuilder
    private func allCards(_ book: PageBook) -> some View {
        card(.about, book)
        card(.copy, book)
        card(.people, book)
        card(.comic, book)
        card(.more, book)
    }

    /// The same cards dealt into two columns, keeping that order within each. "More" goes
    /// under whichever column is shorter: beside the summary, unless "Get a copy" is there.
    private func cardColumns(_ book: PageBook) -> some View {
        let copyCard = showsCopyCard(book)
        return HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 16) {
                card(.about, book)
                if copyCard { card(.copy, book) } else { card(.more, book) }
            }
            .frame(maxWidth: .infinity)
            .keepsOwnHeight()
            VStack(spacing: 16) {
                card(.people, book)
                card(.comic, book)
                if copyCard { card(.more, book) }
            }
            .frame(maxWidth: .infinity)
            .keepsOwnHeight()
        }
    }

    // MARK: Header

    private func hero(_ book: PageBook, proxy: ScrollViewProxy, wide: Bool) -> some View {
        BookPageHero(
            title: book.title,
            authors: book.authors,
            // Cover art the reader chose beats the EPUB's own cover.
            coverImage: deviceCover,
            coverURL: book.coverURL,
            kindLabel: comic?.kind.label,
            model: model,
            wide: wide,
            // Choosing cover art is for your own copy.
            onCover: book.entry == nil ? nil : { sheet = .cover },
            onRating: {
                readersOpen = true
                Motion.run { proxy.scrollTo("readers", anchor: .top) }
            },
            onPeople: { Motion.run { proxy.scrollTo("people", anchor: .top) } },
            tags: book.entry.map { shelf.tags.tags(on: $0.id) } ?? [],
            onTag: openTag,
            isPrivate: book.entry.map { shelf.privateCopies.contains($0.id) } ?? false
        )
        .padding(.bottom, 4)
        // From the pace note under your progress.
        .onChange(of: showsTimes) { Motion.run { proxy.scrollTo("finish-times", anchor: .top) } }
    }

    private var webURL: URL {
        AppConfig.webURL.appending(path: "books/\(bookId?.uuidString.lowercased() ?? "")")
    }

    /// The two ways to share the book, as in the website's Share menu: to a friend here in
    /// Book Worms, or its link anywhere else.
    @ViewBuilder private var shareItems: some View {
        Button("Recommend to a friend", systemImage: "paperplane") { sharingWithFriends = true }
        ShareLink(item: webURL) { Label("Share link", systemImage: "square.and.arrow.up") }
    }

    private var canSetComicKind: Bool {
        guard let comic else { return true }
        return comic.metronSeriesId == nil && comic.addedByMe
    }

    /// "Start timer": times a sitting with this book however it's being read; the clock then
    /// shows above the tabs and on the Lock Screen. Hidden while it's timing this book.
    @ViewBuilder
    private func timerButton(_ entry: ShelfEntry) -> some View {
        let store = ReadingTimerStore.shared
        if store.timer?.userBookId != entry.id {
            Button {
                Haptics.tap()
                Task { await store.start(entry) }
            } label: {
                Label(ReadingTimer.Words.start, systemImage: "timer")
            }
            .buttonStyle(.smallPill)
            .accessibilityHint(store.timer == nil ? "Times your reading" : "Stops the timer on your other book")
        }
    }

    private func moreMenu(_ entry: ShelfEntry) -> some View {
        let done = entry.status == "finished" || entry.status == "did_not_finish"
        // The status is changed from the pill on the page (statusMenu), not here as well:
        // with both, this menu ran past the bottom of a folded Duo.
        return Menu {
            Group {
                Section {
                    if done {
                        Button("Log progress", systemImage: "plus") { sheet = .log }
                    }
                    if !showsReview(entry) {
                        Button("Rate or review", systemImage: "star") { sheet = .review }
                    }
                    Button("Edit details", systemImage: "pencil") { sheet = .details }
                }
                Section {
                    shareItems
                    Button("Remove from library", systemImage: "trash", role: .destructive) { confirmRemove = true }
                }
            }
            .columnMenuItems()
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
        }
        .accessibilityLabel("More")
    }

    // MARK: Where you are

    /// Where you are with the book, or for a book that isn't in your library, a way to add it.
    @ViewBuilder
    private func stateCard(_ book: PageBook) -> some View {
        if let entry = book.entry {
            statePanel(entry)
        } else if awaitsLibrary {
            Group {
                if let failure = shelf.error {
                    TryAgainView(message: failure) { await shelf.load() }
                } else {
                    ProgressView().padding(24).accessibilityLabel("Looking for it in your library")
                }
            }
            .frame(maxWidth: .infinity)
            .glassPanel()
        } else {
            addCard
        }
    }

    /// Whose it is and when it goes back, while the copy you have is a friend's.
    @ViewBuilder
    private func borrowedCard(_ book: PageBook) -> some View {
        if let loan = shelf.borrowed(bookId: book.id) {
            BorrowedCard(api: api, loan: loan, today: today)
        }
    }

    /// Want to read, reading now, or already read, for a book that isn't in your library yet.
    private var addCard: some View {
        VStack(spacing: 12) {
            addButtons.disabled(adding)
            Text("Add it to log your progress, however you're reading it, or to your history if you've already read it.")
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .glassPanel()
    }

    /// One row when there's room; on the folded Duo the first two share a row over a wide third.
    private var addButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Button("Want to read") { add("want_to_read") }.buttonStyle(.pill)
                Button("Reading now") { add("reading") }.buttonStyle(.pillSecondary)
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondary)
            }
            VStack(spacing: 10) {
                BookButtonPair {
                    Button("Want to read") { add("want_to_read") }.buttonStyle(.pillWide)
                } second: {
                    Button("Reading now") { add("reading") }.buttonStyle(.pillSecondaryWide)
                }
                Button("Already read") { showsAlreadyRead = true }.buttonStyle(.pillSecondaryWide)
            }
            .frame(maxWidth: 400)
        }
    }

    /// Every book gets the same logging, however it's read: in the app, an audiobook, or a
    /// paper copy. Reading in the app only adds Continue.
    private func statePanel(_ entry: ShelfEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch entry.status {
            case "reading": readingState(entry).boxed()
            case "want_to_read": wantState(entry).boxed()
            default: doneState(entry).boxed()
            }
            // Your own pages an hour: nobody else sees it, and a comic's pages don't compare.
            if entry.status == "finished", comic == nil, !model.speeds.isEmpty {
                RowDivider()
                BookSpeedLines(speeds: model.speeds).boxed()
            }
            if showsReview(entry) {
                RowDivider()
                reviewPanel(entry).boxed()
            }
            actions(entry).boxed()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func showsReview(_ entry: ShelfEntry) -> Bool {
        entry.status == "finished" || entry.status == "did_not_finish" || entry.rating != nil || entry.review != nil
    }

    /// "Page 120 of 310", "2h 14m of 8h 2m", or just "read".
    private func place(_ entry: ShelfEntry) -> String {
        let last = events.first
        let totalPages = entry.totalPages ?? model.details?.pageCount
        let totalSeconds = entry.totalSeconds ?? model.details?.audioSeconds
        if let page = last?.page, let totalPages, totalPages > 0 { return "Page \(page) of \(totalPages)" }
        if let seconds = last?.positionSeconds, let totalSeconds, totalSeconds > 0 {
            return "\(LogProgressSheet.hmWords(seconds)) of \(LogProgressSheet.hmWords(totalSeconds))"
        }
        return entry.format == "audiobook" ? "listened" : "read"
    }

    private func meetingNote(_ entry: ShelfEntry) -> String? {
        guard entry.status == "reading", let stats = shelf.stats, let estimate = stats.estimate(for: entry.id),
              let date = model.nextMeeting?.date else { return nil }
        return BookPageCopy.meetingNote(
            percentPerDay: estimate.percentPerDay, percent: entry.progressPercent, today: stats.today,
            meeting: date, timeZone: TimeZone(identifier: stats.timeZone) ?? .current
        )
    }

    private func readingState(_ entry: ShelfEntry) -> some View {
        let estimate = shelf.stats?.estimate(for: entry.id)
        return VStack(alignment: .leading, spacing: 10) {
            // The status pill sits on the big number's line, not above it.
            // With large text the pill drops under the number rather than squeezing the page line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    progressFigure(entry)
                    Spacer(minLength: 0)
                    statusMenu(entry)
                }
                VStack(alignment: .leading, spacing: 10) {
                    progressFigure(entry)
                    statusMenu(entry)
                }
            }
            AuroraProgressBar(fraction: entry.progressPercent / 100, height: 7)
            courseLines(entry, estimate)
            if let note = FinishTimes.paceNote(model.finishTimes, me: model.me) {
                PaceNoteRow(text: note.text, who: note.who) {
                    timesOpen = true
                    showsTimes += 1
                }
            }
            // The next club meeting, and where you'll be by then, is in "With your people".
        }
    }

    /// "Day 5, on course for 9 days", over what's left and when you'd be done.
    @ViewBuilder
    private func courseLines(_ entry: ShelfEntry, _ estimate: ReadingStats.FinishEstimate?) -> some View {
        let course = isIssue ? nil : FinishTimes.courseLine(startedOn: entry.startedOn, finishOn: estimate?.finishDate, today: today)
        let left = estimate.map { Text(estimateLine($0, entry)).font(.footnote).foregroundStyle(Theme.inkMuted) }
        if let course {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                FinishFlag()
                VStack(alignment: .leading, spacing: 2) {
                    Text(course).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    left
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        } else {
            left
        }
    }

    private func progressFigure(_ entry: ShelfEntry) -> some View {
        // At accessibility sizes: "41%", then the page line under it (the pill follows below).
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(Percent.text(entry.progressPercent))
                .font(Theme.display(38))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                // The number never breaks ("41" / "%"); the page line wraps instead.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .rollsNumber(Percent.whole(entry.progressPercent))
            Text(place(entry)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
        }
        .accessibilityElement(children: .combine)
    }

    /// The day the reader wants to finish it by, if they picked one.
    private func ownFinishGoal(_ entry: ShelfEntry) -> FinishGoal? {
        shelf.stats?.finishGoals?.first { $0.userBookId == entry.id && $0.club == nil }
    }

    private func estimateLine(_ estimate: ReadingStats.FinishEstimate, _ entry: ShelfEntry) -> String {
        // With a day picked, what that takes instead of when you'd finish at your pace.
        if let goal = ownFinishGoal(entry), let plan = FinishPlan(entry.planCopy, finishBy: goal.finishBy, today: today, average: nil) {
            return "\(estimate.remaining) · \(plan.perDayText) to finish by \(FinishPlan.date(goal.finishBy, today: today))"
        }
        if let finish = estimate.finishText(today: today) { return "\(estimate.remaining) · \(finish)" }
        return estimate.percentPerDay == nil
            ? "\(estimate.remaining) · log a couple of times to see when you'll finish"
            : estimate.remaining
    }

    private func wantState(_ entry: ShelfEntry) -> some View {
        AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))) {
            VStack(alignment: .leading, spacing: 2) {
                Text("On your list").font(Theme.display(20)).foregroundStyle(Theme.ink)
                Text(entry.progressPercent >= 1
                    ? "\(Percent.whole(entry.progressPercent))% \(entry.format == "audiobook" ? "listened" : "read") so far."
                    : "Start it whenever you're ready.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            statusMenu(entry)
        }
    }

    private func doneState(_ entry: ShelfEntry) -> some View {
        let finished = entry.status == "finished"
        let percent = Percent.whole(entry.progressPercent)
        let days = events.compactMap { Timestamp.date($0.createdAt) }.map { FinishDateSheet.localDay.string(from: $0) }
        let lines = FinishTimes.finishedLines(startedOn: entry.startedOn, finishedOn: entry.finishedOn, eventDays: days, today: today)
        let title = finished
            ? (isIssue ? lines.title.replacingOccurrences(of: "Finished", with: "Read") : lines.title)
            : "Didn't finish"
        let detail = finished
            ? (lines.detail ?? (isIssue ? "In your read comics" : "In your read books"))
            : (percent > 0 ? "Stopped at \(percent)%" : "Set aside")
        // The detail line sits under the whole row, so the status menu never squeezes it onto two lines.
        let ax = typeSize.isAccessibilitySize
        let mark = Image(systemName: finished ? "checkmark" : "minus")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(finished ? Theme.success : Theme.inkMuted)
            .frame(width: 36, height: 36)
            .background(Circle().fill(finished ? Theme.success.opacity(0.16) : Theme.surfaceSunken))
            .accessibilityHidden(true)
        let heading = Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink)
        return VStack(alignment: .leading, spacing: ax ? 8 : 2) {
            if ax {
                // At accessibility sizes: the mark, then the title on its own lines, then the
                // pill. Side by side the title was squeezed into a one-letter column.
                mark
                heading
                Text(detail).font(.subheadline).foregroundStyle(Theme.inkMuted)
                statusMenu(entry)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    mark
                    heading
                    Spacer(minLength: 0)
                    statusMenu(entry)
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .padding(.leading, 48)
            }
            // A private book stays off share pictures.
            if finished && !shelf.privateCopies.contains(entry.id) {
                Button { sheet = .sharePicture } label: { Label("Share as picture", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.smallPill)
                    .padding(.leading, ax ? 0 : 48)
                    .padding(.top, 8)
            }
        }
    }

    /// The status is also where you change it: finished, want to read, didn't finish.
    private func statusMenu(_ entry: ShelfEntry) -> some View {
        Menu {
            statusButtons(entry)
        } label: {
            HStack(spacing: 4) {
                Text(statusLabel(entry.status))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().stroke(Theme.line))
            .onCard()
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .padding(.vertical, -6)
        }
        .accessibilityLabel("Status: \(statusLabel(entry.status))")
        .accessibilityHint("Changes the status")
    }

    @ViewBuilder
    private func statusButtons(_ entry: ShelfEntry) -> some View {
        let done = entry.status == "finished" || entry.status == "did_not_finish"
        if entry.status != "reading" {
            Button(done ? "Reading it again" : "Reading now") { setStatus(entry, "reading") }
        }
        if entry.status != "want_to_read" {
            Button("Want to read") { setStatus(entry, "want_to_read") }
        }
        if entry.status == "finished" {
            Button("Change finish date…") { sheet = .finishDate }
        } else {
            Button(isIssue ? "Read it today" : "Finished it today") { finishToday(entry) }
            Button(isIssue ? "Read it before…" : "Finished it before…") { sheet = .finishDate }
        }
        if entry.status != "did_not_finish" {
            Button("Didn't finish") { setStatus(entry, "did_not_finish") }
        }
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "want_to_read": return "Want to read"
        case "reading": return "Reading"
        case "finished": return isIssue ? "Read" : "Finished"
        case "did_not_finish": return "Didn't finish"
        default: return status
        }
    }

    /// Stars that save on a tap, and the way into the full review.
    private func reviewPanel(_ entry: ShelfEntry) -> some View {
        let tags = entry.moods + [entry.pace.map { "\($0) pace" }].compactMap { $0 }
        let label = entry.status == "finished" ? "Your rating" : "Rate it so far"
        let stars = QuickRateStars(rating: entry.rating) { rate(entry, $0) }
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    stars
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                    stars
                }
            }
            if !tags.isEmpty {
                Text(tags.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkFaint)
            }
            if let text = entry.review, !text.isEmpty {
                Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(3)
            }
            Button(entry.review != nil || !tags.isEmpty ? "Edit review" : "Write a review") { sheet = .review }
                .buttonStyle(.smallPill)
        }
    }

    @ViewBuilder
    private func actions(_ entry: ShelfEntry) -> some View {
        switch entry.status {
        case "reading":
            VStack(spacing: 10) {
                if let local, let audio {
                    // On this device both ways: read or listen, each picking up where the other
                    // stopped, and logging by hand keeps its own button.
                    VStack(spacing: 10) {
                        BookButtonPair {
                            openButton(local, title: "Read", symbol: "book.fill", accessibilityLabel: "Continue reading")
                        } second: {
                            openButton(audio, title: "Listen", accessibilityLabel: "Continue listening", secondary: true)
                        }
                        Button("Log progress") { sheet = .log }.buttonStyle(.pillSecondaryWide)
                    }
                } else {
                    // Two buttons, one row. With the book on this device they are Continue (or
                    // Listen) and Log progress, and finishing is in the status menu above and on
                    // the log sheet.
                    BookButtonPair {
                        if let local {
                            openButton(local, title: "Continue", accessibilityLabel: "Continue reading")
                        } else if let audio {
                            openButton(audio, title: "Listen", accessibilityLabel: "Continue listening")
                        } else {
                            Button("Log progress") { sheet = .log }.buttonStyle(.pillWide)
                        }
                    } second: {
                        if local != nil || audio != nil {
                            Button("Log progress") { sheet = .log }.buttonStyle(.pillSecondaryWide)
                        } else {
                            Button(isIssue ? "I read it" : "I finished it") { finishToday(entry) }
                                .buttonStyle(.pillSecondaryWide)
                        }
                    }
                }
                smallActions(entry)
            }
        case "want_to_read":
            VStack(spacing: 10) {
                BookButtonPair {
                    if let local {
                        openButton(local, title: entry.progressPercent >= 1 ? "Continue reading" : "Start reading")
                    } else if let audio {
                        openButton(audio, title: entry.progressPercent >= 1 ? "Continue listening" : "Start listening")
                    } else if isIssue {
                        // Most issues are read in one sitting: one tap, as well as the usual logging.
                        Button("I read it") { finishToday(entry) }.buttonStyle(.pillWide)
                    } else {
                        Button("Start reading") { setStatus(entry, "reading") }.buttonStyle(.pillWide)
                    }
                } second: {
                    Button("Log progress") { sheet = .log }.buttonStyle(.pillSecondaryWide)
                }
                if local != nil, let audio {
                    openButton(audio, title: "Listen", accessibilityLabel: "Listen to the audiobook", secondary: true)
                }
                if local == nil, audio == nil { AddOwnFileButton(model: ownFile, entry: entry, api: api) }
            }
        default:
            if local != nil || audio != nil {
                BookButtonPair {
                    if let local {
                        Button { openBook = local } label: {
                            Label("Open the book", systemImage: "book")
                        }
                        .buttonStyle(.pillSecondaryWide)
                    }
                } second: {
                    if let audio {
                        openButton(audio, title: "Listen", accessibilityLabel: "Listen to the audiobook", secondary: true)
                    }
                }
            }
        }
    }

    /// Under the two main buttons while you're reading: time a sitting, and until the book is
    /// on this device, add your own file of it.
    @ViewBuilder
    private func smallActions(_ entry: ShelfEntry) -> some View {
        let addsFile = local == nil && audio == nil
        let timing = ReadingTimerStore.shared.timer?.userBookId == entry.id
        if addsFile, !isIssue, !timing {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    timerButton(entry)
                    AddOwnFileButton(model: ownFile, entry: entry, api: api)
                }
                VStack(spacing: 10) {
                    timerButton(entry)
                    AddOwnFileButton(model: ownFile, entry: entry, api: api)
                }
            }
        } else if addsFile {
            AddOwnFileButton(model: ownFile, entry: entry, api: api)
        } else if !isIssue {
            timerButton(entry)
        }
    }

    /// Opens the file on this device: the reader for a book or comic, the player for an audiobook.
    private func openButton(_ file: LocalBook, title: String, symbol: String? = nil, accessibilityLabel: String? = nil, secondary: Bool = false) -> some View {
        Button { openBook = file } label: {
            Label(title, systemImage: symbol ?? (file.isAudio ? "headphones" : "play.fill"))
        }
        .buttonStyle(PillButtonStyle(kind: secondary ? .secondary : .primary, fullWidth: true))
        .accessibilityLabel(accessibilityLabel ?? title)
    }

    // MARK: Cards

    private func peopleCard(_ book: PageBook) -> some View {
        BookPeopleCard(
            api: api, bookId: book.id, model: model,
            viewerName: shelf.displayName, viewerAvatar: shelf.avatarUrl,
            meetingNote: book.entry.flatMap(meetingNote),
            timesOpen: Binding { timesOpen ?? (book.entry?.status == "finished") } set: { timesOpen = $0 }
        )
        .id("people")
    }

    @ViewBuilder
    private func aboutCard(_ book: PageBook) -> some View {
        if let details = model.details, details.hasAbout || model.ratings?.isEmpty == false {
            BookAboutCard(details: details, ratings: model.ratings, series: series, collects: collects, readersOpen: $readersOpen)
        } else {
            // No description or ratings to show: the series (and a trade's issues) still get their line.
            VStack(alignment: .leading, spacing: 8) {
                SeriesLineView(series: series)
                if let collects { CollectsLine(collects: collects) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Catching up on a run, for an issue of a series Metron knows. What kind of comic a
    /// book is lives in Edit details, in the ••• menu.
    @ViewBuilder
    private func comicCard(_ book: PageBook) -> some View {
        if let entry = book.entry, let comic, comic.metronSeriesId != nil, comic.kind == .issue {
            ComicPanel(api: api, bookId: entry.bookId, comic: comic) {
                await reloadComic(entry)
            }
        }
    }

    /// Where to get the book, on every book page but a comic's, whatever you've done with it:
    /// a copy to keep or give is worth buying after reading it too. With the ebook already on
    /// this device, the free download isn't offered again; the stores still are.
    private var copies: GetACopy? {
        guard comic == nil, let card = model.copies else { return nil }
        if local == nil { return card }
        return card.withoutFreeEbook()
    }

    /// Anything for "Get a copy": stores, a free edition, or a friend who would lend theirs
    /// (all a comic has).
    private var hasCopies: Bool { copies != nil || !model.borrowOffers.isEmpty }

    /// A book you don't have yet (not in your library, or still on your list) gets a short
    /// card right under what it's about; once you're reading it or have read it, "Get a copy"
    /// is a row of "More".
    private func showsCopyCard(_ book: PageBook) -> Bool {
        (book.entry == nil || book.entry?.status == "want_to_read") && hasCopies
    }

    @ViewBuilder
    private func getCopyCard(_ book: PageBook) -> some View {
        if showsCopyCard(book) {
            GetACopyCard(card: copies, offers: model.borrowOffers, style: .short) { try await addFreeEbook($0, for: book.id) }
        }
    }

    /// Downloads the free ebook and ties it to this book, so the page offers "Start reading".
    private func addFreeEbook(_ ebook: GetACopy.FreeEbook, for bookId: UUID) async throws {
        _ = try await FreeEbookDownloader.add(ebook, for: bookId, via: .bookPage, shelf: shelf, library: library, api: api)
    }

    // MARK: More

    /// Everything else about the book and your copy of it, one row each. Cover art is on the
    /// cover's pencil and in the ••• menu. Before the book is added, quotes (from a paper copy,
    /// say) and notes from friends; shelves, chapters and the log come with adding it.
    @ViewBuilder
    private func moreCard(_ book: PageBook) -> some View {
        if let entry = book.entry {
            moreCard(entry)
        } else {
            BookMoreCard {
                BookQuotesRow(
                    api: api, bookId: book.id, title: book.title, authors: book.authors,
                    totalPages: model.details?.pageCount, filterProfanity: model.filterProfanity,
                    coverUrl: book.coverUrl, clubs: model.clubs
                )
                .id("quotes")
                BookHighlightsRow(api: api, bookId: book.id, title: book.title, authors: book.authors)
                BookFriendsRow(api: api, bookId: book.id, title: book.title, filterProfanity: model.filterProfanity, sharing: $sharingWithFriends)
            }
        }
    }

    private func moreCard(_ entry: ShelfEntry) -> some View {
        BookMoreCard {
            wordsRows(entry).boxed()
            placeRows(entry).boxed()
            copyRows(entry).boxed()
        }
    }

    /// Quotes, highlights and what friends left for you.
    @ViewBuilder
    private func wordsRows(_ entry: ShelfEntry) -> some View {
        quotesRow(entry)
        // Highlights made in the reader show when it closes (the shelf reloads then).
        BookHighlightsRow(api: api, bookId: entry.bookId, title: entry.book.title, authors: entry.book.authors, version: shelf.version)
        BookFriendsRow(
            api: api, bookId: entry.bookId, title: entry.book.title,
            startPercent: entry.status == "finished" ? 100 : (entry.status == "reading" || entry.progressPercent > 0 ? entry.progressPercent : nil),
            filterProfanity: model.filterProfanity,
            // A note may open when progress is logged (the shelf reloads then).
            version: shelf.version,
            sharing: $sharingWithFriends
        )
    }

    /// Where the book sits in your library, and how you mean to read it.
    @ViewBuilder
    private func placeRows(_ entry: ShelfEntry) -> some View {
        shelvesRow(entry)
        LendRow(api: api, entry: entry, today: today)
        // Older websites send no finish dates, and could not save one.
        if entry.canHaveFinishDate, shelf.stats?.finishGoals != nil {
            BookMoreSheetRow(
                icon: "flag", label: "Finish by",
                value: ownFinishGoal(entry).map { FinishPlan.date($0.finishBy, today: today) } ?? "Pick a day"
            ) { sheet = .finishBy }
        }
        BookTagsRow(tags: shelf.tags.tags(on: entry.id), mine: shelf.tags.all, add: { addTag($0, entry) }, remove: { removeTag($0, entry) }, open: openTag)
        BookMoreLinkRow(icon: "list.bullet", label: "Chapters", value: "Pages and audio") {
            BookChaptersScreen(api: api, entry: entry)
        }
    }

    /// The switches on your copy, its files, and its reading log.
    @ViewBuilder
    private func copyRows(_ entry: ShelfEntry) -> some View {
        BookMoreToggleRow(
            icon: "lock",
            label: "Private",
            note: shelf.privateCopies.contains(entry.id)
                ? "On. Only you see this book: friends, clubs, feeds and pictures don't. It still counts in your stats."
                : "Off. Friends and clubmates who can see your library see this book.",
            isOn: Binding(get: { shelf.privateCopies.contains(entry.id) }, set: { setPrivate(entry, $0) })
        )
        BookMoreToggleRow(
            icon: "shield",
            label: "Spoiler shield",
            note: entry.spoilerShield
                ? "On. Club discussion past your place stays hidden."
                : "Off. You see all club discussion, even what's ahead.",
            isOn: Binding(get: { entry.spoilerShield }, set: { setSpoilerShield(entry, $0) })
        )
        if entry.status != "want_to_read", hasCopies {
            GetACopyCard(card: copies, offers: model.borrowOffers, style: .row) { try await addFreeEbook($0, for: entry.bookId) }
        }
        // Before then, "Add your file" is by the main buttons.
        if local != nil || audio != nil || entry.status == "finished" || entry.status == "did_not_finish" {
            BookFilesRow(model: ownFile, entry: entry, api: api)
        }
        BookReadingLogRow(events: events, startedOn: entry.startedOn, today: today) { undo($0) }
    }

    /// The reader's saved quotes from this book, then their friends' and clubmates'.
    private func quotesRow(_ entry: ShelfEntry) -> some View {
        BookQuotesRow(
            api: api, bookId: entry.bookId, title: entry.book.title, authors: entry.book.authors,
            totalPages: entry.totalPages ?? model.details?.pageCount,
            startPercent: entry.status == "reading" ? entry.progressPercent : nil,
            filterProfanity: model.filterProfanity,
            // Quotes saved in the reader show when it closes (the shelf reloads then).
            version: shelf.version,
            coverUrl: entry.coverUrl,
            clubs: model.clubs
        )
        .id("quotes")
    }

    /// Closed, the row names the shelves the book is on; open, each shelf is a tap on or off.
    private func shelvesRow(_ entry: ShelfEntry) -> some View {
        let names = shelf.collections.filter { $0.entryIds.contains(entry.id) }.map(\.name)
        return BookMoreRow(icon: "books.vertical", label: "Shelves", value: names.isEmpty ? "Add to a shelf" : names.joined(separator: ", ")) {
            if shelf.collections.isEmpty {
                Text("Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 8) {
                ForEach(shelf.collections) { collection in
                    let on = collection.entryIds.contains(entry.id)
                    Button {
                        toggle(collection, on: !on, entry)
                    } label: {
                        Label(collection.name, systemImage: on ? "checkmark" : "plus")
                    }
                    .buttonStyle(.smallPill(selected: on))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(on ? "Takes the book off this shelf" : "Puts the book on this shelf")
                }
                Button { sheet = .newShelf } label: { Label("New shelf", systemImage: "rectangle.stack.badge.plus") }
                    .buttonStyle(.smallPill)
            }
        }
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetContent(_ which: Sheet, _ entry: ShelfEntry) -> some View {
        switch which {
        case .review:
            ReviewSheet(
                api: api,
                entry: entry,
                onSaved: {
                    await shelf.refresh()
                    // Ratings come from the website: the sheet must not wait on them.
                    Task { await model.reloadPeople(api: api, bookId: entry.bookId) }
                },
                // "Never read it?" only makes sense for a book marked read.
                onRemoveBook: entry.status == "finished" ? { confirmRemove = true } : nil
            )
        case .log:
            // Timing this book: the time read is filled in, and saving ends the timer.
            let timer = ReadingTimerStore.shared.timer.flatMap { $0.userBookId == entry.id ? $0 : nil }
            LogProgressSheet(
                api: api, entry: entry, via: timer == nil ? .bookPage : .timer, timing: timer != nil,
                timedMinutes: timer.flatMap { ReadingTimer.minutes(elapsedSeconds: $0.elapsedSeconds()) }
            ) {
                if timer != nil { await ReadingTimerStore.shared.discard() }
                await shelf.refresh()
                Task { await model.reloadPeople(api: api, bookId: entry.bookId) }
            }
        case .finishDate:
            FinishDateSheet(api: api, entry: entry) { await shelf.refresh() }
        case .finishBy:
            FinishBySheet(api: api, entry: entry, goal: ownFinishGoal(entry), today: today, average: shelf.stats?.dailyAverage) {
                await shelf.refreshEverything()
            }
        case .sharePicture:
            ShareCardSheet(api: api, request: ShareCard.Request(.finished(bookId: entry.bookId, title: entry.book.title)))
        case .details:
            BookDetailsSheet(
                api: api, entry: entry, comic: comic, canSetComicKind: canSetComicKind,
                deviceCover: deviceCover
            ) {
                coverPicker(entry)
            } onSaved: { kindChanged in
                if kindChanged { await reloadComic(entry) } else { await shelf.refresh() }
            }
        case .cover:
            coverPicker(entry)
        case .newShelf:
            ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                try await api.createCollection(name: name, entryId: entry.id)
                await shelf.reloadCollections()
            }
        }
    }

    private func coverPicker(_ entry: ShelfEntry) -> some View {
        CoverPickerSheet(api: api, bookId: entry.bookId, title: entry.book.title,
                         onPicked: { shelf.setOwnCover(bookId: entry.bookId, url: $0) },
                         file: library.fileCover(for: entry)) {
            await shelf.refresh()
            if let url = shelf.entry(id: entry.id)?.coverUrl.flatMap(URL.init) {
                backdrop = await CoverLoader.image(for: url)
            }
        }
    }

    // MARK: Actions

    private func reloadComic(_ entry: ShelfEntry) async {
        await shelf.refresh()
        await loadFacts(entry.bookId)
    }

    /// Its series, and what kind of comic it is.
    private func loadFacts(_ bookId: UUID) async {
        let facts = try? await api.bookFacts(bookId)
        var found = facts?.comic
        if found != nil { found?.addedByMe = await api.bookAddedByMe(bookId: bookId) }
        comic = found
        guard let facts else { return }
        async let siblings = api.seriesSiblings(facts.series, of: bookId)
        // Trades from comic search and from the Books tab alike; never a single issue.
        if comic?.kind != .issue { collects = await api.comicCollects(facts.collected) }
        series = BookSeries(info: facts.series, siblings: await siblings)
    }

    /// Shows the new status at once; if it doesn't save, the last saved one comes back (also
    /// after two quick picks). The refresh brings what the server sets along with it.
    private func setStatus(_ entry: ShelfEntry, _ status: String) {
        Motion.run { shelf.setStatus(entryId: entry.id, status: status) }
        Task {
            let point = await api.shelfUndoPoint(entry.id)
            let ok = await performed($error) { try await api.setStatus(shelfEntryId: entry.id, status: status) }
            let settled = Motion.run { shelf.statusAnswered(entryId: entry.id, status: status, saved: ok) }
            guard settled else { return }
            if ok { ShelfUndo.shared.moved(entry.id, to: status, from: point, api: api) }
            await shelf.refresh()
        }
    }

    private func finishToday(_ entry: ShelfEntry) {
        Task {
            await perform($error) { try await api.finishToday(entry, via: .bookPage) }
            await shelf.refresh()
            await model.reloadPeople(api: api, bookId: entry.bookId)
        }
    }

    /// Shows the new rating at once; puts the old one back if it didn't save.
    private func rate(_ entry: ShelfEntry, _ rating: Int?) {
        let before = entry.rating
        shelf.setRating(entryId: entry.id, rating: rating)
        Task {
            do {
                try await api.setRating(shelfEntryId: entry.id, rating: rating)
                await model.reloadPeople(api: api, bookId: entry.bookId)
            } catch {
                shelf.setRating(entryId: entry.id, rating: before)
                self.error = "Couldn't save your rating. Try again."
            }
        }
    }

    /// Shown at once, then saved; a failed save puts it back.
    private func setPrivate(_ entry: ShelfEntry, _ on: Bool) {
        shelf.setPrivate(on, entryId: entry.id)
        Task {
            do {
                try await api.setPrivate(entryId: entry.id, on: on)
            } catch {
                // The reload below can fail the same way (offline), which
                // would leave the switch saying something the server doesn't.
                shelf.setPrivate(!on, entryId: entry.id)
                self.error = on
                    ? "Couldn't make this book private. It's still shared. Try again."
                    : "Couldn't share this book again. It's still private. Try again."
                return
            }
            await shelf.reloadPrivate()
        }
    }

    private func setSpoilerShield(_ entry: ShelfEntry, _ on: Bool) {
        Task {
            await perform($error) { try await api.setSpoilerShield(shelfEntryId: entry.id, on: on) }
            await shelf.refresh()
        }
    }

    private func toggle(_ collection: ShelfCollection, on: Bool, _ entry: ShelfEntry) {
        Task {
            await perform($error) { try await api.setOnCollection(collection.id, entryId: entry.id, on: on) }
            await shelf.reloadCollections()
        }
    }

    /// Puts a checked tag on this copy: shown at once, then saved.
    private func addTag(_ tag: String, _ entry: ShelfEntry) {
        let before = shelf.tags.tags(on: entry.id)
        shelf.setTags(before + [tag], on: entry.id)
        Task {
            await perform($error) { try await api.addBookTag(entryId: entry.id, tag: tag) }
            await shelf.reloadTags()
        }
    }

    private func removeTag(_ tag: String, _ entry: ShelfEntry) {
        shelf.setTags(shelf.tags.tags(on: entry.id).filter { $0 != tag }, on: entry.id)
        Task {
            await perform($error) { try await api.removeBookTag(entryId: entry.id, tag: tag) }
            await shelf.reloadTags()
        }
    }

    /// The Library, showing only the books that carry the tag.
    private func openTag(_ tag: String) {
        links.go(.libraryTag(tag))
    }

    private func undo(_ event: ProgressEvent) {
        Task {
            await perform($error) { try await api.deleteProgressEvent(event.id) }
            events.removeAll { $0.id == event.id }
            await shelf.refresh()
        }
    }

    /// Adds a book that isn't in the library yet. The page turns into your copy's once the shelf reloads.
    private func add(_ status: String) {
        guard let bookId else { return }
        adding = true
        Task {
            await perform($error) { _ = try await api.shelve(bookId: bookId, status: status, via: .bookPage) }
            await shelf.refresh()
            adding = false
        }
    }

    private func remove() {
        guard let entryId else { return }
        Task {
            await perform($error) { try await api.removeFromShelf(entryId) }
            if error == nil {
                // Keep the files on this phone, but stop syncing them to an entry that's gone.
                for file in library.files(for: entryId) {
                    library.update(file.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil }
                }
                AudiobookPlayer.shared.linkChanged()
                leaving = true
                dismiss()
                await shelf.refresh()
            }
        }
    }
}

/// What the book page shows of a book: your copy when it's in your library, else the catalog's record.
private struct PageBook {
    let id: UUID
    let title: String
    let authors: [String]
    let coverUrl: String?
    let entry: ShelfEntry?

    var coverURL: URL? { coverUrl.flatMap(URL.init) }

    init(entry: ShelfEntry) {
        id = entry.bookId
        title = entry.book.title
        authors = entry.book.authors
        // Your own choice of cover art, when you made one.
        coverUrl = entry.coverUrl
        self.entry = entry
    }

    init(book: BookSummary) {
        id = book.id
        title = book.title
        authors = book.authors
        coverUrl = book.coverUrl
        entry = nil
    }
}

/// Two buttons side by side when both fit, else one over the other (the folded Duo, large text).
struct BookButtonPair<First: View, Second: View>: View {
    let first: First
    let second: Second

    init(@ViewBuilder _ first: () -> First, @ViewBuilder second: () -> Second) {
        self.first = first()
        self.second = second()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                first
                second
            }
            VStack(spacing: 10) {
                first
                second
            }
        }
    }
}

/// The book's chapter lists on their own screen, reached from the Chapters row of "More".
private struct BookChaptersScreen: View {
    let api: AuroraAPI
    let entry: ShelfEntry

    var body: some View {
        ScrollView {
            ChaptersPanel(api: api, entry: entry)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .readableColumn()
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle(entry.book.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A mood to pick. `.plain` fades a button that's off in its own way, too faint to read on Night.
private struct MoodStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : (isEnabled ? 1 : Theme.fadedOpacity(scheme)))
    }
}

/// Rate, pick moods and pace, and write a review.
struct ReviewSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    var onSaved: () async -> Void
    /// Asks the book page to remove the whole book, after this sheet closes.
    var onRemoveBook: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var rating: Int
    @State private var review: String
    @State private var spoilers: Bool
    @State private var moods: Set<String>
    @State private var pace: String
    @State private var isSaving = false
    @State private var error: FormError?

    init(api: AuroraAPI, entry: ShelfEntry, onSaved: @escaping () async -> Void, onRemoveBook: (() -> Void)? = nil) {
        self.api = api
        self.entry = entry
        self.onSaved = onSaved
        self.onRemoveBook = onRemoveBook
        _rating = State(initialValue: entry.rating ?? 0)
        _review = State(initialValue: entry.review ?? "")
        _spoilers = State(initialValue: entry.reviewHasSpoilers)
        _moods = State(initialValue: Set(entry.moods))
        _pace = State(initialValue: entry.pace ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Rating") {
                    HStack {
                        StarPicker(rating: $rating)
                        Spacer()
                        Text(rating > 0 ? Review.formatStars(rating) : "Not rated").font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                }
                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(Review.moods, id: \.self) { mood in
                            let on = moods.contains(mood)
                            let full = !on && moods.count >= Review.maxMoods
                            Button {
                                if on { moods.remove(mood) } else { moods.insert(mood) }
                            } label: {
                                Text(mood)
                                    .font(.footnote.weight(.medium))
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Capsule().fill(on ? Theme.primary : Theme.surfaceSunken))
                                    .foregroundStyle(on ? Theme.primaryInk : Theme.ink)
                            }
                            .buttonStyle(MoodStyle())
                            .disabled(full)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Moods")
                } footer: {
                    Text(moods.count < Review.maxMoods ? "Up to \(Review.maxMoods)." : Review.moodsFull)
                }
                Section("Pace") {
                    Picker("Pace", selection: $pace) {
                        Text("Not set").tag("")
                        ForEach(Review.paces, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Review") {
                    TextEditor(text: $review).frame(minHeight: 120)
                    Toggle("Contains spoilers", isOn: $spoilers)
                }
                FormErrorSection(error)
                if hasSaved {
                    Section {
                        DestructiveButton("Remove rating and review") { confirmClear = true }
                            .disabled(isSaving)
                    }
                }
            }
            .themedForm()
            .showsFormError(error)
            .confirmationDialog("Remove your rating and review?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Remove rating and review", role: .destructive, action: clear)
                if let onRemoveBook {
                    Button("Never read it? Remove the book", role: .destructive) {
                        dismiss()
                        // Let the sheet finish closing before the page asks.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onRemoveBook() }
                    }
                }
            } message: {
                Text("Your rating, moods, pace and review go. The book stays in your library unless you remove it too.")
            }
            .navigationTitle(entry.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton("Save", action: save).disabled(isSaving) }
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(review, from: entry.review ?? ""))
    }

    private var hasSaved: Bool {
        entry.rating != nil || entry.review != nil || !entry.moods.isEmpty || entry.pace != nil
    }

    private func clear() {
        isSaving = true
        error = nil
        Task {
            do {
                try await api.saveReview(shelfEntryId: entry.id, .cleared)
                dismiss()
                await onSaved()
            } catch {
                self.error = FormError("Couldn't remove your review. \(ErrorText.reason(error))")
            }
            isSaving = false
        }
    }

    private func save() {
        isSaving = true
        error = nil
        let text = String(review.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Review.maxReviewLength))
        let input = ReviewInput(
            rating: rating > 0 ? rating : nil,
            review: text.isEmpty ? nil : text,
            review_has_spoilers: text.isEmpty ? false : spoilers,
            moods: Review.moods.filter { moods.contains($0) },
            pace: pace.isEmpty ? nil : pace
        )
        Task {
            do {
                try await api.saveReview(shelfEntryId: entry.id, input)
                dismiss()
                await onSaved()
            } catch {
                self.error = FormError("Couldn't save your review. \(ErrorText.reason(error))")
            }
            isSaving = false
        }
    }
}

/// Tap or drag across five stars for a half-star rating (1–10).
struct StarPicker: View {
    @Binding var rating: Int
    private let size: CGFloat = 30

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1 ... 5, id: \.self) { star in
                let filled = rating >= star * 2
                let half = !filled && rating == star * 2 - 1
                Image(systemName: filled ? "star.fill" : half ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(filled || half ? Theme.accent : Theme.inkFaint)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
                let step = (size + 4)
                let raw = Int((value.location.x / step * 2).rounded(.up))
                rating = min(10, max(1, raw))
            }
        )
        .accessibilityElement()
        .accessibilityLabel("Rating")
        .accessibilityValue(rating > 0 ? Review.formatStars(rating) : "Not rated")
        .accessibilityAdjustableAction { direction in
            rating = min(10, max(0, rating + (direction == .increment ? 1 : -1)))
        }
    }
}

/// Wraps its children onto new lines, for mood chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = fitted(view, in: width).size
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let (size, proposal) = fitted(view, in: bounds.width)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: proposal)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    /// The size a view asks for, or, for one wider than the whole row (a long pill at the largest
    /// text sizes), what it makes of the row's width.
    private func fitted(_ view: LayoutSubview, in width: CGFloat) -> (size: CGSize, proposal: ProposedViewSize) {
        let ideal = view.sizeThatFits(.unspecified)
        guard ideal.width > width else { return (ideal, .unspecified) }
        let row = ProposedViewSize(width: width, height: nil)
        return (view.sizeThatFits(row), row)
    }
}
