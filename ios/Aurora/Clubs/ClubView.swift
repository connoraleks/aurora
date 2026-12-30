import SwiftUI

/// A club's page (Connor's pick, 2026-12-29; ClubRoom.swift), matching the website's /clubs/[id].
/// It opens with the club's name over the book it is reading, everyone's place in it and what to
/// do about it (ClubBookCard), then the club's numbers and its next meeting. Six tiles open the
/// rest, and the cards under them are what the club is proud of: its room (ClubRoomCard: the shelf
/// with the book it finished last, seals and portraits, Decorate and Club card), books in common,
/// members, trophies. The whole page is in the club's own color.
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
    @State private var backdrop: UIImage?
    /// The current book's log sheet, opened straight from this page.
    @State private var logging: ShelfEntry?

    var body: some View {
        screenBody
            .usageScreen("Club")
    }

    @ViewBuilder private var screenBody: some View {
        ScrollView {
            if let club {
                content(club)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    // Centred when flat; half and half when the Duo is half open like a book.
                    .readableColumn(720, splitsAtCrease: true)
            } else if loaded {
                ContentUnavailableView("Club not found", systemImage: "person.3", description: Text("You may have left this club.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .showsStartQuestion()
        .clubPage(club.flatMap { ClubRoom.theme($0.look) }, cover: backdrop)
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

    /// One column when flat. Half open like a book: the current read on the left, the rest on the right.
    private func content(_ club: AuroraAPI.ClubDetail) -> some View {
        PageColumns(flat: .stacked(spacing: 16)) {
            VStack(alignment: .leading, spacing: 16) {
                ClubHeading(club: club).boxed()
                bookCard(club).boxed()
                if let room { BigNumbers(numbers: room.stats(clubBooks: pastBooks.count)).frame(maxWidth: .infinity, alignment: .leading).glassPanel(padding: ClubBookCard.padding).boxed() }
                if let next = club.meetings.first { nextMeeting(next, club: club).boxed() }
                // Where joining a club leads.
                PushAskCard(place: .club).boxed()
            }
        } trailing: {
            VStack(alignment: .leading, spacing: 16) {
                // Reports wait for an admin, so they come first; settled ones stay in Club settings.
                if openReports > 0 {
                    ClubRow(route: .reports(club.id), title: "Reports", status: ClubHub.reports(open: openReports), badge: openReports)
                        .glassPanel(padding: 0)
                        .boxed()
                }
                ClubTiles(tiles: tiles(club)).boxed()
                ClubRoomCard(
                    club: club, look: roomLook, room: room, quests: quests, finished: pastBooks,
                    onDecorate: { (decorating, showsSettings) = (true, true) },
                    onCard: { showsCard = true }
                )
                .boxed()
                if let room { SharedBooksCard(room: room, members: club.members, me: me).boxed() }
                ClubMembersCard(clubId: club.id, rows: members(club), onInvite: club.myRole.isAdmin ? { showsInvites = true } : nil).boxed()
                if ClubTrophiesCard.shows(quests, goal: goal) { ClubTrophiesCard(clubId: club.id, quests: quests, goal: goal).boxed() }
            }
        }
        .padding(.top, 4)
    }

    private func bookCard(_ club: AuroraAPI.ClubDetail) -> some View {
        let mine = club.current.flatMap { shelf.entry(bookId: $0.bookId) }
        return ClubBookCard(
            api: api, club: club, finished: pastBooks, progress: progress, unread: unread, me: me,
            // Your place says so too, before your library has loaded.
            isReading: mine != nil || progress.contains { $0.userId == me && $0.status != "want_to_read" },
            waiting: club.upNext.first { $0.bookId == pick?.winnerBookId }.map { ($0, pick?.nominations.count ?? 0) },
            onStarted: {
                // The page is lit by the new book, or by nothing until its cover is here.
                backdrop = nil
                await load()
            },
            onChoose: { choosingBook = true },
            onDate: { datingBook = $0 },
            onRead: {
                if let mine {
                    logging = mine
                } else if let current = club.current {
                    act { logging = try await shelf.takeUp(current.bookId, api: api) }
                }
            }
        )
    }

    /// Only when one is scheduled. A club that runs on a finish date and its comments needn't hear
    /// about meetings; an admin schedules one on the Meetings page.
    private func nextMeeting(_ m: Meeting, club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: ClubRoute.meeting(clubId: club.id, meetingId: m.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next meeting").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    MeetingSummary(meeting: m)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            RsvpButtons(mine: m.mine(me)) { response in
                await perform($error) { try await api.rsvp(meetingId: m.id, response: response) }
                await load()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    // MARK: Tiles and members

    private func tiles(_ club: AuroraAPI.ClubDetail) -> [ClubTile] {
        let vote = ClubHub.vote(openRound)
        return [
            // Gone when an admin switched it off, and the club's books take its place.
            chat.map(chatTile) ?? ClubTile(place: .club(.books(club.id)), title: "Books", symbol: "book",
                                           status: ClubHub.books(upNext: club.upNext.first?.book.title, finished: pastBooks.count)),
            ClubTile(place: .club(.vote(club.id)), title: "Vote", symbol: "checkmark.square", status: vote.line,
                     badge: vote.yourTurn ? 1 : nil, badgeLabel: vote.yourTurn ? "Your turn" : nil),
            ClubTile(place: .club(.library(club.id)), title: "Library", symbol: "books.vertical", status: ClubHub.library(count: freeBooks)),
            ClubTile(place: .club(.meetings(club.id)), title: "Meetings", symbol: "calendar",
                     status: ClubHub.meetings(next: club.meetings.first.map { ($0.startsAt, $0.timezone) })),
            ClubTile(place: .club(.wishlists(club.id)), title: "Wishlists", symbol: "heart",
                     status: ClubHub.wishlists(overlaps: overlaps.count, lists: wishlists.count)),
            ClubTile(place: .club(.polls(club.id)), title: "Polls", symbol: "chart.bar", status: ClubHub.polls(open: polls.filter(\.isOpen).count)),
        ]
    }

    private func chatTile(_ chat: Conversation) -> ClubTile {
        let last = chat.last.map { _ in Chat.preview(chat, me: me, filter: notificationsModel?.filterProfanity ?? true) }
        let new = chat.muted ? 0 : chat.unread
        return ClubTile(place: .chat(.conversation(chat.id)), title: "Chat", symbol: "bubble.left", status: ClubHub.chat(last: last),
                        badge: new > 0 ? new : nil, badgeLabel: new > 0 ? "\(new) new" : nil)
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
            if detail.myRole.isAdmin { openReports = await api.openReportCount(clubId: clubId) }
            // The club's color fills the page; without one it's lit by the book.
            if ClubRoom.theme(detail.look) == nil, let url = detail.current?.book.coverURL, backdrop == nil {
                backdrop = await CoverLoader.image(for: url)
            }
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
