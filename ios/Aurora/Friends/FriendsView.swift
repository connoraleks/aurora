import SwiftUI

/// What the Friends half of Social last loaded. SocialView keeps it, so switching to Clubs
/// and back shows the feed at once instead of loading it again.
@Observable final class FriendsData {
    /// Your place in this week's league and your duels, for the card that opens them.
    var league = League()
    var duels: [Duel] = []
    var overview = FriendsOverview()
    var activity: [FriendActivity] = []
    /// Friends' new achievements, shown in the same timeline as their progress.
    var achievements: [AchievementFeedItem] = []
    /// Quotes friends saved lately, one line per friend, book and day, in the same timeline.
    var quoteSaves: [QuoteFeedItem] = []
    var readingNow: [ReadingNow] = []
    /// Cheers you received lately, cleared from Home or not: rows in Friend activity.
    var cheers: [CheerReceived] = []
    /// Bumped to scroll to Friend activity (Home's cheers line, a cheer notification).
    var showCheers = 0
    /// Buddy reads, books friends recommended, and notes waiting or just reached.
    var inbox = FriendInbox()
    var filterProfanity = true
    var me: UUID?
    var loaded = false
}

/// Social's Friends half, matching the website's /friends: requests, what friends are
/// reading, finding people, your friends, sent requests and blocked people. SocialView owns
/// the navigation stack; this is its first screen while the switch is on Friends.
struct FriendsView: View {
    let api: AuroraAPI
    let data: FriendsData
    @Binding var section: SocialSection
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @State private var query = ""
    @State private var results: [Person] = []
    @State private var searching = false
    @State private var error: String?

    private var league: League {
        get { data.league }
        nonmutating set { data.league = newValue }
    }
    private var duels: [Duel] {
        get { data.duels }
        nonmutating set { data.duels = newValue }
    }
    private var overview: FriendsOverview {
        get { data.overview }
        nonmutating set { data.overview = newValue }
    }
    private var activity: [FriendActivity] {
        get { data.activity }
        nonmutating set { data.activity = newValue }
    }
    private var achievements: [AchievementFeedItem] {
        get { data.achievements }
        nonmutating set { data.achievements = newValue }
    }
    private var quoteSaves: [QuoteFeedItem] {
        get { data.quoteSaves }
        nonmutating set { data.quoteSaves = newValue }
    }
    private var readingNow: [ReadingNow] {
        get { data.readingNow }
        nonmutating set { data.readingNow = newValue }
    }
    private var me: UUID? {
        get { data.me }
        nonmutating set { data.me = newValue }
    }
    private var loaded: Bool {
        get { data.loaded }
        nonmutating set { data.loaded = newValue }
    }

    @State private var width: CGFloat = 0
    @State private var showAllFeed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Timeline rows shown before "Show more", as on the website.
    private static let feedShown = 8
    private static let activityAnchor = "activity"

    private struct CheersScroll: Equatable {
        let request: Int
        let ready: Bool
        let loaded: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Wait for the width, so the page isn't built once narrow and again wide.
                if width > 0 {
                    VStack(alignment: .leading, spacing: 16) {
                        SocialSwitch(section: $section)
                        page
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 1180)
                    .frame(maxWidth: .infinity)
                } else {
                    // An empty scroll view has no width to report, so the page would never appear.
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
            }
            // Home's cheers line or a cheer notification: once the cheers are loaded, show the feed.
            .task(id: CheersScroll(request: data.showCheers, ready: width > 0 && !data.cheers.isEmpty, loaded: loaded)) {
                guard data.showCheers > 0, width > 0, !data.cheers.isEmpty else {
                    // Nothing to show: don't jump there later when a cheer comes in.
                    if loaded && data.cheers.isEmpty { data.showCheers = 0 }
                    return
                }
                // Let the page lay out first, or the card isn't there to scroll to yet.
                try? await Task.sleep(for: .milliseconds(150))
                withAnimation(.snappy) { proxy.scrollTo(Self.activityAnchor, anchor: .top) }
                data.showCheers = 0
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .coverBackdrop(heroBooks.first?.coverURL)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .floatingNavigationBar()
        .usageScreen("Friends")
        .usageNoResults(.people, when: query.trimmingCharacters(in: .whitespaces).count >= 2 && !searching && results.isEmpty)
        .refreshable { await load() }
        .task { if !loaded { await load() } }
        // Opening this half marks friend requests and duel news read.
        .task { notificationsModel?.seen(friends: true) }
        .task(id: query) { await search() }
        .errorAlert($error)
    }

    /// Laid out like a book's page (BookPageLayout): one column on a phone, two columns of
    /// cards on an unfolded Duo, and the header with what needs you beside the cards wider.
    @ViewBuilder private var page: some View {
        switch BookPageLayout(width: width, largeText: typeSize.isAccessibilitySize) {
        case .single:
            VStack(spacing: 16) {
                hero
                sideCards
                activityCard
                friendsCard
                findPeople
                if !overview.blocked.isEmpty { blockedCard }
            }
        case .twoCards:
            VStack(spacing: 16) {
                hero
                // A short timeline takes Your friends under it, so neither column runs on alone.
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        sideCards
                        if !shortFeed { friendsCard }
                        findPeople
                        if !overview.blocked.isEmpty { blockedCard }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        activityCard
                        if shortFeed { friendsCard }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        case .sideBySide(let twoCards):
            // Half open like a book, the gutter between the two sides sits on the crease.
            PageColumns {
                VStack(spacing: 16) {
                    hero
                    sideCards
                }
            } trailing: {
                if twoCards {
                    HStack(alignment: .top, spacing: 16) {
                        activityCard.frame(maxWidth: .infinity)
                        VStack(spacing: 16) {
                            friendsCard
                            findPeople
                            if !overview.blocked.isEmpty { blockedCard }
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 16) {
                        activityCard
                        friendsCard
                        findPeople
                        if !overview.blocked.isEmpty { blockedCard }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: Sections

    /// Few enough timeline rows that the card is short beside the other column.
    private var shortFeed: Bool { feed.count < 4 }

    /// What friends are reading right now, then what they read last: the covers up top and
    /// the color behind the page.
    private var heroBooks: [BookSummary] {
        (readingNow.map(\.book) + activity.compactMap(\.book) + quoteSaves.map(\.book)).distinctBooks()
    }

    private var hero: some View {
        let count = overview.friends.count
        let meta = [
            count > 0 ? "\(count) \(count == 1 ? "friend" : "friends")" : nil,
            readingNow.isEmpty ? nil : "\(readingNow.count) reading now",
        ].compactMap { $0 }.joined(separator: " · ")
        return SocialHero(
            title: "Your friends",
            meta: meta,
            description: "Friends see your library and progress, even outside a club.",
            books: heroBooks,
            people: overview.friends.map(\.person)
        )
    }

    /// What needs you, beside the header on a wide screen: who's reading now, requests, the league.
    @ViewBuilder private var sideCards: some View {
        if !readingNow.isEmpty { readingNowCard }
        FriendInboxCards(api: api, inbox: data.inbox, me: me, filterProfanity: data.filterProfanity) { await loadInbox() }
        if !overview.incoming.isEmpty { requests }
        if loaded { LeagueSummaryCard(league: league, duels: duels, me: me) }
    }

    private var readingNowCard: some View {
        BookPageCard(title: "Reading now") {
            HStack(spacing: 6) {
                Circle().fill(Theme.success).frame(width: 7, height: 7)
                Text("Book open").font(.caption).foregroundStyle(Theme.inkFaint)
            }
        } content: {
            VStack(spacing: 0) {
                ForEach(readingNow) { row in
                    HStack(spacing: 12) {
                        NavigationLink(value: PersonRoute(username: row.user.username)) {
                            HStack(spacing: 12) {
                                PresenceAvatar(person: row.user, reading: true, size: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.user.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                    // Two lines in a narrow column, so "for 18 min" isn't cut off.
                                    Text("\(row.book.title) · \(row.readingFor)").font(.caption).foregroundStyle(Theme.inkMuted)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        NavigationLink(value: BookRoute(bookId: row.book.id)) {
                            BookCoverView(title: row.book.title, author: row.book.authors.first, url: row.book.coverURL, width: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(row.book.title)
                    }
                    .padding(.vertical, 8)
                    if row.id != readingNow.last?.id { RowDivider() }
                }
            }
        }
    }

    private var findPeople: some View {
        BookPageCard(title: "Find people") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                        // Leaves the field the room at accessibility sizes.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    TextField("Name or @username", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            // Clearing is a step in typing a new search: the keyboard stays.
                            KeyboardDismissal.keepOpen()
                            query = ""
                        } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkFaint) }
                            .accessibilityLabel("Clear search")
                    }
                }
                .glassField()
                if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    VStack(alignment: .leading, spacing: 0) {
                        if searching && results.isEmpty {
                            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
                        } else if results.isEmpty {
                            Text("Nobody found.").font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                        ForEach(results) { p in
                            PersonRowView(person: p) {
                                if !overview.knownIds.contains(p.id) {
                                    Button("Add") { act { try await api.addFriend(p.id) } }
                                        .buttonStyle(.smallPill)
                                }
                            }
                            if p.id != results.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
    }

    private var requests: some View {
        BookPageCard(title: overview.incoming.count == 1 ? "A friend request" : "\(overview.incoming.count) friend requests") {
            VStack(spacing: 0) {
                ForEach(overview.incoming) { link in
                    PersonRowView(person: link.person) {
                        Button("Accept") { act { try await api.acceptFriend(friendshipId: link.friendshipId) } }
                            .buttonStyle(.smallPill(selected: true))
                        Button("Decline") { act { try await api.removeFriendship(link.friendshipId) } }
                            .buttonStyle(.smallPill)
                    }
                    if link.id != overview.incoming.last?.id { RowDivider() }
                }
            }
        }
    }

    private var activityCard: some View {
        activityCardBody.id(Self.activityAnchor)
    }

    private var activityCardBody: some View {
        BookPageCard(title: "Friend activity") {
            if feed.isEmpty {
                EmptyNote(loaded ? "Quiet for now" : "Loading…", detail: loaded ? "When friends log progress, save a quote or cheer you on, it shows up here." : nil)
            } else {
                let rows = showAllFeed ? feed : Array(feed.prefix(Self.feedShown))
                VStack(spacing: 0) {
                    ForEach(rows) { entry in
                        feedRow(entry)
                        if entry.id != rows.last?.id { RowDivider() }
                    }
                    if feed.count > Self.feedShown {
                        RowDivider()
                        Button(showAllFeed ? "Show less" : "Show \(feed.count - Self.feedShown) more") {
                            withAnimation(.snappy) { showAllFeed.toggle() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func feedRow(_ entry: FeedEntry) -> some View {
        switch entry {
        case .progress(let a):
            if let user = a.user, let book = a.book {
                ActivityRow(user: user, book: book, percent: a.percent, createdAt: a.createdAt, gain: FriendFeed.gainLabel(a.gain, percent: a.percent)) {
                    VStack(alignment: .leading, spacing: 10) {
                        // Where they are in it, as on a book's page.
                        if a.percent < 100 {
                            AuroraProgressBar(fraction: a.percent / 100, height: 3).frame(maxWidth: 220)
                        }
                        CheerBar(counts: CheerCount.tally(a.cheers, viewer: me)) { cheer, give in
                            toggleCheer(cheer, on: a.id, give: give)
                        }
                    }
                }
            }
        case .achievement(let item):
            AchievementActivityRow(item: item) {
                CheerBar(counts: CheerCount.tally(item.cheers, viewer: me)) { cheer, give in
                    toggleAchievementCheer(cheer, on: item.id, give: give)
                }
            }
        case .quotes(let item):
            QuoteActivityRow(item: item)
        case .cheers(let group):
            CheerActivityRow(group: group)
        }
    }

    private var friendsCard: some View {
        // "All friends": the header's big title is already "Your friends".
        BookPageCard(title: "All friends") {
            if !overview.friends.isEmpty {
                Text("\(overview.friends.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if overview.friends.isEmpty {
                    Text("Search for someone, or add people from your clubs.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                ForEach(overview.friends) { link in
                    PersonRowView(person: link.person, reading: readingIds.contains(link.person.id))
                    if link.id != overview.friends.last?.id { RowDivider() }
                }
                if !overview.outgoing.isEmpty {
                    Text("Sent").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).padding(.top, 14)
                    ForEach(overview.outgoing) { link in
                        PersonRowView(person: link.person) {
                            Button("Cancel") { act { try await api.removeFriendship(link.friendshipId) } }
                                .buttonStyle(.smallPill)
                        }
                    }
                }
            }
        }
    }

    private var blockedCard: some View {
        BookPageCard(title: "Blocked") {
            VStack(alignment: .leading, spacing: 0) {
                Text("They can't see you and you can't see them. They aren't told.")
                    .font(.caption).foregroundStyle(Theme.inkFaint)
                ForEach(overview.blocked) { p in
                    HStack {
                        Text(p.displayName).foregroundStyle(Theme.ink)
                        Text("@\(p.username)").foregroundStyle(Theme.inkFaint)
                        Spacer()
                        Button("Unblock") { act { try await api.unblock(p.id) } }
                            .buttonStyle(.smallPill)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: Loading

    private var readingIds: Set<UUID> { Set(readingNow.map(\.user.id)) }

    private func load() async {
        do {
            let o = try await api.friendsOverview()
            overview = o
            me = try? await api.currentUserId()
            let ids = o.friends.map(\.person.id)
            async let a = api.friendActivity(friendIds: ids)
            async let r = api.readingNow(userIds: ids)
            async let ach = api.achievementFeed(userIds: ids)
            async let saved = api.quoteFeed(friendIds: ids)
            async let leagueTask = api.league()
            async let duelsTask = api.myDuels()
            async let inboxTask: Void = loadInbox()
            async let cheersTask = api.cheerHistory()
            activity = (try? await a) ?? []
            readingNow = (try? await r) ?? []
            achievements = (try? await ach) ?? []
            quoteSaves = (try? await saved) ?? []
            if let board = try? await leagueTask { league = board }
            if let mine = try? await duelsTask { duels = mine }
            data.cheers = (try? await cheersTask) ?? []
            await inboxTask
        } catch {
            if !loaded { self.error = "Couldn't load your friends. Pull to try again." }
        }
        loaded = true
    }

    private func loadInbox() async {
        async let profile = api.editableProfile()
        data.inbox = await api.friendInbox()
        if let p = try? await profile { data.filterProfanity = p.filterProfanity }
    }

    private func search() async {
        let q = query
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            return
        }
        searching = true
        // Debounce typing.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await api.searchPeople(q)) ?? []
        guard !Task.isCancelled else { return }
        results = found
        searching = false
    }

    /// Friends' progress, new achievements and saved quotes, and their cheers on yours, in one
    /// timeline, newest first.
    private var feed: [FeedEntry] {
        (activity.map(FeedEntry.progress) + achievements.map(FeedEntry.achievement) + quoteSaves.map(FeedEntry.quotes)
            + CheerHistory.group(data.cheers).map(FeedEntry.cheers))
            .sorted { $0.date > $1.date }
    }

    private func toggleAchievementCheer(_ cheer: Cheer, on achievementId: Int, give: Bool) {
        guard let me, let index = achievements.firstIndex(where: { $0.id == achievementId }) else { return }
        if give {
            achievements[index].cheers.append(CheerRow(emoji: cheer.rawValue, fromUser: me))
        } else {
            achievements[index].cheers.removeAll { $0.emoji == cheer.rawValue && $0.fromUser == me }
        }
        Task {
            do {
                try await api.setAchievementCheer(cheer, on: achievementId, given: give)
            } catch {
                self.error = "Couldn't send that cheer."
                await load()
            }
        }
    }

    /// Updates the row right away, then saves; reloads only if saving fails.
    private func toggleCheer(_ cheer: Cheer, on eventId: Int, give: Bool) {
        guard let me, let index = activity.firstIndex(where: { $0.id == eventId }) else { return }
        if give {
            activity[index].cheers.append(CheerRow(emoji: cheer.rawValue, fromUser: me))
        } else {
            activity[index].cheers.removeAll { $0.emoji == cheer.rawValue && $0.fromUser == me }
        }
        Task {
            do {
                try await api.setCheer(cheer, on: eventId, given: give)
            } catch {
                self.error = "Couldn't send that cheer."
                await load()
            }
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// One line of the friends timeline.
enum FeedEntry: Identifiable {
    case progress(FriendActivity)
    case achievement(AchievementFeedItem)
    case quotes(QuoteFeedItem)
    /// Friends' cheers on your progress or a stamp.
    case cheers(CheerHistory.Group)

    var id: String {
        switch self {
        case .progress(let a): "p\(a.id)"
        case .achievement(let item): "a\(item.id)"
        case .quotes(let item): "q\(item.id)"
        case .cheers(let group): "c\(group.id)"
        }
    }

    /// ISO 8601 timestamps from Postgres sort as text.
    var date: String {
        switch self {
        case .progress(let a): a.createdAt
        case .achievement(let item): item.earnedAt
        case .quotes(let item): item.createdAt
        case .cheers(let group): group.latest.createdAt
        }
    }
}

/// "Sam saved 2 quotes from Dune" with the cover and when. Opens the book, where the quotes are.
struct QuoteActivityRow: View {
    let item: QuoteFeedItem
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(title: item.book.title, author: item.book.authors.first, url: item.book.coverURL, width: 34)
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: BookRoute(bookId: item.book.id)) {
                    (Text(item.user.displayName).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(" \(FriendFeed.quoteVerb(item.count)) ").foregroundColor(Theme.inkMuted)
                        + Text(item.book.title).fontWeight(.semibold).foregroundColor(Theme.ink))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                // At accessibility sizes the time goes under the words instead of taking a column.
                if typeSize.isAccessibilitySize {
                    Text(Timestamp.short(item.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            if !typeSize.isAccessibilitySize {
                Text(Timestamp.short(item.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(.vertical, 8)
    }
}

/// "Sam is 40% through Piranesi" with the cover and when, and cheers underneath.
struct ActivityRow<Below: View>: View {
    let user: Person
    let book: BookSummary
    let percent: Double
    let createdAt: String
    /// "+10%": how far they read that day, when known.
    var gain: String? = nil
    @ViewBuilder var below: () -> Below

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 34)
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink(value: PersonRoute(username: user.username)) {
                    (Text(user.displayName).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(percent >= 100 ? " finished " : " is \(Int(percent.rounded(.down)))% through ").foregroundColor(Theme.inkMuted)
                        + Text(book.title).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(percent >= 100 ? " 🎉" : "")
                        + Text(gain.map { "  \($0)" } ?? "").font(.caption.weight(.medium)).foregroundColor(Theme.inkFaint))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                if typeSize.isAccessibilitySize {
                    Text(Timestamp.short(createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
                below()
            }
            // At accessibility sizes the time goes under the words instead of taking a column.
            if !typeSize.isAccessibilitySize {
                Text(Timestamp.short(createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(.vertical, 8)
    }
}

extension ActivityRow where Below == EmptyView {
    init(user: Person, book: BookSummary, percent: Double, createdAt: String) {
        self.init(user: user, book: book, percent: percent, createdAt: createdAt, gain: nil, below: { EmptyView() })
    }
}

extension View {
    /// Lets any navigation stack push profiles and club screens.
    func socialDestinations(api: AuroraAPI) -> some View {
        navigationDestination(for: PersonRoute.self) { route in
            PersonView(api: api, username: route.username)
        }
        .navigationDestination(for: BookRoute.self) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .navigationDestination(for: BuddyReadRoute.self) { route in
            BuddyReadView(api: api, id: route.id)
        }
        .navigationDestination(for: LeagueRoute.self) { route in
            LeagueView(api: api, startsOnLastWeek: route.lastWeek)
        }
        .navigationDestination(for: ClubRoute.self) { route in
            switch route {
            case .club(let id): ClubView(api: api, clubId: id)
            case .discussion(let clubId, let clubBookId): DiscussionView(api: api, clubId: clubId, clubBookId: clubBookId)
            case .meetings(let id): MeetingsView(api: api, clubId: id)
            case .meeting(let clubId, let meetingId): MeetingDetailView(api: api, clubId: clubId, meetingId: meetingId)
            case .vote(let id): VoteView(api: api, clubId: id)
            case .polls(let id): PollsView(api: api, clubId: id)
            case .wishlists(let id): WishlistOverlapView(api: api, clubId: id)
            case .reports(let id): ClubReportsView(api: api, clubId: id)
            }
        }
    }
}
