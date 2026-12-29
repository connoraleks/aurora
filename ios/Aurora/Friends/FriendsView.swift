import SwiftUI

/// What the Friends half of Social last loaded. SocialView keeps it, so switching to Clubs
/// and back shows the feed at once instead of loading it again.
@Observable final class FriendsData {
    /// Your place in this week's league and your duels, for the card that opens them.
    var league = League()
    var duels: [Duel] = []
    var overview = FriendsOverview()
    /// Accept, decline, cancel and add taps the server hasn't answered yet (see `FriendTaps`).
    var taps = FriendTaps()
    /// The friend lists as they show: what the server last said, with those taps counted.
    var shownOverview: FriendsOverview { taps.shown(overview) }
    var activity: [FriendActivity] = []
    /// Friends' new achievements, shown in the same timeline as their progress.
    var achievements: [AchievementFeedItem] = []
    /// Quotes friends saved lately, one line per friend, book and day, in the same timeline.
    var quoteSaves: [QuoteFeedItem] = []
    /// Books friends finished, rated or reviewed lately: the rows you can cheer and answer.
    var reviews: [ReviewCard] = []
    /// When `reviews` was last loaded, so a cheer or reply made since on the review's own
    /// page shows here too (ReviewNews).
    var reviewsLoaded: Date?
    /// Shelves friends shared lately, each with its first covers.
    var shelves: [SharedShelf] = []
    /// When `shelves` was last loaded, so a cheer or reply made since on the shelf's own page
    /// shows here too (ShelfNews).
    var shelvesLoaded: Date?
    var readingNow: [ReadingNow] = []
    /// When each friend was last active (app open, a cheer...), by id, where they allow it.
    var lastActive: [UUID: String] = [:]
    /// Cheers you received lately, cleared from Home or not: rows in Friend activity.
    var cheers: [CheerReceived] = []
    /// Bumped to scroll to Friend activity (Home's cheers line, a cheer notification).
    var showCheers = 0
    /// Paper books and comics friends would lend you, for the row that opens their shelf.
    var friendsLending: [FriendCopy] = []
    /// Buddy reads, books friends recommended, and notes waiting or just reached.
    var inbox = FriendInbox()
    var filterProfanity = true
    /// People you likely already know, for "Suggested" in the full friends list.
    var suggestions: [FriendSuggestion] = []
    /// The full friends list (search, suggestions, sent, blocked) is showing: "See all",
    /// the bar's Add chip, or the add button in Social's toolbar.
    var showsPeople = false
    var me: UUID?
    var loaded = false
    /// When the last load finished, so coming back to Social reloads unless it just did.
    var lastLoaded: Date?
    /// A load is running; `loadAgain` asks it to go once more when it ends.
    var loading = false
    var loadAgain = false
}

/// Social's Friends half, matching the website's /friends: your friends in a bar up top
/// (who's reading now first), one "For you" card with everything that waits on you, the
/// League row, and the timeline. Search, suggestions, the full list, sent requests and
/// blocked people are in FriendsListSheet, a tap away. SocialView owns the navigation stack;
/// this is its first screen while the switch is on Friends.
struct FriendsView: View {
    let api: AuroraAPI
    let data: FriendsData
    @Binding var section: SocialSection
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.scenePhase) private var scenePhase
    @State private var error: String?
    /// On screen now (not behind another tab or a pushed page), so coming back to the front
    /// reloads only what you're looking at.
    @State private var onScreen = false

    private var league: League {
        get { data.league }
        nonmutating set { data.league = newValue }
    }
    private var duels: [Duel] {
        get { data.duels }
        nonmutating set { data.duels = newValue }
    }
    private var overview: FriendsOverview {
        get { data.shownOverview }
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
    private static func rowAnchor(_ id: String) -> String { "feed-\(id)" }

    /// The cheer row a cheer notification or Home's cheers line just led to, lit for a moment.
    @State private var litCheer: String?

    private struct CheersScroll: Equatable {
        let request: Int
        let ready: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Wait for the width, so the page isn't built once narrow and again wide.
                if width > 0 {
                    SocialPage(section: $section) { page }
                } else {
                    // An empty scroll view has no width to report, so the page would never appear.
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
            }
            // Home's cheers line or a cheer notification: load again first (the page may have
            // loaded before that cheer came in), then scroll to the newest cheer row and light it.
            .task(id: CheersScroll(request: data.showCheers, ready: width > 0)) {
                guard data.showCheers > 0, width > 0 else { return }
                await loadAndWait()
                guard !Task.isCancelled else { return }
                let target = CheerHistory.focus(in: feed.map(\.id), shown: Self.feedShown)
                if target?.needsMore == true { showAllFeed = true }
                // Let the page lay out first, or the row isn't there to scroll to yet.
                try? await Task.sleep(for: .milliseconds(150))
                Motion.run {
                    if let target { proxy.scrollTo(Self.rowAnchor(target.id), anchor: .center) } else { proxy.scrollTo(Self.activityAnchor, anchor: .top) }
                }
                // Clearing the request ends this task, so the light goes out from its own.
                data.showCheers = 0
                guard let target else { return }
                withAnimation(.easeIn(duration: 0.2)) { litCheer = target.id }
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    if litCheer == target.id { withAnimation(.easeOut(duration: 0.6)) { litCheer = nil } }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .coverBackdrop(heroBooks.first?.coverURL, shelf: heroBooks.dropFirst().compactMap(\.coverURL), yours: true)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .floatingNavigationBar()
        .usageScreen("Friends")
        .refreshable { await load() }
        // Every time Friends comes into view (the Social tab, the switch, back from a page),
        // show what's there and load it again unless it loaded moments ago.
        .task {
            onScreen = true
            await reloadIfStale()
        }
        .onDisappear { onScreen = false }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && onScreen { Task { await reloadIfStale() } }
        }
        // A new friend request or duel while you're looking: show it.
        .onChange(of: notificationsModel?.badges.friends) { old, new in
            if onScreen && Freshness.countRose(from: old, to: new) { Task { await load() } }
        }
        // Opening this half marks friend requests and duel news read.
        .task { notificationsModel?.seen(friends: true) }
        .sheet(isPresented: Bindable(data).showsPeople) {
            FriendsListSheet(api: api, data: data) { await load() }
        }
        .errorAlert($error)
    }

    /// Laid out like a book's page (BookPageLayout): one column on a phone, the timeline
    /// beside what needs you on an unfolded Duo, and split at the crease when half open.
    @ViewBuilder private var page: some View {
        switch BookPageLayout(width: width, largeText: typeSize.isAccessibilitySize) {
        case .single:
            VStack(spacing: 16) {
                friendsBar
                sideCards
                activityCard
            }
        case .twoCards:
            VStack(spacing: 16) {
                friendsBar
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) { sideCards }.frame(maxWidth: .infinity)
                    activityCard.frame(maxWidth: .infinity)
                }
            }
        case .sideBySide:
            // Half open like a book, the gutter between the two sides sits on the crease.
            PageColumns {
                VStack(spacing: 16) {
                    friendsBar
                    sideCards
                }
            } trailing: {
                activityCard.frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Sections

    /// What friends are reading right now, then what they read last: the color behind the page.
    private var heroBooks: [BookSummary] {
        (readingNow.map(\.book) + activity.compactMap(\.book) + data.reviews.map(\.book) + quoteSaves.map(\.book)
            + data.shelves.compactMap { $0.books.first?.book }).distinctBooks()
    }

    private var friendsBar: some View {
        let statuses = FriendStatus.statuses(reading: readingNow, activity: activity, lastActive: data.lastActive)
        return FriendsBar(friends: FriendStatus.order(overview.friends, by: statuses), statuses: statuses, loaded: loaded) {
            data.showsPeople = true
        }
    }

    /// What needs you, under the bar: everything waiting for an answer in one card, then your
    /// friends' lending shelf and the league.
    @ViewBuilder private var sideCards: some View {
        ForYouCard(
            api: api, requests: overview.incoming, inbox: data.inbox, me: me, filterProfanity: data.filterProfanity,
            answerRequest: { link, accept in
                act(showing: accept ? .accept(link.friendshipId) : .remove(link.friendshipId)) {
                    if accept { try await api.acceptFriend(friendshipId: link.friendshipId) } else { try await api.removeFriendship(link.friendshipId) }
                }
            },
            reload: { await loadInbox() }
        )
        if loaded {
            LendingRowLink(copies: data.friendsLending)
            LeagueRowLink(league: league, duels: duels, me: me)
        }
    }

    private var activityCard: some View {
        activityCardBody.id(Self.activityAnchor)
    }

    private var activityCardBody: some View {
        BookPageCard(title: "Activity") {
            if feed.isEmpty {
                EmptyNote(loaded ? "Quiet for now" : "Loading…", detail: loaded ? "When friends log progress, finish or review a book, share a shelf, save a quote or cheer you on, it shows up here." : nil)
            } else {
                let rows = showAllFeed ? feed : Array(feed.prefix(Self.feedShown))
                VStack(spacing: 0) {
                    ForEach(rows) { entry in
                        feedRow(entry)
                            .background {
                                // The cheer you came here to see.
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.accentSoft)
                                    .padding(.horizontal, -8)
                                    .opacity(litCheer == entry.id ? 1 : 0)
                            }
                            .id(Self.rowAnchor(entry.id))
                        if entry.id != rows.last?.id { RowDivider() }
                    }
                    if feed.count > Self.feedShown {
                        RowDivider()
                        Button(showAllFeed ? "Show less" : "Show \(feed.count - Self.feedShown) more") {
                            Motion.run { showAllFeed.toggle() }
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
        case .review(let card):
            ReviewActivityRow(card: card, me: me, filterProfanity: data.filterProfanity) { cheer, give in
                toggleReviewCheer(cheer, on: card, give: give)
            }
        case .shelf(let shared):
            ShelfActivityRow(shelf: shared, me: me, filterProfanity: data.filterProfanity) { cheer, give in
                toggleShelfCheer(cheer, on: shared, give: give)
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

    // MARK: Loading

    private func reloadIfStale() async {
        if Freshness.needsReload(lastLoaded: data.lastLoaded) { await load() }
    }

    /// Loads everything again. If a load is already running, it runs once more when that one
    /// ends, so a change you just made (accept, join, leave) is never missed.
    ///
    /// In a task of its own: the page's `.task` is canceled when the page goes off screen for
    /// a moment (a link that closes the club page above it), and the load that goes once more
    /// would run inside that canceled task and fail too ("Couldn't load your friends").
    private func load() async {
        guard !data.loading else {
            data.loadAgain = true
            return
        }
        data.loading = true
        await Task {
            repeat {
                data.loadAgain = false
                await fetch()
            } while data.loadAgain
            data.loading = false
        }.value
    }

    /// Loads again and returns once the page holds the result, even when a load was already
    /// running (that one goes once more, so it still picks up what just came in).
    private func loadAndWait() async {
        await load()
        var waited = 0
        while data.loading && waited < 150 && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
    }

    private func fetch() async {
        do {
            let o = try await api.friendsOverview()
            overview = o
            me = try? await api.currentUserId()
            let ids = o.friends.map(\.person.id)
            async let a = api.friendActivity(friendIds: ids)
            async let r = api.readingNow(userIds: ids)
            async let seen = api.lastActive(userIds: ids)
            async let ach = api.achievementFeed(userIds: ids)
            async let saved = api.quoteFeed(friendIds: ids)
            async let reviewsTask = api.reviewFeed(friendIds: ids)
            async let shelvesTask = api.shelfFeed(friendIds: ids)
            async let leagueTask = api.league()
            async let duelsTask = api.myDuels()
            async let inboxTask: Void = loadInbox()
            async let cheersTask = api.cheerHistory()
            async let suggestionsTask = api.friendSuggestions()
            async let lendingTask = api.friendsLending()
            activity = (try? await a) ?? []
            readingNow = (try? await r) ?? []
            data.lastActive = (try? await seen) ?? [:]
            achievements = (try? await ach) ?? []
            quoteSaves = (try? await saved) ?? []
            // A failed load keeps the reviews already showing.
            if let cards = try? await reviewsTask {
                data.reviews = cards
                data.reviewsLoaded = .now
            }
            if let shared = try? await shelvesTask {
                data.shelves = shared
                data.shelvesLoaded = .now
            }
            if let board = try? await leagueTask { league = board }
            if let mine = try? await duelsTask { duels = mine }
            data.cheers = (try? await cheersTask) ?? []
            data.suggestions = await suggestionsTask
            data.friendsLending = await lendingTask
            await inboxTask
            data.lastLoaded = .now
        } catch {
            if !loaded { self.error = "Couldn't load your friends. Pull to try again." }
        }
        loaded = true
    }

    private func loadInbox() async {
        async let profile = api.editableProfile()
        // Who asked for a book of yours, and what should go back.
        async let loans: Void = shelf.reloadLoans()
        data.inbox = await api.friendInbox()
        if let p = try? await profile { data.filterProfanity = p.filterProfanity }
        await loans
    }

    /// Friends' progress, the books they finished, rated or reviewed, the shelves they shared,
    /// new achievements and saved quotes, and their cheers on yours, in one timeline, newest first.
    private var feed: [FeedEntry] {
        let news = ReviewNews.shared
        let cards = data.reviews.map { news.current($0, loadedAt: data.reviewsLoaded) }
        // A finish shows once, as the card you can answer, not also as "finished" progress.
        let kept = FriendFeed.withoutCardFinishes(activity.map(\.feedEvent), cards: cards.map { (userId: $0.user.id, bookId: $0.book.id) })
        var entries = kept.map { FeedEntry.progress(activity[$0]) }
        entries += cards.map(FeedEntry.review)
        let shelfNews = ShelfNews.shared
        entries += data.shelves.map { FeedEntry.shelf(shelfNews.current($0, loadedAt: data.shelvesLoaded)) }
        entries += achievements.map(FeedEntry.achievement)
        entries += quoteSaves.map(FeedEntry.quotes)
        entries += CheerHistory.group(data.cheers).map(FeedEntry.cheers)
        return entries.sorted { $0.date > $1.date }
    }

    /// Shows the cheer at once, then saves; loads again only if saving fails.
    private func toggleReviewCheer(_ cheer: Cheer, on card: ReviewCard, give: Bool) {
        guard let me else { return }
        ReviewNews.shared.note(card.cheered(cheer, by: me, given: give))
        Task {
            do {
                try await api.setReviewCheer(cheer, on: card.id, given: give)
                AchievementCenter.shared.somethingSaved()
            } catch {
                self.error = "Couldn't send that cheer."
                ReviewNews.shared.note(card)
                await load()
            }
        }
    }

    /// The same for a shelf a friend shared.
    private func toggleShelfCheer(_ cheer: Cheer, on shared: SharedShelf, give: Bool) {
        guard let me else { return }
        ShelfNews.shared.note(shared.cheered(cheer, by: me, given: give))
        Task {
            do {
                try await api.setShelfCheer(cheer, on: shared.id, given: give)
                AchievementCenter.shared.somethingSaved()
            } catch {
                self.error = "Couldn't send that cheer."
                ShelfNews.shared.note(shared)
                await load()
            }
        }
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
                AchievementCenter.shared.somethingSaved()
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
                AchievementCenter.shared.somethingSaved()
            } catch {
                self.error = "Couldn't send that cheer."
                await load()
            }
        }
    }

    /// Runs a friend action. With `tap`, the lists show it at once: a failure takes it straight
    /// back, and a success keeps it until the fresh lists are in, so the row can't return for
    /// a moment in between.
    private func act(showing tap: FriendTaps.Tap? = nil, _ work: @escaping () async throws -> Void) {
        let key = tap.map { tap in Motion.run { data.taps.begin(tap) } }
        Task {
            let ok = await performed($error, work)
            if !ok, let key { Motion.run { data.taps.end(key) } }
            await load()
            if ok, let key { Motion.run { data.taps.end(key) } }
        }
    }
}

/// One line of the friends timeline.
enum FeedEntry: Identifiable {
    case progress(FriendActivity)
    /// A book a friend finished, rated or reviewed, which you can cheer and answer.
    case review(ReviewCard)
    /// A shelf a friend shared, which you can cheer, answer and open.
    case shelf(SharedShelf)
    case achievement(AchievementFeedItem)
    case quotes(QuoteFeedItem)
    /// Friends' cheers on your progress or a stamp.
    case cheers(CheerHistory.Group)

    /// Starts the id of every cheer row (and no other row), for CheerHistory.focus.
    static let cheersPrefix = "c"

    var id: String {
        switch self {
        case .progress(let a): "p\(a.id)"
        case .review(let card): "r\(card.id.uuidString.lowercased())"
        case .shelf(let shared): "s\(shared.id.uuidString.lowercased())"
        case .achievement(let item): "a\(item.id)"
        case .quotes(let item): "q\(item.id)"
        case .cheers(let group): "\(Self.cheersPrefix)\(group.id)"
        }
    }

    /// ISO 8601 timestamps from Postgres sort as text.
    var date: String {
        switch self {
        case .progress(let a): a.createdAt
        case .review(let card): card.at
        case .shelf(let shared): shared.sharedAt ?? ""
        case .achievement(let item): item.earnedAt
        case .quotes(let item): item.createdAt
        case .cheers(let group): group.latest.createdAt
        }
    }
}

/// A line of the timeline in two parts, each its own link: who (their profile), and what they
/// did (the book's page, or the trophy they earned). The website puts both links in one sentence; a phone needs
/// them far enough apart to hit.
struct FeedLine<Route: Hashable>: View {
    let user: Person
    /// The page behind the words.
    let opens: Route
    let hint: String
    let words: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            PersonLink(username: user.username) {
                Text(user.displayName).fontWeight(.semibold).foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    // Room to tap that reaches into the gap above the row, 44 pt with the name.
                    .padding(.top, 24)
                    .padding(.bottom, 2)
                    .padding(.trailing, 24)
            }
            .padding(.top, -24)
            NavigationLink(value: opens) {
                words
                    .multilineTextAlignment(.leading)
                    // Always as tall as its words: beside another card (an unfolded Duo held
                    // upright) it was squeezed to one line, "is 71% through The La…".
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Into the gap below the words. The picture beside them is the same link.
                    .padding(.bottom, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(hint)
            .padding(.bottom, -7)
        }
        .font(.subheadline)
    }
}

extension FeedLine where Route == BookRoute {
    init(user: Person, bookId: UUID, words: Text) {
        self.init(user: user, opens: BookRoute(bookId: bookId), hint: "Opens the book's page", words: words)
    }
}

/// "Sam saved 2 quotes from Dune" with the cover and when. The cover and title open the book,
/// where the quotes are; the name opens their profile.
struct QuoteActivityRow: View {
    let item: QuoteFeedItem
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverLink(bookId: item.book.id, book: item.book, width: 34)
            VStack(alignment: .leading, spacing: 8) {
                FeedLine(user: item.user, bookId: item.book.id,
                         words: Text("\(FriendFeed.quoteVerb(item.count)) ").foregroundColor(Theme.inkMuted)
                             + Text(item.book.title).fontWeight(.semibold).foregroundColor(Theme.ink))
                // At accessibility sizes the time goes under the words instead of taking a column.
                if typeSize.isAccessibilitySize {
                    Text(Timestamp.short(item.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            if !typeSize.isAccessibilitySize {
                Text(Timestamp.short(item.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(.vertical, 12)
    }
}

/// "Sam is 40% through Piranesi" with the cover and when, and cheers underneath. The cover and
/// title open the book, the name their profile, as on the website.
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
            BookCoverLink(bookId: book.id, book: book, width: 34)
            VStack(alignment: .leading, spacing: 8) {
                FeedLine(user: user, bookId: book.id,
                         words: Text(percent >= 100 ? "finished " : "is \(Percent.whole(percent))% through ").foregroundColor(Theme.inkMuted)
                             + Text(book.title).fontWeight(.semibold).foregroundColor(Theme.ink)
                             + Text(percent >= 100 ? " 🎉" : "")
                             + Text(gain.map { "  \($0)" } ?? "").font(.caption.weight(.medium)).foregroundColor(Theme.inkFaint))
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
        .padding(.vertical, 12)
    }
}

extension ActivityRow where Below == EmptyView {
    init(user: Person, book: BookSummary, percent: Double, createdAt: String) {
        self.init(user: user, book: book, percent: percent, createdAt: createdAt, gain: nil, below: { EmptyView() })
    }
}

/// Your own reading pages, which any stack can push. Always open them with a link to one of
/// these: a screen pushed directly (`NavigationLink { … }`) leaves the stack's path behind, and
/// links on it, like a club's goal on Goals, then do nothing or open underneath. (Your reading history is one
/// more, with a day to open on: `HistoryRoute`; your books in numbers, or a friend's, another: `NumbersRoute`;
/// and your trophies, or a friend's: `TrophiesRoute`.)
enum ReadingRoute: String, Hashable, Codable { case stats, goals }

extension View {
    /// Lets any navigation stack push profiles, club screens, chats and your reading pages.
    func socialDestinations(api: AuroraAPI) -> some View {
        navigationDestination(for: PersonRoute.self) { route in
            PersonView(api: api, username: route.username, opensAt: route.section)
        }
        .navigationDestination(for: ProfileStackRoute.self) { route in
            ProfileStackPage(api: api, route: route)
        }
        .navigationDestination(for: BookRoute.self) { route in
            BookRouteView(api: api, bookId: route.bookId).growsFromCover(of: route.bookId)
        }
        .navigationDestination(for: AuthorRoute.self) { route in
            AuthorView(api: api, route: route)
        }
        .navigationDestination(for: SeriesRoute.self) { route in
            SeriesView(api: api, route: route)
        }
        .navigationDestination(for: GenreRoute.self) { route in
            GenreDiscoverView(api: api, genre: route.slug)
        }
        .navigationDestination(for: AwardsRoute.self) { _ in
            AwardsView(api: api)
        }
        .navigationDestination(for: AwardRoute.self) { route in
            AwardView(api: api, route: route)
        }
        .navigationDestination(for: MoreLikeRef.self) { like in
            MoreLikeView(api: api, like: like)
        }
        .navigationDestination(for: BuddyReadRoute.self) { route in
            BuddyReadView(api: api, id: route.id)
        }
        .navigationDestination(for: ReviewRoute.self) { route in
            ReviewView(api: api, route: route)
        }
        .navigationDestination(for: ShelfRoute.self) { route in
            SharedShelfView(api: api, route: route)
        }
        .navigationDestination(for: LeagueRoute.self) { route in
            LeagueView(api: api, startsOnLastWeek: route.lastWeek)
        }
        .navigationDestination(for: LendingRoute.self) { _ in
            LendingShelfView(api: api)
        }
        .navigationDestination(for: BorrowRoute.self) { route in
            BorrowCopyView(api: api, copyId: route.copyId)
        }
        .navigationDestination(for: ReadingRoute.self) { route in
            switch route {
            case .stats: StatsView(api: api)
            case .goals: GoalsView(api: api)
            }
        }
        .navigationDestination(for: HistoryRoute.self) { route in
            HistoryView(api: api, startDay: route.day)
        }
        .navigationDestination(for: NumbersRoute.self) { route in
            BookNumbersView(api: api, route: route)
        }
        .navigationDestination(for: NumbersBooksRoute.self) { route in
            NumbersBooksView(api: api, route: route)
        }
        .navigationDestination(for: TrophiesRoute.self) { route in
            TrophiesView(api: api, route: route)
        }
        .navigationDestination(for: ChatRoute.self) { route in
            // A link from one chat to another starts afresh instead of keeping the first one's words.
            ChatView(api: api, route: route).id(route)
        }
        .navigationDestination(for: ClubRoute.self) { route in
            switch route {
            case .club(let id): ClubView(api: api, clubId: id)
            case .invite(let id): ClubView(api: api, clubId: id, opensInvites: true)
            case .discussion(let clubId, let clubBookId): DiscussionView(api: api, clubId: clubId, clubBookId: clubBookId)
            case .meetings(let id): MeetingsView(api: api, clubId: id)
            case .meeting(let clubId, let meetingId): MeetingDetailView(api: api, clubId: clubId, meetingId: meetingId)
            case .vote(let id): VoteView(api: api, clubId: id)
            case .polls(let id): PollsView(api: api, clubId: id)
            case .wishlists(let id): ClubWishlistsView(api: api, clubId: id)
            case .library(let id): ClubLibraryView(api: api, clubId: id)
            case .reports(let id): ClubReportsView(api: api, clubId: id)
            case .books(let id): ClubBooksView(api: api, clubId: id)
            case .people(let id): ClubPeopleView(api: api, clubId: id)
            case .goal(let id, let year): ClubGoalView(api: api, clubId: id, year: year)
            case .goals: ClubGoalsView(api: api)
            }
        }
    }
}
