import SwiftUI

/// A club's page (Connor's pick, 2027-01-01; ClubTabs.swift), matching the website's /clubs/[id]:
/// its books across the top with its name and emblem, and three tabs under them that stay in view.
/// Reading is the book, everyone's place in it, the next meeting, and what waits for you. Shelf is
/// the books it read together (Add past books, Decorate, Club card), its numbers and where to find
/// more to read. Members is who is in it, who reads the most and what they won. The whole page is in
/// the club's own color and glows with its books.
/// What you do for the club is on those pages: Invite on People, Choose a book on Books, Schedule
/// on Meetings, Start a poll on Polls. The gear opens Club settings.
struct ClubView: View {
    let api: AuroraAPI
    let clubId: UUID
    /// Opens Invite people as soon as the club loads (Home's "Invite your club" button).
    var opensInvites = false
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dismiss) private var dismiss
    @Environment(\.foldPosture) private var posture
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tab = ClubTab.reading
    /// Scrolled down past the header, with the tabs at the top of the screen.
    @State private var pastHeader = false
    @State private var width: CGFloat = 0
    @State private var club: AuroraAPI.ClubDetail?
    @State private var progress: [MemberProgress] = []
    /// What the club has read; nil when it couldn't be asked for.
    @State private var room: ClubRoom?
    /// How the room is decorated.
    @State private var roomLook = RoomLook()
    /// The club's quests: a seal for each one completed.
    @State private var quests: [QuestRow] = []
    /// The club's goal for the year (this year, or next year in December), set or not.
    @State private var goal: ClubGoalRow?
    @State private var superlatives = ClubSuperlatives.none
    @State private var polls: [Poll] = []
    @State private var openRound: ClubHub.Round?
    /// What the last vote picked: on the book's card while it waits in Up next.
    @State private var pick: LastPick?
    @State private var pastBooks: [ClubBook] = []
    /// Unread comments and replies per club book (what keeps the Clubs badge lit).
    @State private var unread: [UUID: Int] = [:]
    @State private var overlaps: [WishlistOverlap] = []
    @State private var wishlists: [ClubWishlistShare] = []
    /// The club library's free books.
    @State private var freeBooks = 0
    @State private var openReports = 0
    /// Most days read this week first.
    @State private var board: [BoardRow] = []
    /// The club's chat; nil when an admin switched it off.
    @State private var chat: Conversation?
    @State private var me: UUID?
    @State private var loaded = false
    @State private var error: String?
    @State private var choosingBook = false
    @State private var showsInvites = false
    @State private var openedInvites = false
    /// The current book, while its finish date is being picked.
    @State private var datingBook: ClubBook?
    @State private var showsSettings = false
    /// Decorate opens settings at the club room.
    @State private var decorating = false
    @State private var showsCard = false
    /// Invite people was asked for on the club card: it opens once that sheet has closed.
    @State private var invitesAfterCard = false
    /// Set when you leave or delete the club from settings: the page closes once the sheet has.
    @State private var leftClub = false
    /// Books from before Book Worms are being added to the shelf.
    @State private var addingPast = false
    /// The current book's log sheet, opened straight from this page.
    @State private var logging: ShelfEntry?

    var body: some View {
        screenBody
            .usageScreen("Club")
    }

    @ViewBuilder private var screenBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let club {
                    content(club, proxy)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 32)
                        // Centred when flat; half and half when the Duo is half open like a book.
                        .readableColumn(720, splitsAtCrease: true)
                } else {
                    ClubPlaceholder(loaded: loaded)
                }
            }
        }
        .showsStartQuestion()
        .clubPage(club.flatMap { ClubRoom.theme($0.look) }, books: glow)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if club != nil {
                    Button { showsSettings = true } label: {
                        Image(systemName: "gearshape").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("Club settings")
                    .columnToolbarMeasured("club-settings")
                }
            }
        }
        .task { await load() }
        .task { notificationsModel?.seen(club: clubId) }
        .refreshable { await load() }
        .sheet(isPresented: $choosingBook) {
            BookSearchSheet(api: api, purpose: .club(clubId), initialClubStatus: "current", currentTitle: club?.current?.book.title) { await load() }
        }
        .sheet(isPresented: $addingPast) {
            if let club { PastBooksSheet(api: api, club: club, finished: pastBooks) { await load() } }
        }
        .sheet(isPresented: $showsInvites) {
            if let club { InvitesSheet(api: api, clubId: club.id, invites: club.invites, canGrantAdmin: club.myRole == .owner) { await load() } }
        }
        .sheet(isPresented: $showsCard, onDismiss: { if invitesAfterCard { (invitesAfterCard, showsInvites) = (false, true) } }) {
            if let club {
                ClubCardSheet(api: api, club: club) { (invitesAfterCard, showsCard) = (true, false) }
            }
        }
        .sheet(item: $datingBook) { book in
            ClubFinishBySheet(api: api, clubId: clubId, book: book) { await load() }
        }
        .sheet(isPresented: $showsSettings, onDismiss: { decorating = false; if leftClub { dismiss() } }) {
            if let club {
                ClubSettingsView(api: api, club: club, me: me, superlatives: superlatives.enabled, startsAt: decorating ? .room : nil) { await load() } onGone: { leftClub = true }
            }
        }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) {
                await shelf.refresh()
                await load()
            }
        }
        .errorAlert($error)
    }

    /// The covers the page glows with: what the club is reading, then what it finished.
    private var glow: [SpaceBook] {
        let current: [ClubBook] = club?.current.map { [$0] } ?? []
        return (current + pastBooks).map { SpaceBook($0.book) }
    }

    // MARK: The header and its tabs

    private static let gap: CGFloat = 16
    /// Just above the tabs, where a tab opened from further down starts.
    private static let tabsPlace = "tabs"

    /// Room for two columns, with the tabs in the header beside the club's name.
    private var isWide: Bool { width >= 600 && !typeSize.isAccessibilitySize }

    /// One page under a header that slides away, with the tabs staying at the top. Half open like a
    /// book, the header and what comes first are on the left, the rest on the right.
    @ViewBuilder private func content(_ club: AuroraAPI.ClubDetail, _ proxy: ScrollViewProxy) -> some View {
        let banner = ClubTabs.banner(
            finished: pastBooks.map { SpaceBook($0.book) }, current: club.current.map { SpaceBook($0.book) },
            upNext: club.upNext.map { SpaceBook($0.book) }, shared: room?.shared.map(\.book) ?? []
        )
        if posture.isBook {
            PageColumns(flat: .stacked(spacing: Self.gap)) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ClubHeader(club: club, banner: banner, holdsTabs: false, wide: false).boxed()
                    tabs(proxy)
                    leading(club)
                }
            } trailing: {
                trailing(club)
            }
            .padding(.top, 4)
        } else {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ClubHeader(club: club, banner: banner, holdsTabs: isWide, wide: isWide).boxed()
                    .padding(.top, 4)
                    // Inside the card, the tabs start that far above its bottom.
                    .padding(.bottom, isWide ? -ClubHeader.tabsRise(overBanner: !banner.isEmpty) : 10)
                    .onGeometryChange(for: Bool.self, of: { $0.frame(in: .scrollView).maxY < 0 }) { pastHeader = $0 }
                Color.clear.frame(height: 0).id(Self.tabsPlace)
                Section {
                    panel(club)
                        // Under the card the tabs are in, or under the tabs.
                        .padding(.top, isWide ? ClubHeader.tabsRise(overBanner: !banner.isEmpty) - ClubTabBar.height + Self.gap : 10)
                } header: {
                    tabs(proxy)
                        .frame(maxWidth: isWide ? ClubTabBar.width : .infinity)
                        .padding(.trailing, isWide ? ClubHeader.inset : 0)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.vertical, isWide ? 0 : 6)
                }
            }
        }
    }

    private func tabs(_ proxy: ScrollViewProxy) -> some View {
        let waits = ClubTabs.readingWaits(chat: newChat, yourVote: ClubHub.vote(openRound).yourTurn, comments: newComments, reports: openReports)
        return ClubTabBar(open: Binding(get: { tab }, set: { show($0, proxy) }), waits: waits)
    }

    private func show(_ next: ClubTab, _ proxy: ScrollViewProxy) {
        guard next != tab else { return }
        Haptics.tap()
        // Further down the page than the tabs: the next tab starts at its top.
        if pastHeader { proxy.scrollTo(Self.tabsPlace, anchor: .top) }
        tab = next
    }

    private var newChat: Int { chat.map { $0.muted ? 0 : $0.unread } ?? 0 }

    /// On the book the club is reading and the ones it finished.
    private var newComments: Int {
        ([club?.current].compactMap { $0 } + pastBooks).reduce(0) { $0 + (unread[$1.id] ?? 0) }
    }

    // MARK: What's on each tab

    @ViewBuilder private func panel(_ club: AuroraAPI.ClubDetail) -> some View {
        if isWide {
            let half = (width - Self.gap) / 2
            if tab == .shelf {
                VStack(spacing: Self.gap) {
                    shelfCard(club).boxed()
                    PageColumns(flat: .side(leadingWidth: half, spacing: Self.gap)) { shelfNumbers(club).boxed() } trailing: { inCommon(club).boxed() }
                }
            } else {
                PageColumns(flat: .side(leadingWidth: half, spacing: Self.gap)) { leading(club).boxed() } trailing: { trailing(club).boxed() }
            }
        } else {
            VStack(alignment: .leading, spacing: Self.gap) {
                leading(club)
                trailing(club)
            }
        }
    }

    private func leading(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            switch tab {
            case .reading:
                bookCard(club).boxed()
                // Where joining a club leads.
                PushAskCard(place: .club).boxed()
            case .shelf:
                shelfCard(club).boxed()
            case .members:
                ClubMembersCard(clubId: club.id, about: club.description, rows: members(club), onInvite: club.myRole.isAdmin ? { showsInvites = true } : nil).boxed()
            }
        }
    }

    private func trailing(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            switch tab {
            case .reading:
                ClubRows(rows: readingRows(club)).boxed()
            case .shelf:
                shelfNumbers(club).boxed()
                inCommon(club).boxed()
            case .members:
                ClubRows(rows: [
                    ClubRow(place: .club(.people(club.id)), title: ClubTabs.leaderboard,
                            status: ClubTabs.leaderLine(board, nameOf: { $0 == me ? "You" : club.name(of: $0) }), symbol: "trophy"),
                ])
                .boxed()
                if ClubTrophiesCard.shows(quests, goal: goal) { ClubTrophiesCard(clubId: club.id, quests: quests, goal: goal).boxed() }
            }
        }
    }

    private func shelfCard(_ club: AuroraAPI.ClubDetail) -> some View {
        ClubShelfCard(
            club: club, look: roomLook, finished: pastBooks,
            onAddPast: { addingPast = true },
            onDecorate: { (decorating, showsSettings) = (true, true) },
            onCard: { showsCard = true }
        )
    }

    private func shelfNumbers(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            if let room {
                BigNumbers(numbers: room.stats(clubBooks: pastBooks.count, together: readTogether(since: room.since)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel(padding: ClubBookCard.padding)
            }
            ClubRows(rows: [
                ClubRow(place: .club(.library(club.id)), title: ClubTabs.library, status: ClubHub.library(count: freeBooks), symbol: "books.vertical"),
                ClubRow(place: .club(.wishlists(club.id)), title: "Wishlists",
                        status: ClubHub.wishlists(overlaps: overlaps.count, lists: wishlists.count), symbol: "heart"),
            ])
        }
    }

    @ViewBuilder private func inCommon(_ club: AuroraAPI.ClubDetail) -> some View {
        if let room { SharedBooksCard(room: room, members: club.members, me: me) }
    }

    /// 2024, "since March", for a club that read together before it came here on `made`.
    private func readTogether(since made: String) -> BigNumber? {
        let day = Timestamp.date(made).map { DateFormatting.text($0, "yyyy-MM-dd") } ?? made
        return ClubTabs.readingTogetherSince(pastBooks.map(\.when), madeOn: day).flatMap(ClubTabs.sinceStat)
    }

    private func bookCard(_ club: AuroraAPI.ClubDetail) -> some View {
        let mine = club.current.flatMap { shelf.entry(bookId: $0.bookId) }
        return ClubBookCard(
            api: api, club: club, finished: pastBooks, progress: progress, unread: unread, me: me,
            // Your place says so too, before your library has loaded.
            isReading: mine != nil || progress.contains { $0.userId == me && $0.status != "want_to_read" },
            waiting: club.upNext.first { $0.bookId == pick?.winnerBookId }.map { ($0, pick?.nominations.count ?? 0) },
            onStarted: { await load() },
            onChoose: { choosingBook = true },
            onDate: { datingBook = $0 },
            onRead: {
                if let mine {
                    logging = mine
                } else if let current = club.current {
                    act { logging = try await shelf.takeUp(current.bookId, api: api) }
                }
            },
            onRsvp: { meeting, response in
                await perform($error) { try await api.rsvp(meetingId: meeting.id, response: response) }
                await load()
            }
        )
    }

    private func readingRows(_ club: AuroraAPI.ClubDetail) -> [ClubRow] {
        let vote = ClubHub.vote(openRound)
        let books = ClubTabs.booksRow(upNext: club.upNext.first?.book.title, finished: pastBooks.count)
        return [
            // Reports wait for an admin, so they come first; settled ones stay in Club settings.
            openReports > 0 ? ClubRow(place: .club(.reports(club.id)), title: "Reports", status: ClubHub.reports(open: openReports), symbol: "flag", badge: .count(openReports)) : nil,
            // Gone when an admin switched it off.
            chat.map { chat in
                let last = chat.last.map { _ in Chat.preview(chat, me: me, filter: notificationsModel?.filterProfanity ?? true) }
                return ClubRow(place: .chat(.conversation(chat.id)), title: "Chat", status: ClubHub.chat(last: last), symbol: "bubble.left",
                               badge: newChat > 0 ? .count(newChat, spoken: "\(newChat) new") : nil)
            },
            ClubRow(place: .club(.vote(club.id)), title: "Vote", status: vote.line, symbol: "checkmark.square", badge: vote.yourTurn ? .words("Your turn") : nil),
            ClubRow(place: .club(.books(club.id)), title: books.title, status: books.status, symbol: "book"),
            ClubRow(place: .club(.meetings(club.id)), title: "Meetings",
                    status: ClubHub.meetings(next: club.meetings.first.map { ($0.startsAt, $0.timezone) }), symbol: "calendar"),
            ClubRow(place: .club(.polls(club.id)), title: "Polls", status: ClubHub.polls(open: polls.filter(\.isOpen).count), symbol: "chart.bar"),
        ].compactMap { $0 }
    }

    private func members(_ club: AuroraAPI.ClubDetail) -> [ClubMembersCard.Row] {
        club.members.map { m in
            ClubMembersCard.Row(
                member: m,
                line: ClubRoom.memberLine(
                    current: club.current?.book.title,
                    place: progress.first { $0.userId == m.userId }.map { ($0.progressPercent, $0.status == "finished") },
                    reading: room?.members[m.userId],
                    joinedAt: m.joinedAt
                ),
                badge: ClubRoom.memberBadge(m.userId, role: m.role, founder: room?.founder, superlatives: superlatives)
            )
        }
    }

    // MARK: Loading

    private func load() async {
        do {
            me = try? await api.currentUserId()
            // The room and the numbers come with the club, so nothing moves the page later.
            async let roomTask: ClubRoom? = api.clubRoom(clubId)
            async let roomLookTask: RoomLook = api.roomLook(clubId)
            async let questsTask: [QuestRow] = api.clubQuests(clubId: clubId)
            async let pastTask: [ClubBook] = api.finishedClubBooks(clubId: clubId)
            async let pickTask: LastPick? = api.lastPick(clubId: clubId)
            guard let detail = try await api.club(clubId) else {
                // Left or deleted from somewhere else (its People page): close, as settings does.
                if club != nil { dismiss() }
                club = nil
                loaded = true
                return
            }
            let (newRoom, newLook) = await (roomTask, roomLookTask)
            let (newQuests, newPast) = await ((try? questsTask) ?? [], (try? pastTask) ?? [])
            let newPick = (try? await pickTask) ?? nil
            (room, roomLook, quests, pastBooks, pick, club) = (newRoom, newLook, newQuests, newPast, newPick, detail)
            if opensInvites, !openedInvites, detail.myRole.isAdmin {
                openedInvites = true
                showsInvites = true
            }
            async let pollsTask: [Poll] = api.polls(clubId: clubId, limit: 5)
            async let roundTask: ClubHub.Round? = api.openRound(clubId: clubId)
            async let overlapTask: [WishlistOverlap] = api.wishlistOverlap(clubId: clubId)
            async let wishlistsTask: [ClubWishlistShare] = api.clubWishlists(clubId: clubId)
            async let goalTask: ClubGoalRow? = api.clubGoal(clubId: clubId)
            async let superlativesTask: ClubSuperlatives = api.clubSuperlatives(clubId)
            async let unreadTask: [UUID: Int] = api.clubDiscussionUnread(clubId: clubId)
            async let chatTask: Conversation? = api.clubChat(clubId)
            async let libraryTask = api.clubLibraryLatest(clubId: clubId)
            async let boardTask: [BoardRow] = api.clubLeaderboard(clubId: clubId)
            if let current = detail.current {
                progress = (try? await api.membersProgress(bookId: current.bookId, userIds: detail.members.map(\.userId))) ?? []
            } else {
                progress = []
            }
            goal = (try? await goalTask) ?? nil
            superlatives = await superlativesTask
            unread = (try? await unreadTask) ?? [:]
            polls = (try? await pollsTask) ?? []
            openRound = (try? await roundTask) ?? nil
            overlaps = (try? await overlapTask) ?? []
            wishlists = (try? await wishlistsTask) ?? []
            chat = await chatTask
            freeBooks = (try? await libraryTask)?.count ?? 0
            board = (try? await boardTask) ?? []
            if detail.myRole.isAdmin { openReports = await api.openReportCount(clubId: clubId) }
        } catch {
            if !loaded { self.error = "Couldn't load this club. Pull to try again." }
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

/// "Discussion" plus "3 new" when that book has unread comments or replies.
struct DiscussionLabel: View {
    let unread: Int?

    var body: some View {
        HStack(spacing: 6) {
            Text("Discussion")
            if let n = unread, n > 0 { CountBadge(count: n, word: "new", onButton: true) }
        }
    }
}
