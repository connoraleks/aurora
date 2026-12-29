import SwiftUI

/// Finds a book (Open Library, then Google Books, through the website) and puts it where
/// it's needed: the club's reading list, a book-vote nomination, or the reader's own shelf.
struct BookSearchSheet: View {
    enum Purpose {
        /// Admins choosing the club's book.
        case club(UUID)
        /// Any member nominating for a round.
        case nominate(roundId: UUID)
        /// The reader's own shelf.
        case shelf
    }

    let api: AuroraAPI
    let purpose: Purpose
    /// For a club: which of Reading now and Up next starts selected ("current" or "upcoming").
    var initialClubStatus = "current"
    /// For a club: the book it is reading now. Choosing another for Reading now finishes it,
    /// so that asks first unless the admin already said Replace on the club page.
    var currentTitle: String? = nil
    /// What to search for straight away, and in which half (the Search tab's comics).
    var initialQuery = ""
    var initialMode: Mode = .books
    /// For comics: the series or issue to open on (picked in the Search tab). Back from it are
    /// the results for `initialQuery`.
    var comicStart: ComicStart? = nil
    /// Opens with the by-hand form filled in with `initialQuery` as the title, above the results
    /// (the Search tab's "Can't find it? Add it by hand").
    var startsByHand = false
    /// For a nomination: what the club wants to read, to choose from before you type.
    var wished: ClubWishes? = nil
    var onDone: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsByHand = false
    @State private var query = ""
    @State private var results: [BookCandidate] = []
    @State private var searching = false
    /// The last book search didn't get an answer (offline, or the catalogs are down).
    @State private var searchFailed = false
    @State private var picked: BookCandidate?
    @State private var clubStatus = "current"
    @State private var appliedInitialStatus = false
    @State private var confirmingReplace = false
    @State private var shelfStatus = "reading"
    @State private var pitch = ""
    @State private var manualTitle = ""
    @State private var manualAuthor = ""
    @State private var saving = false
    @State private var error: String?
    @State private var notice: String?
    // Comics (Metron, through the website).
    @State private var mode = Mode.books
    @State private var comicSeries: [ComicSeries] = []
    @State private var comicIssues: [ComicIssue] = []
    @State private var comicError: String?
    @State private var openSeries: ComicSeries?
    @State private var seriesIssues: [ComicIssue] = []
    @State private var seriesPage = 1
    @State private var seriesHasMore = false
    @State private var loadingSeries = false
    @State private var pickedComic: ComicIssue?
    // Adding a whole series in one step.
    @State private var addingSeries = false
    @State private var seriesWithDate = false
    @State private var seriesDay = Date()
    @State private var seriesNotice: String?
    /// Issues a trade on the reader's shelf already collects: Metron id → that trade's title.
    @State private var inTrades: [String: String] = [:]

    /// The books on the club's wishlists, with what their rows say about who wants them.
    struct ClubWishes {
        let books: [WishlistOverlap]
        let club: AuroraAPI.ClubDetail?
        let lists: Int
    }

    enum Mode: String { case books, comics }
    enum ComicStart: Equatable {
        case series(ComicSeries)
        case issue(ComicIssue)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let pickedComic {
                        placement(comic: pickedComic)
                    } else if let picked {
                        placement(picked)
                    } else {
                        Picker("Search", selection: $mode) {
                            Text("Books").tag(Mode.books)
                            Text("Comics").tag(Mode.comics)
                        }
                        .pickerStyle(.segmented)
                        if mode == .comics {
                            comicSearch
                        } else {
                            if startsByHand { byHand }
                            search
                        }
                    }
                }
                .padding(20)
            }
            .ambientBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .usageScreen("Find a book")
            .usageNoResults(.book, when: mode == .books && hasQuery && !searching && !searchFailed && results.isEmpty)
            .usageNoResults(.comic, when: mode == .comics && hasQuery && !searching && comicError == nil && openSeries == nil && comicSeries.isEmpty && comicIssues.isEmpty)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                if picked != nil || pickedComic != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back") {
                            picked = nil
                            pickedComic = nil
                        }
                    }
                }
            }
            .task(id: "\(mode.rawValue)|\(query)") { await runSearch() }
            .onAppear {
                guard !appliedInitialStatus else { return }
                appliedInitialStatus = true
                clubStatus = initialClubStatus
                mode = initialMode
                if !initialQuery.isEmpty { query = initialQuery }
                if startsByHand {
                    manualTitle = initialQuery
                    showsByHand = true
                }
                switch comicStart {
                case .series(let series): open(series)
                case .issue(let issue): pickedComic = issue
                case nil: break
                }
            }
        }
        // Why you'd read it, typed for a nomination. The rest is quick to search for again.
        .sheetClose("Cancel", unsaved: TypedText.changed(pitch))
    }

    private var title: String {
        switch purpose {
        case .club: "Choose the club's book"
        case .nominate: "Nominate a book"
        case .shelf: "Add a book"
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                TextField("Title, author or ISBN", text: $query)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
            }
            .glassField()
            if !hasQuery, case .nominate(let roundId) = purpose, let wished, !wished.books.isEmpty {
                fromWishlists(wished, roundId: roundId)
            }
            if searching && results.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 20) }
            if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(results) { c in
                        Button { picked = c } label: { CandidateChoice(candidate: c) }
                            .buttonStyle(.plain)
                        if c.id != results.last?.id { RowDivider() }
                    }
                }
                .glassPanel(padding: 14)
                if results.contains(where: { $0.googleBooksId != nil }) {
                    Text("Some results powered by Google.").font(.caption2).foregroundStyle(Theme.inkFaint)
                }
            } else if !searching && query.trimmingCharacters(in: .whitespaces).count >= 2 {
                Text(searchFailed
                    ? "Search isn't responding. Try again in a moment, or add the book by hand \(startsByHand ? "above" : "below")."
                    : "No matches. Try fewer words, or add it by hand \(startsByHand ? "above" : "below").")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            if !startsByHand { byHand }
        }
    }

    private func fromWishlists(_ wished: ClubWishes, roundId: UUID) -> some View {
        SectionCard(title: "Choose from your wishlists") {
            VStack(alignment: .leading, spacing: 14) {
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                ForEach(wished.books) { book in
                    HStack(spacing: 12) {
                        WishedBookLabel(book: book, club: wished.club, lists: wished.lists)
                        Button("Nominate") { nominate(book, roundId: roundId) }
                            .buttonStyle(.smallPill)
                            .disabled(saving)
                            .accessibilityLabel("Nominate \(book.title)")
                    }
                    if book.id != wished.books.last?.id { RowDivider() }
                }
            }
        }
    }

    private func nominate(_ book: WishlistOverlap, roundId: UUID) {
        saving = true
        error = nil
        Task {
            do {
                try await api.nominateWished(roundId: roundId, book: book)
                await onDone()
                dismiss()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't nominate that book. Try again."
            }
            saving = false
        }
    }

    private var byHand: some View {
        DisclosureGroup("Can't find it? Add it by hand", isExpanded: $showsByHand) {
            VStack(spacing: 10) {
                TextField("Title", text: $manualTitle).glassField()
                TextField("Author", text: $manualAuthor).glassField()
                Button("Use this book") {
                    picked = BookCandidate(title: manualTitle.trimmingCharacters(in: .whitespaces), subtitle: nil,
                                           authors: manualAuthor.trimmingCharacters(in: .whitespaces).isEmpty ? [] : [manualAuthor.trimmingCharacters(in: .whitespaces)],
                                           coverUrl: nil, publishedYear: nil, pageCount: nil, isbn13: nil, openLibraryId: nil, googleBooksId: nil)
                }
                .buttonStyle(.pillSecondary)
                .disabled(manualTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 10)
        }
        .font(.subheadline)
        .tint(Theme.ink)
        .glassPanel(padding: 16)
    }

    // MARK: Comics

    private var comicSearch: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                TextField("Series, or series and issue (Saga 12)", text: $query)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
            }
            .glassField()
            if let comicError { Text(comicError).font(.footnote).foregroundStyle(Theme.danger) }
            if let openSeries {
                seriesIssueList(openSeries)
            } else {
                if searching && comicSeries.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 20) }
                if !comicIssues.isEmpty { issueRows(comicIssues) }
                if !comicSeries.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(comicSeries) { series in
                            Button { open(series) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(series.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        Text(series.facts).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.inkFaint)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if series.id != comicSeries.last?.id { RowDivider() }
                        }
                    }
                    .glassPanel(padding: 14)
                } else if !searching && comicError == nil && query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    Text("No series found. Try the series name alone, or look for collected editions under Books.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            Text("Comic details from Metron, the open comic database. Trades, graphic novels and manga volumes are under Books too.")
                .font(.caption2).foregroundStyle(Theme.inkFaint)
        }
    }

    private func seriesIssueList(_ series: ComicSeries) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                AccentButton("All series") { openSeries = nil }.font(.subheadline)
                Spacer()
                Text(series.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            }
            if case .shelf = purpose, seriesIssues.count > 1 { wholeSeries(series) }
            if !seriesIssues.isEmpty { issueRows(seriesIssues) }
            if loadingSeries { ProgressView().frame(maxWidth: .infinity) }
            if seriesHasMore && !loadingSeries {
                Button("More issues") { Task { await loadSeries(series, page: seriesPage + 1) } }
                    .buttonStyle(.pillSecondary)
            }
            if case .shelf = purpose, !seriesIssues.isEmpty {
                Text("Only read part of it? Add the last issue you read, then use \u{201C}Mark earlier issues read\u{201D} on its page.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    /// The whole run in one step, for someone who has read it (or means to): every issue goes
    /// in as read, or on Want to read, instead of adding them one at a time.
    private func wholeSeries(_ series: ComicSeries) -> some View {
        let count: Int? = seriesHasMore ? series.issueCount : seriesIssues.count
        let all = count.map { "All \($0) \(series.unitPlural)" } ?? "Every one"
        return VStack(alignment: .leading, spacing: 10) {
            Text("Add the whole series").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("\(all) in one step. Ones already in your library stay as they are.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            // Said before adding, so a story read in a trade isn't logged again as issues.
            if let note = ComicTrades.note(issues: seriesIssues, inTrades: inTrades) {
                Text(note).font(.footnote).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Finished on a date", isOn: $seriesWithDate.animation()).font(.subheadline).tint(Theme.accent)
            if seriesWithDate {
                DatePicker("Finished on", selection: $seriesDay, in: ...Date(), displayedComponents: .date)
                    .font(.subheadline)
            }
            Button(addingSeries ? "Adding…" : "I've read them all") { addWholeSeries(series, status: .finished) }
                .buttonStyle(.pillWide)
                .disabled(addingSeries)
            Button("Want to read them all") { addWholeSeries(series, status: .wantToRead) }
                .buttonStyle(.pillSecondaryWide)
                .disabled(addingSeries)
            if let seriesNotice {
                Label(seriesNotice, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Theme.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(padding: 14)
    }

    private func addWholeSeries(_ series: ComicSeries, status: SeriesAddStatus) {
        addingSeries = true
        comicError = nil
        seriesNotice = nil
        let day = seriesWithDate ? FinishDateSheet.localDay.string(from: seriesDay) : nil
        Task {
            do {
                let added = try await api.addComicSeries(series, status: status, finishedOn: day)
                await onDone()
                seriesNotice = status.message(added: added, kind: series.kind)
                Haptics.success()
                // Say what happened before closing, so it isn't silent.
                try? await Task.sleep(for: .seconds(1.6))
                dismiss()
            } catch {
                comicError = (error as? SocialError)?.errorDescription ?? "Couldn't add that series. Try again."
            }
            addingSeries = false
        }
    }

    private func issueRows(_ issues: [ComicIssue]) -> some View {
        VStack(spacing: 0) {
            ForEach(issues) { issue in
                Button { pickedComic = issue } label: { ComicIssueRow(issue: issue, inTrade: inTrades[issue.metronId]) }
                    .buttonStyle(.plain)
                if issue.id != issues.last?.id { RowDivider() }
            }
        }
        .glassPanel(padding: 14)
    }

    private func open(_ series: ComicSeries) {
        openSeries = series
        seriesIssues = []
        inTrades = [:]
        seriesNotice = nil
        Task { await loadSeries(series, page: 1) }
    }

    private func loadSeries(_ series: ComicSeries, page: Int) async {
        loadingSeries = true
        defer { loadingSeries = false }
        do {
            let found = try await api.comicSeriesIssues(series, page: page)
            guard openSeries?.id == series.id else { return }
            seriesIssues = page == 1 ? found.issues : seriesIssues + found.issues
            inTrades = page == 1 ? found.inTrades : inTrades.merging(found.inTrades) { first, _ in first }
            seriesPage = page
            seriesHasMore = found.hasMore
            comicError = nil
        } catch {
            comicError = (error as? SocialError)?.errorDescription ?? "Couldn't load this series. Try again in a minute."
        }
    }

    private func placement(comic: ComicIssue) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ComicIssueRow(issue: comic, inTrade: inTrades[comic.metronId], large: true)
            placementControls
        }
    }

    private func placement(_ c: BookCandidate) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            CandidateChoice(candidate: c, large: true)
            placementControls
        }
    }

    @ViewBuilder private var placementControls: some View {
        Group {
            switch purpose {
            case .club:
                Picker("Where", selection: $clubStatus) {
                    Text("Reading now").tag("current")
                    Text("Up next").tag("upcoming")
                }
                .pickerStyle(.segmented)
                if clubStatus == "current" {
                    Text(currentTitle.map { "This becomes the club's current read, and \($0) moves to finished books." }
                        ?? "This becomes the club's current read.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            case .nominate:
                TextField("Why this one? (optional)", text: $pitch, axis: .vertical)
                    .lineLimit(2 ... 5)
                    .glassField()
            case .shelf:
                Picker("Status", selection: $shelfStatus) {
                    Text("Reading").tag("reading")
                    Text("Want to read").tag("want_to_read")
                    Text("Finished").tag("finished")
                }
                .pickerStyle(.segmented)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Theme.ink)
            }
            Button(saving ? "Saving…" : actionTitle) {
                if case .club = purpose, clubStatus == "current", currentTitle != nil, initialClubStatus != "current" {
                    confirmingReplace = true
                } else {
                    save()
                }
            }
            .buttonStyle(.pillWide)
            .disabled(saving)
            .confirmationDialog("Replace \(currentTitle ?? "the current book")?", isPresented: $confirmingReplace, titleVisibility: .visible) {
                Button("Replace it") { save() }
                Button("Add to Up next instead") {
                    clubStatus = "upcoming"
                    save()
                }
            } message: {
                Text("\(currentTitle ?? "The current book") moves to the club's finished books.")
            }
        }
    }

    private var actionTitle: String {
        switch purpose {
        case .club: "Choose for the club"
        case .nominate: "Nominate"
        case .shelf: "Add to my library"
        }
    }

    /// Long enough to search (the same rule as `runSearch`).
    private var hasQuery: Bool { query.trimmingCharacters(in: .whitespaces).count >= 2 }

    private func runSearch() async {
        let q = query
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            comicSeries = []
            comicIssues = []
            return
        }
        searching = true
        defer { if !Task.isCancelled { searching = false } }
        try? await Task.sleep(for: .milliseconds(mode == .comics ? 500 : 250))
        guard !Task.isCancelled else { return }
        if mode == .comics {
            do {
                let found = try await api.searchComics(q)
                guard !Task.isCancelled else { return }
                comicSeries = found.series
                comicIssues = found.issues
                // The first search only fills the list behind the series the sheet opened on.
                if let openSeries, comicStart == .series(openSeries), q == initialQuery { return }
                openSeries = nil
                comicError = nil
            } catch {
                guard !Task.isCancelled else { return }
                comicError = (error as? SocialError)?.errorDescription ?? "Comic search isn't responding."
            }
            return
        }
        do {
            // Instant matches from Book Worms' own list of books first; the full catalog
            // answer replaces them when it lands.
            async let quick = try? api.searchBooks(q, suggest: true)
            async let full = api.searchBooks(q)
            if let first = await quick, !first.isEmpty, !Task.isCancelled {
                results = first
                searchFailed = false
            }
            let found = try await full
            guard !Task.isCancelled else { return }
            results = found
            searchFailed = false
        } catch {
            // Typing on cancels the request in flight; that isn't a failure.
            guard !Task.isCancelled else { return }
            results = []
            searchFailed = true
        }
    }

    private func save() {
        saving = true
        error = nil
        let comic = pickedComic
        let candidate = picked
        Task {
            var outcome: ShelveOutcome?
            var collectsNotice: String?
            do {
                if let comic {
                    let added = try await api.addComic(comic)
                    switch purpose {
                    case .club(let clubId): try await api.chooseClubBook(clubId: clubId, bookId: added.bookId, status: clubStatus)
                    case .nominate(let roundId): try await api.nominate(roundId: roundId, bookId: added.bookId, pitch: pitch)
                    case .shelf:
                        outcome = try await api.place(bookId: added.bookId, status: shelfStatus, pages: added.pageCount)
                        collectsNotice = added.collects?.addedNotice
                    }
                } else if let c = candidate {
                    switch purpose {
                    case .club(let clubId): try await api.chooseClubBook(clubId: clubId, candidate: c, status: clubStatus)
                    case .nominate(let roundId): try await api.nominate(roundId: roundId, candidate: c, pitch: pitch)
                    case .shelf: outcome = try await api.shelve(candidate: c, status: shelfStatus)
                    }
                }
                await onDone()
                // Already on the shelf: say what happened before closing, so it isn't silent.
                if let note = outcome?.notice ?? collectsNotice {
                    notice = note
                    Haptics.success()
                    try? await Task.sleep(for: .seconds(1.6))
                }
                dismiss()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't save that book. Try again."
            }
            saving = false
        }
    }
}

private struct ComicIssueRow: View {
    let issue: ComicIssue
    /// The trade on the reader's shelf that already collects this issue.
    var inTrade: String? = nil
    var large = false

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: issue.title, author: nil, url: issue.coverUrl.flatMap(URL.init(string:)), width: large ? 72 : 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(issue.title).font(large ? Theme.display(22) : .subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                let facts = [issue.seriesName, issue.storeDate ?? issue.publishedYear.map(String.init)].compactMap { $0 }
                Text(facts.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                if let inTrade {
                    Text("In your \(inTrade)").font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

private struct CandidateChoice: View {
    let candidate: BookCandidate
    var large = false

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: candidate.title, author: candidate.authors.first, url: candidate.coverUrl.flatMap(URL.init(string:)), width: large ? 72 : 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(candidate.title).font(large ? Theme.display(22) : .subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                if !candidate.authors.isEmpty {
                    Text(candidate.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                let facts = [candidate.publishedYear.map(String.init), candidate.pageCount.map { "\($0) pages" }].compactMap { $0 }
                if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.inkFaint) }
                if let known = candidate.knownLabel {
                    Text(known).font(.caption.weight(.medium)).foregroundStyle(Theme.ink)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
