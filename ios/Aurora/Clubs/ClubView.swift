import SwiftUI

/// A club's page, matching the website's /clubs/[id], in four numbered sections that follow
/// how a club runs: 1 this book (where everyone is), 2 the next meeting, 3 choosing the next
/// book (vote, wishlists, polls, up next), 4 people (leaderboard, members, invites, reports).
struct ClubView: View {
    let api: AuroraAPI
    let clubId: UUID
    /// Opens Invite people as soon as the club loads (Home's "Invite your club" button).
    var opensInvites = false
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var club: AuroraAPI.ClubDetail?
    @State private var progress: [MemberProgress] = []
    @State private var race: [RaceRow] = []
    @State private var board: [BoardRow] = []
    /// Running quests (bars under this book) and completed ones (seals under the name).
    @State private var quests: [QuestRow] = []
    /// The club's goal for the year (this year, or next year in December), set or not.
    @State private var goal: ClubGoalRow?
    @State private var superlatives = ClubSuperlatives.none
    @State private var readingIds: Set<UUID> = []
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
    /// Settings opened from "Turn on superlatives" start at that switch.
    @State private var settingsAtSuperlatives = false
    /// Set when you leave or delete the club from settings: the page closes once the sheet has.
    @State private var leftClub = false
    @Environment(\.dismiss) private var dismiss
    @State private var backdrop: UIImage?
    /// The current book's log sheet, opened straight from this page.
    @State private var logging: ShelfEntry?
    /// A club book as a picture to share (drawn by the website).
    @State private var picture: ShareCard.Request?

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
                if let club {
                    Menu {
                        if club.myRole.isAdmin {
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
                            Divider()
                        }
                        Button("Club settings", systemImage: "gearshape") { showsSettings = true }
                        Link(destination: AppConfig.webURL.appending(path: "clubs/\(club.id.uuidString.lowercased())")) {
                            Label("Open on the web", systemImage: "safari")
                        }
                        if !club.myRole.isAdmin {
                            Button("Report club", systemImage: "flag") { reporting = true }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("Club options")
                }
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
        .sheet(isPresented: $scheduling) {
            if let club { MeetingFormSheet(api: api, clubId: club.id, books: club.books, meeting: nil) { _ in await load() } }
        }
        .sheet(isPresented: $showsSettings, onDismiss: { settingsAtSuperlatives = false; if leftClub { dismiss() } }) {
            if let club {
                ClubSettingsView(api: api, club: club, me: me, superlatives: superlatives.enabled, startsAtSuperlatives: settingsAtSuperlatives) { await load() } onGone: { leftClub = true }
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
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .errorAlert($error)
    }

    /// One column when flat. Half open like a book: the club and its book on the left, the
    /// meetings, activity and people on the right.
    private func content(_ club: AuroraAPI.ClubDetail) -> some View {
        PageColumns(flat: .stacked(spacing: 20)) {
            VStack(alignment: .leading, spacing: 20) {
                clubHeader(club)
                ClubGoalCard(clubId: club.id, row: goal)
                readingNow(club)
            }
        } trailing: {
            VStack(alignment: .leading, spacing: 20) {
                meetings(club)
                activity(club)
                people(club)
            }
        }
    }

    private func clubHeader(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Overline("Club · \(club.members.count) \(club.members.count == 1 ? "member" : "members")")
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

    // MARK: Reading now

    private func readingNow(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "1 · This book") {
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
                if !pastBooks.isEmpty {
                    RowDivider()
                    pastBooksList(club)
                }
            }
        }
    }

    /// "Discussion" plus "3 new" when that book has unread comments or replies.
    private func discussionLabel(_ clubBookId: UUID) -> some View {
        HStack(spacing: 6) {
            Text("Discussion")
            if let n = unread[clubBookId], n > 0 {
                Text("\(n > 99 ? "99+" : String(n)) new")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .foregroundStyle(Theme.bg)
                    .background(Capsule().fill(Theme.accent))
            }
        }
    }

    /// Finished books, so their discussions stay reachable: any with unread comments first, five at most.
    private func pastBooksList(_ club: AuroraAPI.ClubDetail) -> some View {
        let hasNew: (ClubBook) -> Bool = { (unread[$0.id] ?? 0) > 0 }
        let shown = Array((pastBooks.filter(hasNew) + pastBooks.filter { !hasNew($0) }).prefix(5))
        let more = pastBooks.count - shown.count
        return VStack(alignment: .leading, spacing: 10) {
            Text("Past books").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            ForEach(shown) { cb in
                HStack(spacing: 12) {
                    BookCoverView(title: cb.book.title, author: cb.book.authors.first, url: cb.book.coverURL, width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cb.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(cb.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: cb.id)) { discussionLabel(cb.id) }
                        .buttonStyle(.smallPill(selected: (unread[cb.id] ?? 0) > 0))
                        .accessibilityLabel(unread[cb.id].map { "Discussion for \(cb.book.title), \($0) new" } ?? "Discussion for \(cb.book.title)")
                }
            }
            if more > 0 {
                Text("\(more) older \(more == 1 ? "book" : "books") not shown").font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
    }

    private func currentBook(_ current: ClubBook, club: AuroraAPI.ClubDetail) -> some View {
        let mine = shelf.entry(bookId: current.bookId)
        // At accessibility sizes the cover goes above the title and buttons.
        return AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))) {
            BookCoverView(title: current.book.title, author: current.book.authors.first, url: current.book.coverURL, width: 84)
            VStack(alignment: .leading, spacing: 6) {
                Text(current.book.title).font(Theme.display(22)).foregroundStyle(Theme.ink).lineLimit(3)
                Text(current.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(2)
                if let finishBy = current.finishBy, let label = DateFormatting.monthDay(finishBy) {
                    Text("Finish by \(label)").font(.footnote).foregroundStyle(Theme.inkFaint)
                }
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
        NavigationLink(value: ClubRoute.discussion(clubId: club.id, clubBookId: current.id)) { discussionLabel(current.id) }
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
            Button("Mark finished") { act { try await api.setClubBookStatus(clubId: club.id, clubBookId: current.id, status: "finished") } }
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
                    }
                }
            }
        }
    }

    private func upNext(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Up next").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            ForEach(club.upNext) { cb in
                HStack(spacing: 12) {
                    BookCoverView(title: cb.book.title, author: cb.book.authors.first, url: cb.book.coverURL, width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cb.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(cb.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button("Share as picture", systemImage: "square.and.arrow.up") {
                            picture = ShareCard.Request(.clubPick(clubBookId: cb.id, bookId: cb.bookId, clubName: club.name, title: cb.book.title))
                        }
                        if club.myRole.isAdmin {
                            Button("Start reading it now", systemImage: "play") {
                                act { try await api.setClubBookStatus(clubId: club.id, clubBookId: cb.id, status: "current") }
                            }
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                act { try await api.setClubBookStatus(clubId: club.id, clubBookId: cb.id, status: "remove") }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options for \(cb.book.title)")
                    // A 44 pt tap area that takes up the room of the 32 pt mark it is drawn as.
                    .padding(-6)
                }
            }
        }
    }

    // MARK: Meetings

    private func meetings(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "2 · Next meeting") {
            HStack(spacing: 14) {
                NavigationLink(value: ClubRoute.meetings(club.id)) { Text("All") }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                if club.myRole.isAdmin { CardAction("Schedule") { scheduling = true } }
            }
        } content: {
            if club.meetings.isEmpty {
                EmptyNote("Nothing scheduled", detail: club.myRole.isAdmin ? "Schedule the next meeting and members can RSVP." : "An admin will schedule the next one.")
            } else {
                VStack(spacing: 0) {
                    ForEach(club.meetings) { m in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink(value: ClubRoute.meeting(clubId: club.id, meetingId: m.id)) {
                                MeetingSummary(meeting: m).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            RsvpButtons(mine: m.mine(me)) { response in
                                act { try await api.rsvp(meetingId: m.id, response: response) }
                            }
                        }
                        .padding(.vertical, 12)
                        if m.id != club.meetings.last?.id { RowDivider() }
                    }
                }
            }
        }
    }

    // MARK: Activity

    private func activity(_ club: AuroraAPI.ClubDetail) -> some View {
        let open = polls.filter(\.isOpen).prefix(2)
        // An idle "No round open" row next to a live poll reads as broken: while a poll is
        // running and no vote round is, the poll stands in for the vote and the row folds
        // into a quiet "Book vote" link beside "All polls". Same rule on the website.
        let showsVoteRow = openRound != nil || open.isEmpty
        return SectionCard(title: "3 · Choosing the next book") {
            VStack(alignment: .leading, spacing: 16) {
                if !club.upNext.isEmpty {
                    upNext(club)
                    RowDivider()
                }
                if showsVoteRow {
                    NavigationLink(value: ClubRoute.vote(club.id)) {
                        // The pill goes under the words at accessibility sizes.
                        SectionHeaderRow(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Next book vote").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(roundStatus).font(.caption).foregroundStyle(Theme.inkMuted)
                            }
                        } trailing: {
                            Text(openRound == nil ? "View" : openRound?.status == "voting" ? "Vote" : "Nominate")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .foregroundStyle(openRound == nil ? Theme.ink : Theme.primaryInk)
                                .background(Capsule().fill(openRound == nil ? AnyShapeStyle(Theme.surface) : AnyShapeStyle(Theme.primary)))
                                .overlay { if openRound == nil { Capsule().stroke(Theme.line) } }
                                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink(value: ClubRoute.wishlists(club.id)) {
                    SectionHeaderRow(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wishlist overlap").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(overlapStatus).font(.caption).foregroundStyle(Theme.inkMuted)
                                .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                        }
                    } trailing: {
                        Text(wishlists.contains { $0.userId == me } ? "See overlap" : "Bring yours")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(Theme.ink)
                            .background(Capsule().fill(Theme.surface))
                            .overlay { Capsule().stroke(Theme.line) }
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(Array(open)) { poll in
                    RowDivider()
                    PollCard(poll: poll, me: me, canManage: false) { option, on in
                        act { try await api.vote(optionId: option, on: on) }
                    }
                }
                HStack(spacing: 20) {
                    NavigationLink(value: ClubRoute.polls(club.id)) { Text(open.isEmpty ? "Start a poll" : "All polls") }
                    if !showsVoteRow {
                        NavigationLink(value: ClubRoute.vote(club.id)) { Text("Book vote") }
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
    }

    private var roundStatus: String {
        guard let r = openRound else { return "No round open" }
        return r.status == "nominating" ? "\(r.title): nominations open" : "\(r.title): voting open"
    }

    private var overlapStatus: String {
        if let top = overlaps.first {
            return "\(overlaps.count) \(overlaps.count == 1 ? "book" : "books") on 2+ lists, top: \(top.title)"
        }
        return "\(wishlists.count) \(wishlists.count == 1 ? "list" : "lists") brought"
    }

    // MARK: People

    private func people(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "4 · People") {
            if club.myRole.isAdmin { CardAction("Invite") { showsInvites = true } }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                if superlatives.enabled {
                    ClubSuperlativesView(state: superlatives, club: club, me: me)
                    RowDivider()
                }
                if !board.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Leaderboard · this week").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                        LeaderboardView(rows: board, club: club, me: me)
                    }
                    RowDivider()
                }
                SectionHeaderRow(alignment: .center) {
                    Text("Members · \(club.members.count)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                } trailing: {
                    Button(club.myRole.isAdmin ? "Manage" : "Settings") { showsSettings = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                members(club)
                if !superlatives.enabled, superlatives.canEdit {
                    RowDivider()
                    ClubSuperlativesOffer {
                        settingsAtSuperlatives = true
                        showsSettings = true
                    }
                }
                if club.myRole.isAdmin {
                    NavigationLink(value: ClubRoute.reports(club.id)) {
                        Text(openReports > 0 ? "Reports (\(openReports))" : "Reports")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func members(_ club: AuroraAPI.ClubDetail) -> some View {
        VStack(spacing: 0) {
            ForEach(club.members) { m in
                if let profile = m.profile {
                    PersonRowView(person: Person(id: m.userId, username: profile.username, displayName: profile.displayName, avatarUrl: profile.avatarUrl)) {
                        if m.role != .member { TagBadge(text: m.role.rawValue.capitalized, accent: m.role == .owner) }
                    }
                } else {
                    Text("Former member").font(.subheadline).foregroundStyle(Theme.inkFaint).padding(.vertical, 8)
                }
                if m.id != club.members.last?.id { RowDivider() }
            }
        }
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
            async let readingTask: [ReadingNow] = api.readingNow(userIds: detail.members.map(\.userId))
            async let questsTask: [QuestRow] = api.clubQuests(clubId: clubId)
            async let goalTask: ClubGoalRow? = api.clubGoal(clubId: clubId)
            async let superlativesTask: ClubSuperlatives = api.clubSuperlatives(clubId)
            async let pastTask: [ClubBook] = api.finishedClubBooks(clubId: clubId)
            async let unreadTask: [UUID: Int] = api.clubDiscussionUnread(clubId: clubId)
            if let current = detail.current {
                progress = (try? await api.membersProgress(bookId: current.bookId, userIds: detail.members.map(\.userId))) ?? []
                race = (try? await api.clubRace(clubBookId: current.id)) ?? []
            } else {
                progress = []
                race = []
            }
            board = (try? await boardTask) ?? []
            quests = (try? await questsTask) ?? []
            goal = (try? await goalTask) ?? nil
            superlatives = await superlativesTask
            pastBooks = (try? await pastTask) ?? []
            unread = (try? await unreadTask) ?? [:]
            readingIds = Set(((try? await readingTask) ?? []).map(\.user.id))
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
