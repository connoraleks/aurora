import SwiftUI

/// A club's page as a hub (Connor's pick, 2026-12-19, replacing four numbered sections),
/// matching the website's /clubs/[id]: the first card answers "this week" (the book with
/// Discussion and Log, the next meeting with RSVP), and one list under it opens everything
/// else, each row with a short status (ClubHub). Every club action lives in the ••• menu.
/// The cover and title open the book's page; where everyone is in it is on ClubBooksView, the
/// members on ClubPeopleView.
struct ClubView: View {
    let api: AuroraAPI
    let clubId: UUID
    /// Opens Invite people as soon as the club loads (Home's "Invite your club" button).
    var opensInvites = false
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var club: AuroraAPI.ClubDetail?
    @State private var progress: [MemberProgress] = []
    @State private var board: [BoardRow] = []
    /// Completed quests: seals under the name.
    @State private var quests: [QuestRow] = []
    /// The club's goal for the year (this year, or next year in December), set or not.
    @State private var goal: ClubGoalRow?
    @State private var superlatives = ClubSuperlatives.none
    @State private var polls: [Poll] = []
    @State private var openRound: BookRound?
    @State private var pastBooks: [ClubBook] = []
    /// Unread comments and replies per club book (what keeps the Clubs badge lit).
    @State private var unread: [UUID: Int] = [:]
    @State private var overlaps: [WishlistOverlap] = []
    @State private var wishlists: [ClubWishlistShare] = []
    @State private var openReports = 0
    @State private var me: UUID?
    @State private var loaded = false
    @State private var error: String?
    @State private var choosingBook = false
    /// Where a book chosen in the sheet goes: "current" (Reading now) or "upcoming" (Up next).
    @State private var chooseAs = "current"
    @State private var confirmingReplace = false
    @State private var showsInvites = false
    @State private var openedInvites = false
    @State private var reporting = false
    @State private var scheduling = false
    @State private var showsSettings = false
    /// Set when you leave or delete the club from settings: the page closes once the sheet has.
    @State private var leftClub = false
    /// The new poll form, straight from the ••• menu. Once a poll is made its page opens.
    @State private var startingPoll = false
    @State private var madePoll = false
    /// A page the ••• menu opens (Reports), or the polls after a new one: menus can't hold
    /// NavigationLinks.
    @State private var opened: MenuPage?
    @State private var backdrop: UIImage?
    /// The current book's log sheet, opened straight from this page.
    @State private var logging: ShelfEntry?

    enum MenuPage: Hashable, Identifiable {
        case polls, reports
        var id: Self { self }
    }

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
                ContentUnavailableView("Club not found", systemImage: "person.3", description: Text("You may have left this club."))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground(cover: backdrop)
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let club { clubMenu(club) }
            }
        }
        .navigationDestination(item: $opened) { page in
            switch page {
            case .polls: PollsView(api: api, clubId: clubId)
            case .reports: ClubReportsView(api: api, clubId: clubId)
            }
        }
        .task { await load() }
        .task { notificationsModel?.seen(club: clubId) }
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
        .sheet(isPresented: $showsInvites) {
            if let club { InvitesSheet(api: api, clubId: club.id, invites: club.invites, canGrantAdmin: club.myRole == .owner) { await load() } }
        }
        .sheet(isPresented: $startingPoll, onDismiss: {
            guard madePoll else { return }
            madePoll = false
            opened = .polls
        }) {
            NewPollSheet(api: api, clubId: clubId) { madePoll = true }
        }
        .sheet(isPresented: $scheduling) {
            if let club { MeetingFormSheet(api: api, clubId: club.id, books: club.books, meeting: nil) { _ in await load() } }
        }
        .sheet(isPresented: $showsSettings, onDismiss: { if leftClub { dismiss() } }) {
            if let club {
                ClubSettingsView(api: api, club: club, me: me, superlatives: superlatives.enabled, startsAtSuperlatives: false) { await load() } onGone: { leftClub = true }
            }
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(api: api, subject: .club, subjectId: clubId, title: "Report club")
        }
        .sheet(item: $logging) { entry in
            LogProgressSheet(api: api, entry: entry, via: .club) {
                await shelf.refresh()
                await load()
            }
        }
        .errorAlert($error)
    }

    /// Every club action in one place, grouped: the club's jobs for admins, then settings and
    /// the rest. The website's ClubMenu has the same rows.
    private func clubMenu(_ club: AuroraAPI.ClubDetail) -> some View {
        Menu {
            if club.myRole.isAdmin {
                Section("For the club") {
                    Button("Invite people", systemImage: "person.badge.plus") { showsInvites = true }
                    if let current = club.current {
                        Menu("Choose a book", systemImage: "book") {
                            Button("Add to Up next", systemImage: "text.badge.plus") { choose("upcoming") }
                            Button("Replace \(current.book.title)…", systemImage: "arrow.triangle.2.circlepath") { confirmingReplace = true }
                        }
                    } else {
                        Button("Choose a book", systemImage: "book") { choose("current") }
                    }
                    Button("Schedule a meeting", systemImage: "calendar.badge.plus") { scheduling = true }
                    startPollButton
                }
            } else {
                // Any member can ask the club something.
                Section { startPollButton }
            }
            Section {
                Button("Club settings", systemImage: "gearshape") { showsSettings = true }
                if club.myRole.isAdmin {
                    Button(openReports > 0 ? "Reports (\(openReports))" : "Reports", systemImage: "flag") { opened = .reports }
                }
                Link(destination: AppConfig.webURL.appending(path: "clubs/\(club.id.uuidString.lowercased())")) {
                    Label("Open on the web", systemImage: "safari")
                }
                if !club.myRole.isAdmin {
                    Button("Report club", systemImage: "flag") { reporting = true }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
        }
        .accessibilityLabel("Club options")
    }

    private var startPollButton: some View {
        Button("Start a poll", systemImage: "chart.bar") { startingPoll = true }
    }

    /// One column when flat. Half open like a book: the club and this week on the left, the
    /// list on the right.
    private func content(_ club: AuroraAPI.ClubDetail) -> some View {
        PageColumns(flat: .stacked(spacing: 20)) {
            VStack(alignment: .leading, spacing: 20) {
                clubHeader(club)
                thisWeek(club)
            }
        } trailing: {
            rows(club)
        }
    }

    private func clubHeader(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // The count opens the members, as on the website.
            NavigationLink(value: ClubRoute.people(club.id)) {
                HStack(spacing: 5) {
                    Overline("Club · \(club.members.count) \(club.members.count == 1 ? "member" : "members")")
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The 44 pt tap area takes up the room of the line it is drawn as.
            .padding(.vertical, -14)
            .accessibilityLabel("Club · \(club.members.count) \(club.members.count == 1 ? "member" : "members")")
            .accessibilityHint("Opens the club's people")
            HStack(alignment: .center, spacing: 14) {
                ClubEmblemView(look: club.look, clubName: club.name, size: 64)
                Text(club.name).font(Theme.display(34)).foregroundStyle(Theme.ink).lineLimit(3).minimumScaleFactor(0.7)
            }
            ClubMottoView(look: club.look)
            if let d = club.description, !d.isEmpty {
                Text(d).foregroundStyle(Theme.inkMuted)
            }
            ClubSeals(quests: quests)
        }
        .padding(.top, 4)
    }

    private func choose(_ status: String) {
        chooseAs = status
        choosingBook = true
    }

    // MARK: This week

    private func thisWeek(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let current = club.current {
                currentBook(current, club: club)
            } else {
                EmptyNote("No book picked yet", detail: club.myRole.isAdmin ? "Choose the club's next read, or put a few up next." : "An admin will pick the next read.")
                if club.myRole.isAdmin {
                    Button("Choose a book") { choose("current") }.buttonStyle(.smallPill(selected: true))
                }
            }
            RowDivider()
            nextMeeting(club)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("This week")
    }

    private func currentBook(_ current: ClubBook, club: AuroraAPI.ClubDetail) -> some View {
        let mine = shelf.entry(bookId: current.bookId)
        let standing = ClubHub.standing(
            progress.map { ClubHub.Standing(userId: $0.userId, percent: $0.progressPercent) },
            me: me,
            nameOf: { club.name(of: $0) }
        )
        let finishBy = current.finishBy.flatMap(DateFormatting.monthDay).map { "Finish by \($0)" }
        // At accessibility sizes the cover goes above the title and buttons.
        return AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))) {
            BookCoverLink(bookId: current.bookId, book: current.book, width: 64)
            VStack(alignment: .leading, spacing: 4) {
                BookTitleLink(bookId: current.bookId, title: current.book.title, size: 20)
                AuthorLinks(authors: current.book.authors, font: .footnote, trailing: finishBy)
                // A full 44 pt row with a chevron, so it reads as something to tap.
                NavigationLink(value: ClubRoute.books(club.id)) {
                    HStack(spacing: 4) {
                        Text(standing).font(.caption).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows where everyone is")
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
    }

    @ViewBuilder
    private func nextMeeting(_ club: AuroraAPI.ClubDetail) -> some View {
        if let m = club.meetings.first {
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
                    act { try await api.rsvp(meetingId: m.id, response: response) }
                }
            }
        } else {
            SectionHeaderRow(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next meeting").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    Text(club.myRole.isAdmin ? "Nothing scheduled yet." : "Nothing scheduled yet. An admin will set one.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            } trailing: {
                if club.myRole.isAdmin {
                    Button("Schedule") { scheduling = true }.buttonStyle(.smallPill)
                }
            }
        }
    }

    // MARK: The list

    private func rows(_ club: AuroraAPI.ClubDetail) -> some View {
        let vote = ClubHub.vote(title: openRound?.title, status: openRound?.status)
        let pastUnread = pastBooks.reduce(0) { $0 + (unread[$1.id] ?? 0) }
        let ranked = board.map { ClubHub.Week(userId: $0.userId, days: $0.daysThisWeek) }
        var items: [HubRow] = [
            HubRow(route: .vote(club.id), title: "Next book vote", status: vote.line, badge: vote.badge),
            HubRow(route: .polls(club.id), title: "Polls", status: ClubHub.polls(open: polls.filter(\.isOpen).count)),
            HubRow(route: .wishlists(club.id), title: "Wishlists",
                   status: ClubHub.wishlists(overlaps: overlaps.count, top: overlaps.first?.title, lists: wishlists.count)),
            HubRow(route: .meetings(club.id), title: "Meetings", status: ClubHub.meetings(shown: club.meetings.count)),
            HubRow(route: .books(club.id), title: "Books",
                   status: ClubHub.books(upNext: club.upNext.first?.book.title, finished: pastBooks.count),
                   badge: pastUnread > 0 ? "\(pastUnread > 99 ? "99+" : String(pastUnread)) new" : nil),
            HubRow(route: .people(club.id), title: "People",
                   status: ClubHub.people(members: club.members.count, ranked: ranked, me: me, nameOf: { club.name(of: $0) })),
        ]
        if let goal, goal.goal != nil || goal.canEdit {
            items.append(HubRow(route: .goal(club.id), title: "Club goal",
                                status: goal.goal.map(ClubGoal.progressText) ?? "Set a \(String(goal.year)) goal"))
        }
        return VStack(spacing: 0) {
            ForEach(items) { item in
                NavigationLink(value: item.route) { HubRowView(row: item) }
                    .buttonStyle(.plain)
                if item.id != items.last?.id { RowDivider() }
            }
        }
        .glassPanel(padding: 0)
    }

    // MARK: Loading

    private func load() async {
        do {
            me = try? await api.currentUserId()
            guard let detail = try await api.club(clubId) else {
                // Left or deleted from somewhere else (its People page): close, as settings does.
                if club != nil { dismiss() }
                club = nil
                loaded = true
                return
            }
            club = detail
            if opensInvites, !openedInvites, detail.myRole.isAdmin {
                openedInvites = true
                showsInvites = true
            }
            async let pollsTask: [Poll] = api.polls(clubId: clubId, limit: 5)
            async let roundsTask: [BookRound] = api.rounds(clubId: clubId)
            async let overlapTask: [WishlistOverlap] = api.wishlistOverlap(clubId: clubId)
            async let wishlistsTask: [ClubWishlistShare] = api.clubWishlists(clubId: clubId)
            async let boardTask: [BoardRow] = api.clubLeaderboard(clubId: clubId)
            async let questsTask: [QuestRow] = api.clubQuests(clubId: clubId)
            async let goalTask: ClubGoalRow? = api.clubGoal(clubId: clubId)
            async let superlativesTask: ClubSuperlatives = api.clubSuperlatives(clubId)
            async let pastTask: [ClubBook] = api.finishedClubBooks(clubId: clubId)
            async let unreadTask: [UUID: Int] = api.clubDiscussionUnread(clubId: clubId)
            if let current = detail.current {
                progress = (try? await api.membersProgress(bookId: current.bookId, userIds: detail.members.map(\.userId))) ?? []
            } else {
                progress = []
            }
            board = (try? await boardTask) ?? []
            quests = (try? await questsTask) ?? []
            goal = (try? await goalTask) ?? nil
            superlatives = await superlativesTask
            pastBooks = (try? await pastTask) ?? []
            unread = (try? await unreadTask) ?? [:]
            polls = (try? await pollsTask) ?? []
            openRound = ((try? await roundsTask) ?? []).first { $0.status != "closed" }
            overlaps = (try? await overlapTask) ?? []
            wishlists = (try? await wishlistsTask) ?? []
            if detail.myRole.isAdmin { openReports = await api.openReportCount(clubId: clubId) }
            if let url = detail.current?.book.coverURL, backdrop == nil {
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

/// One row of the club page's list: a name, a short status, a badge when something waits.
struct HubRow: Identifiable {
    let route: ClubRoute
    let title: String
    let status: String
    var badge: String?
    var id: String { title }
}

struct HubRowView: View {
    let row: HubRow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the badge goes under the status and the status wraps in full,
        // so a long vote or book title is never cut off in the folded Duo's narrow column.
        let large = typeSize.isAccessibilitySize
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: large ? 6 : 2) {
                Text(row.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(row.status).font(.caption).foregroundStyle(Theme.inkMuted)
                    .lineLimit(large ? nil : 1)
                    .fixedSize(horizontal: false, vertical: large)
                if large, let badge = row.badge { badgeView(badge) }
            }
            Spacer(minLength: 8)
            if !large, let badge = row.badge { badgeView(badge) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func badgeView(_ badge: String) -> some View {
        Text(badge)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.bg)
            .background(Capsule().fill(Theme.accent))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// "Discussion" plus "3 new" when that book has unread comments or replies.
struct DiscussionLabel: View {
    let unread: Int?

    var body: some View {
        HStack(spacing: 6) {
            Text("Discussion")
            if let n = unread, n > 0 {
                Text("\(n > 99 ? "99+" : String(n)) new")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .foregroundStyle(Theme.bg)
                    .background(Capsule().fill(Theme.accent))
            }
        }
    }
}
