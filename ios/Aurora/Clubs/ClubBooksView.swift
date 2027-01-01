import SwiftUI

/// A club's books, one tap from the club page's "Books" row (the website's /clubs/[id]/books):
/// the book it is reading now with where everyone is, what is up next, and every finished book
/// with its discussion. Admins choose, start, finish and remove books here too, and add the ones
/// the club read before Book Worms.
struct ClubBooksView: View {
    let api: AuroraAPI
    let clubId: UUID
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var club: AuroraAPI.ClubDetail?
    @State private var progress: [MemberProgress] = []
    @State private var race: [RaceRow] = []
    @State private var quests: [QuestRow] = []
    @State private var readingIds: Set<UUID> = []
    @State private var pastBooks: [ClubBook] = []
    @State private var unread: [UUID: Int] = [:]
    @State private var me: UUID?
    @State private var loaded = false
    @State private var error: String?
    @State private var choosingBook = false
    @State private var chooseAs = "current"
    @State private var confirmingReplace = false
    /// The current book, while "Mark finished" asks first: it ends the book for the whole club.
    @State private var finishing: ClubBook?
    @State private var removing: ClubBook?
    /// An Up next book, while starting it asks first, under it: the current one ends for everyone.
    @State private var starting: ClubBook?
    /// The current book, while its finish date is being picked.
    @State private var datingBook: ClubBook?
    /// A finished book, while when the club read it is being changed.
    @State private var detailing: ClubBook?
    @State private var addingPast = false
    @State private var logging: ShelfEntry?
    @State private var picture: ShareCard.Request?
    /// What the club shows people who aren't in it, to share from Up next while no round is open.
    @State private var showing: ClubShowing?
    @State private var sharing = false

    var body: some View {
        ScrollView {
            if let club {
                PageColumns(flat: .stacked(spacing: 20)) {
                    readingNow(club)
                } trailing: {
                    VStack(alignment: .leading, spacing: 20) {
                        upNext(club)
                        if !pastBooks.isEmpty || club.myRole.isAdmin { finished(club) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .readableColumn(720, splitsAtCrease: true)
            } else {
                ClubPlaceholder(loaded: loaded)
            }
        }
        .showsStartQuestion()
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Books")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $choosingBook) {
            BookSearchSheet(api: api, purpose: .club(clubId), initialClubStatus: chooseAs, currentTitle: club?.current?.book.title) { await load() }
        }
        .confirmationDialog(
            "Replace \(club?.current?.book.title ?? "the current book")?",
            isPresented: $confirmingReplace,
            titleVisibility: .visible
        ) {
            Button("Choose a new book") { choose("current") }
            Button("Add to Up next instead") { choose("upcoming") }
        } message: {
            Text("The book you pick becomes the club's current read, and \(club?.current?.book.title ?? "this one") moves to finished books.")
        }
        .screenConfirmation(
            "Mark \(finishing?.book.title ?? "this book") finished?",
            isPresented: Binding(get: { finishing != nil }, set: { if !$0 { finishing = nil } })
        ) {
            if let book = finishing {
                Button("Mark finished") { act { try await api.setClubBookStatus(clubId: clubId, clubBookId: book.id, status: "finished") } }
            }
        } message: {
            Text("It moves to the club's finished books for everyone.")
        }
        .asksFirst("Remove \(removing?.book.title ?? "this book") from Up next?", about: $removing, confirm: "Remove") { book in
            act { try await api.setClubBookStatus(clubId: clubId, clubBookId: book.id, status: "remove") }
        }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) {
                await shelf.refresh()
                await load()
            }
        }
        .sheet(item: $datingBook) { book in
            ClubFinishBySheet(api: api, clubId: clubId, book: book) { await load() }
        }
        .sheet(item: $detailing) { book in
            ClubBookDetailsSheet(api: api, clubId: clubId, book: book) { await load() }
        }
        .sheet(isPresented: $addingPast) {
            if let club { PastBooksSheet(api: api, club: club, finished: pastBooks) { await load() } }
        }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .errorAlert($error)
        .usageScreen("Club books")
    }

    private func choose(_ status: String) {
        chooseAs = status
        choosingBook = true
    }

    // MARK: Reading now

    private func readingNow(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: club.current == nil ? "Pick a book" : "Reading now") {
            if club.myRole.isAdmin {
                if let current = club.current {
                    // Mid-book: still there, but quieter, with the two choices spelled out.
                    Menu {
                        Button("Add to Up next", systemImage: "text.badge.plus") { choose("upcoming") }
                        Button("Replace \(current.book.title)…", systemImage: "arrow.triangle.2.circlepath") { confirmingReplace = true }
                    } label: {
                        HStack(spacing: 3) {
                            Text("Choose a book")
                            Image(systemName: "chevron.down").imageScale(.small)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.leading)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    }
                    // A Menu asks for all the width it is offered; at its own size it can sit
                    // beside the heading.
                    .fixedSize()
                    .accessibilityLabel("Choose a book: add one up next, or replace the current book")
                } else {
                    CardAction("Choose a book") { choose("current") }
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                if let current = club.current {
                    currentBook(current, club: club)
                    if ClubFinishByRow.shows(current, canEdit: club.myRole.isAdmin) {
                        ClubFinishByRow(book: current, canEdit: club.myRole.isAdmin) { datingBook = current }
                    }
                    Button {
                        picture = ShareCard.Request(.clubPick(clubBookId: current.id, bookId: current.bookId, clubName: club.name, title: current.book.title))
                    } label: {
                        Label("Share as picture", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.smallPill)
                    whereEveryoneIs(club)
                } else {
                    EmptyNote("No book picked yet", detail: club.myRole.isAdmin ? "Choose the club's next read, or put a few up next." : "An admin will pick the next read.")
                }
                ClubQuestBars(quests: quests)
            }
        }
    }

    private func currentBook(_ current: ClubBook, club: AuroraAPI.ClubDetail) -> some View {
        let mine = shelf.entry(bookId: current.bookId)
        // At accessibility sizes the cover goes above the title and buttons.
        return AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))) {
            BookCoverLink(bookId: current.bookId, book: current.book, width: 84)
            VStack(alignment: .leading, spacing: 6) {
                BookTitleLink(bookId: current.bookId, title: current.book.title, size: 22)
                AuthorLinks(authors: current.book.authors)
                ClubReadingSince(book: current)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { currentButtons(current, club: club, mine: mine) }
                    VStack(alignment: .leading, spacing: 8) { currentButtons(current, club: club, mine: mine) }
                }
                .padding(.top, 6)
            }
        }
    }

    @ViewBuilder
    private func currentButtons(_ current: ClubBook, club: AuroraAPI.ClubDetail, mine: ShelfEntry?) -> some View {
        NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: current.id)) { DiscussionLabel(unread: unread[current.id]) }
            .buttonStyle(.smallPill(selected: true))
            .accessibilityLabel(unread[current.id].map { "Discussion, \($0) new" } ?? "Discussion")
        if let mine {
            Button("Log progress") { logging = mine }
                .buttonStyle(.smallPill)
        } else {
            Button("Start reading") { act { try await api.shelve(bookId: current.bookId, via: .club); await shelf.refresh() } }
                .buttonStyle(.smallPill)
        }
        if club.myRole.isAdmin {
            Button("Mark finished") { finishing = current }
                .buttonStyle(.smallPill)
        }
    }

    private func whereEveryoneIs(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Where everyone is").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            if !race.isEmpty {
                RaceLineView(rows: race, club: club, me: me, readingIds: readingIds)
            }
            if progress.isEmpty {
                Text("Nobody has logged progress yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                ForEach(progress.sorted { $0.progressPercent > $1.progressPercent }) { p in
                    // The whole line opens their profile: a short name alone is a small thing to hit.
                    PersonLink(username: club.members.first { $0.userId == p.userId }?.profile?.username, reach: 6) {
                        let name = Text(p.userId == me ? "You" : club.name(of: p.userId))
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink)
                        let label = Text(p.label).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                        if typeSize.isAccessibilitySize {
                            // Name and percent on one line, the bar under them: a 96pt name column
                            // can't hold a name at these sizes.
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    name.lineLimit(2)
                                    Spacer(minLength: 8)
                                    label
                                }
                                AuroraProgressBar(fraction: p.progressPercent / 100, height: 6)
                            }
                        } else {
                            HStack(spacing: 12) {
                                name
                                    .lineLimit(1)
                                    .frame(width: 96, alignment: .leading)
                                AuroraProgressBar(fraction: p.progressPercent / 100, height: 6)
                                label.frame(minWidth: 52, alignment: .trailing)
                            }
                            // With the reach and the gap between rows, each is a 44 pt tap.
                            .frame(minHeight: 32)
                        }
                    }
                }
            }
        }
    }

    /// An up next or finished book: its cover, title and authors, all one tap to its page.
    private func bookLink(_ cb: ClubBook) -> some View {
        BookPageLink(bookId: cb.bookId, fromCover: true) {
            HStack(spacing: 12) {
                BookCoverView(title: cb.book.title, author: cb.book.authors.first, url: cb.book.coverURL, width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cb.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(cb.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    ClubBookWhen(book: cb)
                }
                Spacer(minLength: 0)
            }
        }
        .bookMenu(bookId: cb.bookId, title: cb.book.title, author: cb.book.authors.first, coverURL: cb.book.coverURL)
    }

    // MARK: Up next

    private func upNext(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "Up next") {
            if let showing, showing.shares(on: .upNext) { ClubShareButton(busy: sharing) { share(showing, of: club) } }
            if club.myRole.isAdmin { CardAction("Add a book") { choose("upcoming") } }
        } content: {
            if club.upNext.isEmpty {
                EmptyNote(club.myRole.isAdmin ? "Nothing lined up. Add a book, or let the club vote on one." : "Nothing lined up yet. The club's vote picks what's next.")
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(club.upNext) { cb in
                        HStack(spacing: 12) {
                            bookLink(cb)
                            Group {
                                if club.myRole.isAdmin {
                                    Menu {
                                        Button("Share as picture", systemImage: "square.and.arrow.up") { share(cb, in: club) }
                                        Button("Start reading it now", systemImage: "play") { Motion.run { starting = cb } }
                                        Button("Remove", systemImage: "trash", role: .destructive) { removing = cb }
                                    } label: {
                                        upNextMark("ellipsis")
                                    }
                                    .accessibilityLabel("Options for \(cb.book.title)")
                                } else {
                                    Button { share(cb, in: club) } label: { upNextMark("square.and.arrow.up") }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Share \(cb.book.title) as a picture")
                                }
                            }
                            // A 44 pt tap area that takes up the room of the 32 pt mark it is drawn as.
                            .padding(-6)
                        }
                        if starting?.id == cb.id {
                            StartQuestion(api: api, book: cb, current: club.current?.book.title) {
                                Motion.run { starting = nil }
                            } onStarted: {
                                await load()
                                starting = nil
                            }
                        }
                    }
                }
            }
        }
    }

    private func upNextMark(_ symbol: String) -> some View {
        Image(systemName: symbol).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func share(_ cb: ClubBook, in club: AuroraAPI.ClubDetail) {
        picture = ShareCard.Request(.clubPick(clubBookId: cb.id, bookId: cb.bookId, clubName: club.name, title: cb.book.title))
    }

    private func share(_ showing: ClubShowing, of club: AuroraAPI.ClubDetail) {
        guard !sharing else { return }
        sharing = true
        Task {
            await perform($error) { picture = try await api.shareClub(club.id, name: club.name, showing: showing) }
            sharing = false
        }
    }

    // MARK: Finished

    /// Every finished book, so their discussions stay reachable: any with unread comments first.
    private func finished(_ club: AuroraAPI.ClubDetail) -> some View {
        let hasNew: (ClubBook) -> Bool = { (unread[$0.id] ?? 0) > 0 }
        let shown = pastBooks.filter(hasNew) + pastBooks.filter { !hasNew($0) }
        return SectionCard(title: "Finished", subtitle: pastBooks.isEmpty ? nil : Words.counted(pastBooks.count, "book")) {
            if club.myRole.isAdmin { CardAction(ClubPastBooks.title) { addingPast = true } }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if pastBooks.isEmpty { EmptyNote(ClubPastBooks.none) }
                ForEach(shown) { cb in
                    // The button goes under a title it would squeeze, lined up with it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            bookLink(cb)
                            discussionLink(cb, club: club)
                            changeButton(cb, club: club)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                bookLink(cb)
                                changeButton(cb, club: club)
                            }
                            discussionLink(cb, club: club).padding(.leading, 48)
                        }
                    }
                }
                // The latest one; every other finished book has the button on its discussion.
                if let latest = pastBooks.first {
                    Button {
                        picture = ShareCard.Request(.clubFinish(clubBookId: latest.id, bookId: latest.bookId, clubName: club.name))
                    } label: {
                        Label("Share how we rated \(latest.book.title)", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.smallPill)
                    .padding(.top, 6)
                }
            }
        }
    }

    /// Admins: when the club read it, whether it's the favorite, or that it isn't the club's.
    @ViewBuilder private func changeButton(_ cb: ClubBook, club: AuroraAPI.ClubDetail) -> some View {
        if club.myRole.isAdmin {
            Button { detailing = cb } label: { upNextMark("pencil") }
                .buttonStyle(.plain)
                .padding(-6)
                .accessibilityLabel("\(ClubPastBooks.edit) \(cb.book.title)")
        }
    }

    private func discussionLink(_ cb: ClubBook, club: AuroraAPI.ClubDetail) -> some View {
        NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: cb.id)) { DiscussionLabel(unread: unread[cb.id]) }
            .buttonStyle(.smallPill(selected: (unread[cb.id] ?? 0) > 0))
            .accessibilityLabel(unread[cb.id].map { "Discussion for \(cb.book.title), \($0) new" } ?? "Discussion for \(cb.book.title)")
    }

    // MARK: Loading

    private func load() async {
        do {
            me = try? await api.currentUserId()
            guard let detail = try await api.club(clubId) else {
                club = nil
                loaded = true
                return
            }
            async let questsTask: [QuestRow] = api.clubQuests(clubId: clubId)
            async let readingTask: [ReadingNow] = api.readingNow(userIds: detail.members.map(\.userId))
            async let pastTask: [ClubBook] = api.finishedClubBooks(clubId: clubId, limit: 200)
            async let unreadTask: [UUID: Int] = api.clubDiscussionUnread(clubId: clubId)
            async let showingTask = api.clubShowing(clubId)
            var newProgress: [MemberProgress] = []
            var newRace: [RaceRow] = []
            if let current = detail.current {
                newProgress = (try? await api.membersProgress(bookId: current.bookId, userIds: detail.members.map(\.userId))) ?? []
                newRace = (try? await api.clubRace(clubBookId: current.id)) ?? []
            }
            let newQuests = (try? await questsTask) ?? []
            let newReading = Set(((try? await readingTask) ?? []).map(\.user.id))
            let newPast = (try? await pastTask) ?? []
            let newUnread = (try? await unreadTask) ?? [:]
            let newShowing = await showingTask
            // Everything lands together. The club used to show first, alone, so the page said
            // "Nobody has logged progress yet." for a moment before the progress arrived.
            club = detail
            progress = newProgress
            race = newRace
            quests = newQuests
            readingIds = newReading
            pastBooks = newPast
            unread = newUnread
            showing = newShowing
        } catch {
            if !loaded { self.error = "Couldn't load this club's books. Pull to try again." }
        }
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}
