import SwiftUI

struct HomeView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.foldPosture) private var foldPosture
    /// The Duo's side column: the bell and gear go there, as on the other tabs.
    @Environment(\.usesSideColumn) private var usesSideColumn
    /// The height of the brand bar's title, centred in its 42pt row (the bell's tap target), so
    /// the right pane in book posture can start level with the title rather than the row's box.
    @State private var brandContentHeight: CGFloat = 42
    @State private var openBook: LocalBook?
    @State private var path = NavigationPath()
    /// The gear by the bell: Settings, as from the You tab.
    @State private var showsSettings = false
    @State private var readingNow: [ReadingNow] = []
    @State private var cheers: [CheerReceived] = []
    /// The achievement you're closest to, for the "Almost there" card.
    @State private var almost: AchievementBoardEntry?
    /// On Mondays, how last week's friend league ended (nothing unless you're in it).
    @State private var lastWeekLeague: League?
    @State private var me: UUID?
    @State private var logging: ShelfEntry?
    @State private var clubs: [ClubSummary]?
    @State private var clubCards: [UUID: ClubCard] = [:]
    /// The club that is on the book in Continue reading, for its card.
    @State private var bookClub: BookCardClub?
    /// Goes up with every load of the clubs, so the card's club is asked for again too.
    @State private var socialLoads = 0
    @State private var friendCount: Int?
    /// For "Invite a friend or your club": logged anything yet, and put the card away?
    @State private var invitePrompt: (hasLogged: Bool, done: Bool)?
    @State private var startingClub = false
    /// The new year whose goal is being set in pages or hours, from the goal card. Here and not on
    /// the card, which goes away as the goal is saved.
    @State private var settingGoal: GoalYear?
    /// The goal in books just set on that card, which stays to show it until you leave Home.
    @State private var goalJustSet: GoalYear?
    /// The number picked on it so far.
    @State private var pickedGoal: Int?
    @State private var importingBooks = false
    /// Find friends, from Getting started. Closing it comes back to Home.
    @State private var findingFriends = false
    /// Another app is playing audio (Audible?), for the "Listening to …?" card.
    @State private var otherAudioPlaying = false
    @AppStorage("home.listeningNudge.hiddenUntil") private var nudgeHiddenUntil: Double = 0
    @AppStorage(ListeningNudge.enabledKey) private var nudgeEnabled = true
    /// Arrange Home: your order and the cards you switched off, as last loaded from your
    /// account, so Home opens that way straight away.
    @AppStorage(HomeArrangement.storageKey) private var arrangementCache = ""
    /// The same key GettingStartedCard keeps: Home leaves out its empty "add a book" card
    /// while that card is already asking.
    @AppStorage("home.gettingStarted.dismissed") private var gettingStartedDismissed = false
    @State private var arranging = false
    @Environment(\.scenePhase) private var scenePhase
    /// How wide Home is right now: an unfolded iPhone Duo (about 669pt) fits two columns.
    @State private var width: CGFloat = 0
    @Environment(DeepLinks.self) private var links
    @Environment(NotificationsModel.self) private var notifications
    @Environment(\.openURL) private var openURL
    @State private var bookActions: BookActions

    init(api: AuroraAPI) {
        self.api = api
        _bookActions = State(initialValue: BookActions(api: api))
    }

    var body: some View {
        screenBody
            .usageScreen("Home")
            .popsToRoot(on: .home, path: $path)
            .settingsSheet(isPresented: $showsSettings, api: api)
    }

    @ViewBuilder private var screenBody: some View {
        NavigationStack(path: $path) {
            postureLayout
            // In the Duo's column the navigation bar is there only to hold the bell and gear
            // (iOS stacks them in the column), with nothing of its own across the top: the
            // page runs up under it so the brand row stays where it was.
            .ignoresSafeArea(.container, edges: usesSideColumn ? .top : [])
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .currentReadsBackdrop()
            .scrollContentBackground(.hidden)
            // The brand row lives in the content, not the toolbar: on iOS 26 a custom view in a
            // toolbar item is clipped into a small glass circle, which showed only "B".
            .toolbar(usesSideColumn ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if usesSideColumn {
                    TabRootToolbar(column: true, bell: { path.append(HomeRoute.notifications) },
                                   settings: { showsSettings = true })
                }
            }
            .navigationDestination(for: ShelfEntry.self) { entry in
                BookDetailView(api: api, entryId: entry.id).growsFromCover(of: entry.bookId)
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .notifications: NotificationsView(open: openNotification)
                case .audibleSetup: AudibleAutoLogView()
                }
            }
            .socialDestinations(api: api)
            .refreshable {
                async let social: Void = loadSocial()
                await shelf.refreshEverything()
                await social
            }
            .task { await shelf.load() }
            .task { await loadSocial() }
            .onDisappear { (goalJustSet, pickedGoal) = (nil, nil) }
            .task(id: BookClubLoad(bookId: shelf.reading.first?.bookId, loads: socialLoads)) { await loadBookClub() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { otherAudioPlaying = ListeningNudge.otherAudioPlaying }
            }
            // A widget tap (aurora://book/<id>) lands here, possibly before the shelf has loaded.
            .onChange(of: links.pending, initial: true) {
                if links.pending == .stats || links.pending == .goals {
                    // A widget tap (aurora://stats, aurora://goals): both are pages on Home.
                    path = NavigationPath([links.pending == .goals ? ReadingRoute.goals : .stats])
                    links.pending = nil
                } else if case .history(let day) = links.pending {
                    // Behind Stats, where its link is, so Back leads there.
                    var pages = NavigationPath([ReadingRoute.stats])
                    pages.append(HistoryRoute(day: day))
                    path = pages
                    links.pending = nil
                } else if case .notification(let href) = links.pending {
                    links.pending = nil
                    if let destination = AppNotification.destination(forPath: href) {
                        path = NavigationPath()
                        switch destination {
                        // From outside the app (a push, a link) these open under Social, where
                        // MainTabView sends them; pushed here too, Home would show them as well.
                        case .club(let route): links.pending = .club(route)
                        case .league: links.pending = .league
                        case .chat(let id): links.pending = .chat(.conversation(id))
                        default: go(to: destination)
                        }
                    }
                } else {
                    openLinkedBook()
                    runQuickAction()
                }
            }
            .onChange(of: shelf.version) {
                openLinkedBook()
                runQuickAction()
            }
            // A stamp just earned is no longer the one you're "almost there" on.
            .onChange(of: AchievementCenter.shared.version) {
                Task {
                    guard let board = await myAchievements() else { return }
                    Motion.run { almost = AlmostThereCard.pick(board) }
                }
            }
            // Reading the cheer notification (New for you, the list, Clear all) clears the cheers
            // line too, as it does on the server.
            .onChange(of: notifications.unreadItems.contains { $0.kind == "cheer" }) { had, has in
                if had && !has { Motion.run { cheers = [] } }
            }
            .sheet(isPresented: $startingClub) {
                NewClubSheet(api: api) { id in
                    await loadSocial()
                    path.append(ClubRoute.invite(id))
                }
            }
            .sheet(item: $settingGoal) { year in
                GoalEditor(api: api, years: [year], startUnit: .pages) {
                    await shelf.refreshEverything()
                    // The card stays for a goal in books; one in pages or hours is on This week.
                    let goal = shelf.stats?.goalChoice(for: year.year)
                    Motion.run {
                        pickedGoal = nil
                        goalJustSet = goal?.unit == .books ? GoalYear(year: year.year, goal: goal, startsLater: year.startsLater) : nil
                    }
                }
            }
            .sheet(isPresented: $arranging) {
                ArrangeHomeSheet(api: api, current: arrangement) { saved in
                    Motion.run { arrangementCache = saved.cached }
                }
            }
            .sheet(isPresented: $importingBooks) {
                ImportBooksView(api: api) { await shelf.refresh() }
            }
            .sheet(isPresented: $findingFriends, onDismiss: { Task { await loadSocial() } }) {
                FindFriendsSheet(api: api)
            }
            .sheet(item: $logging) { entry in
                LogProgressSheet(api: api, entry: entry, via: .home) { await shelf.refresh() }
            }
            .fullScreenCover(item: $openBook) { book in
                OpenBookView(book: book, library: library, sessions: sessions, api: api)
                    .onDisappear { Task { await shelf.refresh() } }
            }
        }
        .bookActions(bookActions)
    }

    /// Friends reading right now, and cheers on your progress.
    private func loadSocial() async {
        async let r = api.readingNow()
        async let c = api.cheersForMe()
        async let cl = api.myClubs()
        async let f = api.friendsOverview()
        async let cards = api.clubCards()
        async let board = myAchievements()
        async let invite = api.invitePromptState()
        async let arranged = try? api.homeArrangement()
        // Monday's last-week league rides with the rest instead of waiting for it (as on the web).
        async let lastWeek = lastWeekLeagueIfMonday()
        // The cards arrive in two steps, each settling into place: what friends and clubs are
        // doing, then the slower rows further down. Each answer used to be shown as it came,
        // so the page grew in eight jumps, every one pushing the cards below it down.
        let newReading = (try? await r) ?? []
        let newCheers = (try? await c) ?? []
        let newClubs = try? await cl
        let friends = try? await f
        let newInvite = try? await invite
        let home = await arranged
        let newCards = await cards
        Motion.run {
            readingNow = newReading
            cheers = newCheers
            // Left nil on failure, so the getting-started card doesn't nag about steps already done.
            if let newClubs { clubs = newClubs }
            if let friends { friendCount = friends.friends.count + friends.outgoing.count }
            if let newInvite { invitePrompt = newInvite }
            // Left as it was on failure (offline, or the columns aren't live yet).
            if let home, home.cached != arrangementCache { arrangementCache = home.cached }
            clubCards = newCards
            socialLoads += 1
        }
        // A failed load gets one more try, then keeps what was showing (as clubs do). It used
        // to clear the row, so "Almost there" went missing until the next refresh.
        var achievements = await board
        if achievements == nil { achievements = await myAchievements() }
        let (you, league) = await lastWeek
        Motion.run {
            if let achievements { almost = AlmostThereCard.pick(achievements) }
            me = you
            lastWeekLeague = league
        }
    }

    private struct BookClubLoad: Equatable { let bookId: UUID?; let loads: Int }

    /// Who in your club is where in the book you're reading. Asked for once both the shelf and the
    /// clubs are in; its place beside the cover is empty until then, so nothing on the page moves.
    private func loadBookClub() async {
        guard let bookId = shelf.reading.first?.bookId, let card = ClubCardCopy.reading(bookId, in: clubCards.values),
              let club = clubs?.first(where: { $0.id == card.clubId }) else {
            bookClub = nil
            return
        }
        var fresh = await api.bookCardClub(card, clubName: club.name, myName: shelf.displayName, myPhoto: shelf.avatarUrl)
        guard !Task.isCancelled else { return }
        // Places that didn't load (offline) stay as they were.
        if let old = bookClub, old.clubBookId == fresh?.clubBookId, fresh?.race.isEmpty == true {
            fresh?.race = old.race
            fresh?.faces = old.faces
            fresh?.me = old.me
        }
        Motion.run { bookClub = fresh }
    }

    /// How last week's friend league ended, on Mondays only (nil on other days or on failure).
    private func lastWeekLeagueIfMonday() async -> (UUID?, League?) {
        // Weekday 2 is Monday in the Gregorian calendar, whatever day the week starts on here.
        guard Calendar(identifier: .gregorian).component(.weekday, from: Date()) == 2 else { return (me, nil) }
        async let you = try? api.currentUserId()
        async let league = try? api.league(weeksAgo: 1)
        return (await you, await league)
    }

    /// Nil when the load failed, as opposed to an empty board.
    private func myAchievements() async -> [AchievementBoardEntry]? {
        guard let me = try? await api.currentUserId() else { return nil }
        return try? await api.achievementBoard(userId: me)
    }

    private var cheersList: AnyView {
        HStack(alignment: .top, spacing: 4) {
            cheerLines.frame(maxWidth: .infinity, alignment: .leading)
            // Puts the cheers away for good, on the website too; new ones show up again.
            CardCloseButton(label: "Clear cheers") {
                let cleared = cheers
                Motion.run { cheers = [] }
                Task {
                    do {
                        try await api.clearMyCheers()
                        notifications.cheersCleared()
                    } catch {
                        Motion.run { cheers = cleared }
                    }
                }
            }
        }
        .boxed()
    }

    private var cheerLines: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(HomeCheers.group(Array(cheers.prefix(3)), subject: cheerSubject), id: \.subject) { group in
                if let first = group.cheers.first, first.from != nil, let cheer = first.cheer {
                    // The whole line opens Social's Friend activity, with every cheer you've had lately.
                    Button { links.go(.cheers) } label: {
                        // The emoji hangs to the left, so a second line starts under the name.
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(cheer.emoji)
                            (Text(HomeCheers.names(group.cheers)).fontWeight(.semibold).foregroundColor(Theme.ink)
                                + Text(" cheered ").foregroundColor(Theme.inkMuted)
                                + Text(group.subject).foregroundColor(Theme.inkMuted))
                                .lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
                                .multilineTextAlignment(.leading)
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func cheerSubject(_ c: CheerReceived) -> String { HomeCheers.subject(c) }

    // MARK: - Layout around the Duo's crease (see FoldPosture)

    /// Flat, the usual scroll. Half open like a book, two panes either side of the crease:
    /// you and your book on the left, your week, clubs and what's next on the right. Half open
    /// like a laptop, your book on the top half, ready to read, and the rest scrolling below.
    @ViewBuilder private var postureLayout: some View {
        switch foldPosture {
        case .flat: flatScroll
        case .book(let crease): bookPosture(crease)
        case .laptop(let crease): laptopPosture(crease)
        }
    }

    private func bookPosture(_ crease: CGRect) -> AnyView {
        // You and the first card on the left, the rest on the right. Last week's league
        // keeps to the flat page.
        let cards = presentCards.filter { $0 != .league }
        let lead = HomeArrangement.lead(cards)
        let strips = HomeArrangement.stripCount(cards)
        // With the book first it leads the left pane, with your cheers and the short
        // strips under it; otherwise the strips, then your first card.
        let right = lead?.afterBook ?? Array(cards.dropFirst(strips + 1))
        return CreaseSplit(crease: crease) {
            homePane(creaseOn: SideStatusColumn.Sides(trailing: true)) {
                brandBar
                if let lead {
                    header(showsCheers: false)
                    currentRead()
                    if !cheers.isEmpty { cheersList }
                    ForEach(lead.strips) { card($0) }
                    listeningNudge
                } else {
                    header(showsCheers: true)
                    ForEach(cards.prefix(strips)) { card($0) }
                    listeningNudge
                    if let first = cards.dropFirst(strips).first { card(first) }
                }
            }
        } second: {
            homePane(creaseOn: SideStatusColumn.Sides(leading: true)) {
                ForEach(Array(right.enumerated()), id: \.element) { index, item in
                    if index == 0 {
                        // Starts level with the brand bar's title across the crease, not at
                        // the top edge: the 42pt row centres the title, so skip the space
                        // above it.
                        card(item)
                            .padding(.top, 4 + max(0, (42 - brandContentHeight) / 2))
                            .alignsWithSideClock(naturalTop: 12, height: 42)
                    } else {
                        card(item)
                    }
                }
                arrangeButton
            }
        }
        .boxed()
    }

    private func laptopPosture(_ crease: CGRect) -> AnyView {
        let cards = presentCards.filter { $0 != .league }
        let strips = HomeArrangement.stripCount(cards)
        // Your book on the top half, ready to read; with Continue reading switched off,
        // the greeting takes the top half and the cards scroll below.
        let bookOnTop = cards.contains(.current)
        return CreaseSplit(crease: crease) {
            if bookOnTop {
                currentRead()
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                homePane {
                    brandBar
                    header(showsCheers: true)
                    newsCards
                }
            }
        } second: {
            homePane {
                if bookOnTop {
                    brandBar
                    header(showsCheers: true)
                    newsCards
                }
                ForEach(cards.prefix(strips)) { card($0) }
                listeningNudge
                ForEach(cards.dropFirst(strips).filter { $0 != .current }) { card($0) }
                arrangeButton
            }
        }
        .boxed()
    }

    /// One scrolling pane of Home's cards, padded like the flat page. `creaseOn` names the
    /// pane's sides at the crease, where side-scrolling rows fade out instead of being cut.
    private func homePane(creaseOn: SideStatusColumn.Sides = .init(),
                          @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { content() }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .toTopOnTabTap()
        }
        .environment(\.creaseSides, creaseOn)
    }

    private var flatScroll: AnyView {
    ScrollViewReader { page in
    ScrollView {
        VStack(alignment: .leading, spacing: 28) {
            brandBar
            let cards = presentCards
            if let lead = HomeArrangement.lead(cards) {
                // The book first (the usual Home): Continue reading right under the greeting,
                // so it and its buttons are on the first screen of every device.
                header(showsCheers: false)
                // A newer version is worth one line above the book: under it the notice sat
                // behind the tab bar, or off the folded Duo's first screen.
                if showsUpdateAboveBook { UpdateAvailableCard(compact: true) }
                bookFirst(lead)
            } else {
                // Another card first: the news stay on top, then the short strips, the
                // first-day card, and the rest in your order.
                header(showsCheers: true)
                newsCards
                let strips = HomeArrangement.stripCount(cards)
                ForEach(cards.prefix(strips)) { card($0) }
                listeningNudge
                goalCard
                firstDayCard
                arrangedGrid(Array(cards.dropFirst(strips)))
            }
            if let error = shelf.error {
                Text(error).font(.callout).foregroundStyle(Theme.danger)
            }
            arrangeButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 32)
        .toTopOnTabTap()
    }
    // The button that sets the goal is at its card's foot, and the card gets shorter: back up to its title.
    .onChange(of: goalJustSet) { _, goal in
        if goal != nil { Motion.run { page.scrollTo(Self.goalCardID) } }
    }
    }
    .boxed()
    }

    private static let goalCardID = "goal-card"

    /// Home with Continue reading first. The usual order with every main card showing keeps
    /// the layouts tuned for it; your own arrangement pairs the book with the card you put
    /// next and lays the rest out in rows.
    @ViewBuilder private func bookFirst(_ lead: HomeArrangement.Lead) -> some View {
        if !usesUsualGrid {
            if let side = lead.side, HomeLayout.twoColumns(width: width, largeText: typeSize.isAccessibilitySize) {
                HStack(alignment: .top, spacing: 20) {
                    homeColumn { bookAndNews(lead.strips) }
                    homeColumn { card(side) }
                }
            } else {
                bookAndNews(lead.strips)
                if let side = lead.side { card(side) }
            }
            arrangedGrid(lead.rest)
        } else if twoColumns {
            // Side by side, like the website from 600px: the book you're in beside your
            // week, then your other books beside your clubs. Up next runs full width under both.
            let clubList = clubs.flatMap { $0.isEmpty ? nil : $0 }
            let hasStats = shelf.stats != nil
            let hasAlso = shelf.reading.count > 1
            let hasClubsCell = hasStats && clubList != nil
            // With only one of Also reading and Your clubs, Up next takes the other
            // half of that row instead of leaving it empty.
            let upNextInRow = hasAlso != hasClubsCell && !shelf.upNext.isEmpty
            if HomeLayout.stackedColumns(width: width) {
                // Wide (the Duo open sideways, iPad): two independent columns, the news and
                // your other books under Continue reading, your clubs under This week.
                let pairsTop = HomeLayout.pairsTopCards(hasBook: !shelf.reading.isEmpty, hasStats: hasStats,
                                                        largeText: typeSize > .xLarge)
                if pairsTop {
                    // The two cards on top end on the same line, so what's under them starts
                    // level too. This week is the compact card here: at its full height it ran
                    // far past Continue reading (Connor, 2026-12-24: "making the balance
                    // uneven"), and stretching the book to match was "too tall" (2026-12-17).
                    HStack(alignment: .top, spacing: 20) {
                        homeColumn { currentRead(fillsHeight: true) }
                        homeColumn { thisWeek(fillsHeight: true) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if pairsTop && !hasAlso && clubList == nil {
                    // Nothing for either column: the news, if any, takes the full width.
                    underBook(lead.strips)
                } else {
                    HStack(alignment: .top, spacing: 20) {
                        homeColumn {
                            if pairsTop { underBook(lead.strips) } else { bookAndNews(lead.strips) }
                            if hasAlso { alsoReading }
                        }
                        homeColumn {
                            if !pairsTop { thisWeek() }
                            if let clubList { yourClubs(clubList) }
                        }
                    }
                }
                // Up next runs the full width under both columns. Kept in the left column,
                // its row of covers was cut off halfway across the screen with an empty half
                // beside it (Connor, 2026-12-22).
                if !shelf.upNext.isEmpty { upNext }
            } else {
                if betweenBooks { goalCard; firstDayCard }
                HStack(alignment: .top, spacing: 20) {
                    homeColumn { currentRead(fillsHeight: hasStats) }
                    homeColumn {
                        thisWeek(fillsHeight: hasStats)
                        // No stats: just the short Almost there card, so the clubs move
                        // up under it rather than leaving the column half empty.
                        if !hasStats, let clubList { yourClubs(clubList) }
                    }
                }
                // Both cards take the taller one's height.
                .fixedSize(horizontal: false, vertical: true)
                underBook(lead.strips)
                if hasAlso || hasClubsCell {
                    HStack(alignment: .top, spacing: 20) {
                        homeColumn {
                            if hasAlso { alsoReading } else if upNextInRow { upNext }
                        }
                        homeColumn {
                            if hasStats, let clubList { yourClubs(clubList) } else if upNextInRow { upNext }
                        }
                    }
                }
                if !shelf.upNext.isEmpty && !upNextInRow { upNext }
            }
        } else {
            bookAndNews(lead.strips)
            thisWeek()
            if shelf.reading.count > 1 { alsoReading }
            if let clubs, !clubs.isEmpty { yourClubs(clubs) }
            if !shelf.upNext.isEmpty { upNext }
        }
    }

    /// No book on the go (and the shelf has loaded): the first-day card leads instead.
    private var betweenBooks: Bool { shelf.reading.isEmpty && !shelf.isLoading }

    /// The book, then what sits under it. Between books the first-day card comes first.
    @ViewBuilder private func bookAndNews(_ strips: [HomeCard]) -> some View {
        if betweenBooks { goalCard; firstDayCard }
        currentRead()
        underBook(strips)
    }

    /// Under Continue reading: the goal card at New Year, your cheers, the news cards, the short strips that follow the
    /// book, and (with a book on the go) the first-day card.
    @ViewBuilder private func underBook(_ strips: [HomeCard]) -> some View {
        if !betweenBooks { goalCard }
        if !cheers.isEmpty { cheersList }
        news(showsUpdate: !showsUpdateAboveBook)
        ForEach(strips) { card($0) }
        listeningNudge
        if !betweenBooks { firstDayCard }
    }

    /// The one-line update notice needs its title and button side by side: at the largest
    /// text sizes the full card goes under the book instead.
    private var showsUpdateAboveBook: Bool { !typeSize.isAccessibilitySize }

    /// A newer version, the push prompt and New for you.
    private var newsCards: AnyView { news(showsUpdate: true) }

    private func news(showsUpdate: Bool) -> AnyView {
        Group {
            if showsUpdate { UpdateAvailableCard() }
            // Not on a first day with nobody to hear from yet.
            if let clubs, !clubs.isEmpty || (friendCount ?? 0) > 0 { PushAskCard(place: .home, friendsOnly: clubs.isEmpty) }
            NewForYouCard(skipsCheers: !cheers.isEmpty, open: openNotification) { path.append(HomeRoute.notifications) }
        }
        .boxed()
    }

    /// At New Year, until the year has a goal or the card is closed; and then the goal just set on it.
    private var goalCard: AnyView {
        Group {
            if let year = goalJustSet?.year ?? shelf.goalPrompt {
                let startsLater = year > (shelf.stats?.year.year ?? year)
                // An issue of a comic doesn't count toward a goal in books.
                let book = shelf.reading.first.flatMap { $0.book.comicKind == "issue" ? nil : GoalShelf.Current(title: $0.book.title, percent: $0.progressPercent) }
                GoalPromptCard(year: year, startsLater: startsLater, lastYear: shelf.stats?.finishedLastYear,
                               finished: startsLater ? 0 : shelf.stats?.year.booksFinished ?? 0, book: book,
                               goal: goalJustSet?.goal?.target, picked: $pickedGoal) { books in
                    let goal = YearGoalChoice(unit: .books, target: books)
                    try await api.setYearlyGoal(year: year, goal: goal)
                    Haptics.success()
                    Motion.run {
                        goalJustSet = GoalYear(year: year, goal: goal, startsLater: startsLater)
                        pickedGoal = nil
                        shelf.goalWasSet()
                    }
                    Task { await shelf.refreshEverything() }
                } onOtherUnit: {
                    settingGoal = GoalYear(year: year, goal: goalJustSet?.goal, startsLater: startsLater)
                } onClose: {
                    Motion.run {
                        if goalJustSet == nil { shelf.closeGoalPrompt() }
                        (goalJustSet, pickedGoal) = (nil, nil)
                    }
                }
                .id(Self.goalCardID)
            }
        }
        .boxed()
    }

    private var showsGoalCard: Bool { goalJustSet != nil || shelf.goalPrompt != nil }

    /// One card that asks something at a time: at New Year the goal comes first, then after the
    /// first log the invite card stands in for Getting started, which comes back once it's closed
    /// (as on the website). They wait for the stats, which say whether to ask for a goal.
    private var firstDayCard: AnyView {
        Group {
            if !showsGoalCard, let clubs, let friendCount, !shelf.isLoading, shelf.stats != nil || shelf.settledVersion > 0 {
                if let invitePrompt, let username = shelf.username, showsInvitePrompt {
                    InvitePromptCard(username: username, club: InvitePromptCard.clubTarget(clubs)) { target in
                        switch target {
                        case .invite(let id): path.append(ClubRoute.invite(id))
                        case .start: startingClub = true
                        }
                    } onClose: {
                        Motion.run { self.invitePrompt = (invitePrompt.hasLogged, true) }
                        Task { try? await api.dismissInvitePrompt() }
                    }
                } else {
                    GettingStartedCard(hasBook: !shelf.entries.isEmpty, hasClub: !clubs.isEmpty, hasFriend: friendCount > 0,
                                       onImport: { importingBooks = true }, onFindFriends: { findingFriends = true })
                }
            }
        }
        .boxed()
    }

    private var showsInvitePrompt: Bool {
        guard let clubs, let friendCount, let invitePrompt, shelf.username != nil else { return false }
        return InvitePromptCard.shows(hasLogged: invitePrompt.hasLogged, done: invitePrompt.done,
                                      hasFriend: friendCount > 0, hasClub: !clubs.isEmpty)
    }

    /// Getting started is on screen (or about to be) asking for a first book, so the empty
    /// "Nothing on the go" card with its own Add a book would only repeat it.
    private var gettingStartedAsksForBook: Bool {
        !gettingStartedDismissed && shelf.entries.isEmpty && !showsInvitePrompt
    }

    // MARK: - Arrange Home

    private var arrangement: HomeArrangement { HomeArrangement(cached: arrangementCache) }

    /// The cards Home shows right now, in your order: not switched off, and with something
    /// to show.
    private var presentCards: [HomeCard] { arrangement.shown.filter(has) }

    /// Whether a card has anything to show right now. Continue reading always counts: it
    /// holds its place while the shelf loads, so the cards after it don't jump.
    private func has(_ card: HomeCard) -> Bool {
        switch card {
        case .league: lastWeekLeague != nil
        case .friends: !readingNow.isEmpty
        case .current: true
        case .week: shelf.stats != nil || (almost?.next != nil && shelf.username != nil)
        case .also: !alsoList.isEmpty
        case .clubs: clubs?.isEmpty == false
        case .next: !shelf.upNext.isEmpty
        }
    }

    /// The books under "Also reading": every book on the go but the one in Continue reading.
    /// With Continue reading switched off, all of them.
    private var alsoList: [ShelfEntry] {
        arrangement.isHidden(.current) ? shelf.reading : Array(shelf.reading.dropFirst())
    }

    /// The usual order with every main card showing keeps the layout tuned for it; any other
    /// arrangement lays the cards out in rows, in your order.
    private var usesUsualGrid: Bool {
        arrangement.isUsualOrder && !arrangement.hidden.contains { !$0.isStrip }
    }

    @ViewBuilder private func card(_ card: HomeCard) -> some View {
        switch card {
        case .league: if let lastWeekLeague { LastWeekLeagueCard(league: lastWeekLeague, me: me).boxed() }
        case .friends: ReadingNowStrip(rows: readingNow).boxed()
        case .current: currentRead()
        case .week: thisWeek()
        case .also: alsoReading
        case .clubs: if let clubs, !clubs.isEmpty { yourClubs(clubs) }
        case .next: upNext
        }
    }

    /// Your own arrangement: one column on a narrow screen; where two cards fit side by
    /// side, the full-width ones (Up next) get a row and the others pair up in order.
    @ViewBuilder private func arrangedGrid(_ cards: [HomeCard]) -> some View {
        if HomeLayout.twoColumns(width: width, largeText: typeSize.isAccessibilitySize) {
            ForEach(HomeArrangement.rows(cards), id: \.self) { row in
                if row.count == 2 {
                    HStack(alignment: .top, spacing: 20) {
                        homeColumn { card(row[0]) }
                        homeColumn { card(row[1]) }
                    }
                } else if let only = row.first {
                    card(only)
                }
            }
        } else {
            ForEach(cards) { card($0) }
        }
    }

    private var arrangeButton: some View {
        Button("Arrange Home") { arranging = true }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.inkMuted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// "Listening to …?" while another app plays audio and an audiobook is on the go.
    private var listeningNudge: AnyView {
        Group {
            if let entry = ListeningNudge.entry(
                reading: shelf.reading, otherAudioPlaying: otherAudioPlaying, enabled: nudgeEnabled,
                hiddenUntil: Date(timeIntervalSince1970: nudgeHiddenUntil)
            ) {
                ListeningNudgeCard(entry: entry) {
                    logging = entry
                } onAutomate: {
                    path.append(HomeRoute.audibleSetup)
                } onHide: {
                    Motion.run { nudgeHiddenUntil = Date().addingTimeInterval(ListeningNudge.hideFor).timeIntervalSince1970 }
                } onTurnOff: {
                    Motion.run { nudgeEnabled = false }
                    bookActions.show("Won't ask again. You can turn it back on in Settings.") {
                        Motion.run { nudgeEnabled = true }
                    }
                }
            }
        }
        .boxed()
    }

    private var brandBar: AnyView {
        HStack(spacing: 8) {
            Circle().fill(Theme.aurora).frame(width: 18, height: 18)
            Text("Book Worms").font(Theme.display(20, upTo: .extraExtraExtraLarge)).lineLimit(1)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { brandContentHeight = $0 }
            Spacer()
            // Your profile is the You tab, so there's no photo button here; the gear opens
            // Settings, as on Library and Social. In the Duo's column they're toolbar buttons.
            if !usesSideColumn {
                HStack(spacing: 0) {
                    NotificationBell { path.append(HomeRoute.notifications) }
                    SettingsGearButton { showsSettings = true }
                }
            }
        }
        .frame(height: 42)
        .foregroundStyle(Theme.ink)
        .padding(.top, 4)
        // On the iPhone Duo the row sits level with the clock in the side status column.
        // Content starts 8pt down (the stack's top padding) plus the 4pt above.
        .alignsWithSideClock(naturalTop: 12, height: 42)
        .boxed()
    }

    /// The greeting and today's pages. `showsCheers` where the news stay on top; with the
    /// book first the cheers go under it instead.
    private func header(showsCheers: Bool) -> AnyView {
        let when = Greeting.parts()
        // On a first start the name isn't known until the shelf loads: greet without it
        // rather than as "reader".
        let nameKnown = shelf.username != nil || !shelf.isLoading
        return VStack(alignment: .leading, spacing: 10) {
            Overline(when.overline)
            (nameKnown
                ? Text("\(when.greeting), ") + Text("\(shelf.firstName).").italic().fontWeight(.regular)
                : Text("\(when.greeting)."))
                // Already display-sized, so it stops growing at the largest standard size: at the
                // accessibility sizes it ran to three lines and filled a third of the first screen.
                .font(Theme.display(40, design: AppThemeStore.shared.headingDesign, upTo: .extraExtraExtraLarge))
                .foregroundStyle(Theme.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .minimumScaleFactor(0.7)
            // Today's goal only: the streak, the yearly goal and the week's pages are all on the
            // This week card just below, so they aren't repeated here.
            if let rings = shelf.stats?.rings, let today = rings.first {
                HStack(spacing: 6) {
                    RingStackView(rings: rings, size: 22, lineWidth: 3)
                    Chip(text: "\(today.caption) today")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showsCheers, !cheers.isEmpty { cheersList }
        }
        .padding(.top, 12)
        .boxed()
    }

    /// Two columns need room for both and something to put in the second.
    private var twoColumns: Bool {
        HomeLayout.twoColumns(width: width, largeText: typeSize.isAccessibilitySize)
            && (shelf.stats != nil || clubs?.isEmpty == false)
    }

    /// One column of a two-column row on Home.
    private func homeColumn(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 28) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The book you're in the middle of, or a nudge to add one.
    private func currentRead(fillsHeight: Bool = false) -> AnyView {
        Group {
            if let current = shelf.reading.first {
                ContinueReadingCard(
                    entry: current,
                    local: localBook(for: current),
                    estimate: shelf.stats?.estimate(for: current.id),
                    today: shelf.stats?.today,
                    club: bookClub?.bookId == current.bookId ? bookClub : nil,
                    fillsHeight: fillsHeight,
                    isWide: HomeLayout.stackedColumns(width: width)
                ) { local in
                    openBook = local
                } onLog: {
                    logging = current
                } onOpen: {
                    path.append(current)
                } onClub: { club in
                    path.append(ClubRoute.club(club))
                }
            } else if shelf.isLoading {
                loadingHero
            } else {
                if !gettingStartedAsksForBook { emptyHero }
                NextReadCard(api: api)
            }
        }
        .boxed()
    }

    /// Holds Continue reading's place while the shelf loads for the first time, so Home
    /// doesn't read as an empty account.
    private var loadingHero: some View {
        HStack(alignment: .top, spacing: 16) {
            RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(0.08)).frame(width: 88, height: 132)
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 5).fill(Theme.ink.opacity(0.08)).frame(width: 130, height: 12)
                RoundedRectangle(cornerRadius: 6).fill(Theme.ink.opacity(0.08)).frame(height: 24)
                RoundedRectangle(cornerRadius: 5).fill(Theme.ink.opacity(0.08)).frame(width: 100, height: 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading your books")
    }

    private func thisWeek(fillsHeight: Bool = false) -> AnyView {
        Group {
            if let stats = shelf.stats {
                ThisWeekCard(stats: stats, showsLink: true, asksForGoal: !showsGoalCard, almost: almost,
                             username: shelf.username, fillsHeight: fillsHeight,
                             isCompact: HomeLayout.compactWeek(width: width, largeText: typeSize.isAccessibilitySize))
            } else if let almost, almost.next != nil, let username = shelf.username {
                NavigationLink(value: PersonRoute(username: username, section: .achievements)) {
                    AlmostThereCard(entry: almost).glassPanel()
                }
                .buttonStyle(.plain)
            }
        }
        .boxed()
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline("Nothing on the go")
            Text("Add what you're reading now. Paper, Kindle and audiobooks all count; you log progress as you go.")
                .foregroundStyle(Theme.inkMuted)
            Button("Add a book") { links.go(.findBook) }
                .buttonStyle(.pill)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Your clubs as the same cards Social's Clubs half shows: the current read, your place next to
    /// the club's, new comments, and a button straight to the discussion or the vote.
    private func yourClubs(_ clubs: [ClubSummary]) -> AnyView {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow {
                Text("Your clubs").font(Theme.display(22)).foregroundStyle(Theme.ink)
            } trailing: {
                if clubs.count > HomeLayout.clubCards {
                    Button("See all \(clubs.count)") { links.go(.clubs) }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
            }
            ForEach(clubs.prefix(HomeLayout.clubCards)) { club in
                ClubCardView(club: club, card: clubCards[club.id], path: $path)
            }
        }
        .boxed()
    }

    /// Heading above the card, like Your clubs and Up next, so side by side the two headings
    /// and the cards under them start level.
    private var alsoReading: AnyView {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow {
                Text(arrangement.isHidden(.current) ? "Reading" : "Also reading").font(Theme.display(22)).foregroundStyle(Theme.ink)
            } trailing: {
                Button("Add") { links.go(.findBook) }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    .accessibilityLabel("Add a book")
            }
            VStack(spacing: 0) {
                ForEach(alsoList) { entry in
                    NavigationLink(value: entry) {
                        ShelfRow(entry: entry, local: localBook(for: entry), estimate: shelf.stats?.estimate(for: entry.id), today: shelf.stats?.today)
                    }
                    .zoomsFromCover(of: entry.bookId)
                    // The same swipe as a row in the Library: right to log, left to move or remove.
                    // Before the hold menu, so the menu wraps the row and its buttons as one: the
                    // other way round, a slow drag started the menu's lift and the row froze
                    // under the finger while the buttons kept coming.
                    .bookSwipeActions(ifOwn: entry)
                    .bookMenu(entry, image: library.entryCover(for: entry))
                    // Lines between books only, none under the last.
                    if entry.id != shelf.reading.last?.id { Divider().overlay(Theme.line) }
                }
            }
            .glassPanel()
        }
        .boxed()
    }

    private var upNext: AnyView {
        VStack(alignment: .leading, spacing: 12) {
            Text("Up next").font(Theme.display(22)).foregroundStyle(Theme.ink)
            PageRow {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shelf.upNext.prefix(10)) { entry in
                        let image = library.entryCover(for: entry)
                        NavigationLink(value: entry) {
                            VStack(alignment: .leading, spacing: 8) {
                                BookCoverView(
                                    title: entry.book.title,
                                    author: entry.book.authors.first,
                                    image: image,
                                    url: entry.coverUrl.flatMap(URL.init),
                                    width: 110
                                )
                                // A placeholder cover already prints the title; only real cover
                                // art needs it written underneath.
                                if image != nil || entry.coverUrl != nil {
                                    Text(entry.book.title)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.inkMuted)
                                        .lineLimit(2)
                                        // A 110pt column: past xxxLarge even "Of Mice" was cut to "Of Mic…".
                                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                        .frame(width: 110, alignment: .leading)
                                }
                            }
                        }
                        .zoomsFromCover(of: entry.bookId)
                        .bookMenu(entry, image: library.entryCover(for: entry))
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .boxed()
    }

    /// Opens the book a widget linked to: straight into the reader when the file is on this
    /// device, else its book page.
    /// Opens what a notification is about, and marks it read.
    private func openNotification(_ n: AppNotification) {
        notifications.markRead(n)
        go(to: n.destination)
    }

    private func go(to destination: AppNotification.Destination) {
        switch destination {
        // On this stack, over the list or Home, so Back returns to where you tapped.
        case .club(let route): path.append(route)
        case .buddyRead(let id): path.append(BuddyReadRoute(id: id))
        case .review(let id): path.append(ReviewRoute(id: id))
        case .shelf(let id, let replies): path.append(ShelfRoute(id: id, replies: replies))
        case .person(let username): path.append(PersonRoute(username: username))
        case .book(let bookId):
            if let entry = shelf.entry(bookId: bookId) { path.append(entry) } else { path.append(BookRoute(bookId: bookId)) }
        case .friends: links.go(.friends)
        case .cheers: links.go(.cheers)
        case .league: path.append(LeagueRoute())
        case .lending: path.append(LendingRoute())
        case .borrow(let copyId): path.append(BorrowRoute(copyId: copyId))
        case .awards: path.append(AwardsRoute())
        case .award(let slug): path.append(AwardRoute(slug: slug))
        case .numbers: path.append(NumbersRoute())
        case .myLending: links.go(.lendingShelf)
        case .clubs: links.go(.clubs)
        case .chat(let id): path.append(ChatRoute.conversation(id))
        case .messages: links.go(.messages)
        case .list: path.append(HomeRoute.notifications)
        case .web(let webPath): openURL(AppConfig.webURL.appending(path: webPath))
        case .audibleSetup: path.append(HomeRoute.audibleSetup)
        }
    }

    private func openLinkedBook() {
        guard case .book(let bookId) = links.pending else { return }
        guard let entry = shelf.entry(bookId: bookId) else {
            // Not in your library (a shared book link): show the book's page.
            if shelf.loadedAt != nil {
                links.pending = nil
                path = NavigationPath([BookRoute(bookId: bookId)])
            }
            return
        }
        links.pending = nil
        if let local = localBook(for: entry) {
            path = NavigationPath()
            openBook = local
        } else {
            path = NavigationPath([entry])
        }
    }

    /// A shortcut from the app's icon, once the shelf has loaded: the log form, the book itself
    /// or the reading timer for the book you're reading now. With nothing being read, Home's
    /// own "Add a book" is what shows.
    private func runQuickAction() {
        guard let action = links.pending, HomeQuickAction.handles(action), shelf.loadedAt != nil else { return }
        links.pending = nil
        guard let current = shelf.reading.first else { return }
        path = NavigationPath()
        switch action {
        case .logProgress:
            logging = current
        case .continueReading:
            links.pending = .book(current.bookId)
            openLinkedBook()
        case .startTimer:
            Task {
                // Ask the account first (the app may have only just opened): a timer already
                // running, here or on the website, stays as it is, and its bar is on screen.
                let timer = ReadingTimerStore.shared
                await timer.refresh()
                if timer.timer == nil { await timer.start(current) }
            }
        default:
            break
        }
    }

    private func localBook(for entry: ShelfEntry) -> LocalBook? {
        library.lastUsed(for: entry.id)
    }
}

/// First-day steps on Home: add a book, join a club, add a friend. Each step's button jumps to
/// where you do it; the card goes away once all three are done, or when dismissed.
struct GettingStartedCard: View {
    let hasBook: Bool
    let hasClub: Bool
    let hasFriend: Bool
    /// Opens the Goodreads/StoryGraph/Hardcover import.
    var onImport: (() -> Void)?
    /// Opens the list where you search for people, over Home.
    let onFindFriends: () -> Void
    @Environment(DeepLinks.self) private var links
    @AppStorage("home.gettingStarted.dismissed") private var dismissed = false

    var body: some View {
        if !dismissed, !(hasBook && hasClub && hasFriend) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Getting started").font(Theme.display(22)).foregroundStyle(Theme.ink)
                    Spacer()
                    CardCloseButton(label: "Hide getting started") { Motion.run { dismissed = true } }
                }
                step("Add a book you're reading", detail: "Any format: paper, e-reader or audiobook.", done: hasBook, action: "Add") { links.go(.findBook) }
                if !hasBook, let onImport {
                    Button(action: onImport) {
                        Label("Or bring your library from Goodreads, StoryGraph, Hardcover or Audible", systemImage: "square.and.arrow.down")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.accent)
                    }
                    .padding(.leading, 36)
                }
                step("Join or start a club", detail: "Got an invite code? Use Join with a code.", done: hasClub, action: "Clubs") { links.go(.clubs) }
                step("Add a friend", detail: "Friends see what you're reading and can cheer you on.", done: hasFriend, action: "Find", go: onFindFriends)
            }
            .glassPanel()
        }
    }

    private func step(_ title: String, detail: String, done: Bool, action: String, go: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Theme.accent : Theme.inkFaint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(done ? Theme.inkMuted : Theme.ink)
                    .strikethrough(done, color: Theme.inkFaint)
                if !done { Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            Spacer()
            if !done {
                Button(action, action: go).buttonStyle(.smallPill)
            }
        }
    }
}

/// "Invite a friend or your club", after a reader's first log; same rules and words as the
/// website's InvitePrompt (src/domain/signup-answers.ts). It stays until closed (which puts it
/// away on the website too) or the reader has a friend and a club.
struct InvitePromptCard: View {
    enum ClubTarget: Equatable { case invite(UUID), start }

    let username: String
    let club: ClubTarget?
    let openClub: (ClubTarget) -> Void
    let onClose: () -> Void

    static func shows(hasLogged: Bool, done: Bool, hasFriend: Bool, hasClub: Bool) -> Bool {
        hasLogged && !done && !(hasFriend && hasClub)
    }

    /// Invite people to the smallest club you run, start one if you're in none, or nothing
    /// if you're only a member somewhere.
    static func clubTarget(_ clubs: [ClubSummary]) -> ClubTarget? {
        if clubs.isEmpty { return .start }
        let run = clubs.filter { $0.role.isAdmin }.min { $0.memberCount < $1.memberCount }
        return run.map { .invite($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Reading's better together").font(Theme.display(22)).foregroundStyle(Theme.ink)
                Spacer()
                CardCloseButton(label: "Hide invite card", action: onClose)
            }
            Text("Bring a friend or your whole club along. They can log however they read: paper, e-reader or audiobook.")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(alignment: .leading, spacing: 10) { buttons }
            }
        }
        .glassPanel()
    }

    @ViewBuilder private var buttons: some View {
        ShareLink(item: AppConfig.webURL.appending(path: "people/\(username)"), message: Text("Add me on Book Worms")) {
            Label("Invite a friend", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.smallPill(selected: true))
        if let club {
            Button(club == .start ? "Start a club" : "Invite your club") { openClub(club) }
                .buttonStyle(.smallPill)
        }
    }
}

/// Home's hero: the current book, big, with a way back in.
struct ContinueReadingCard: View {
    let entry: ShelfEntry
    let local: LocalBook?
    let estimate: ReadingStats.FinishEstimate?
    let today: String?
    /// Your club, when it is on this book too: its faces and next date go under the chapter.
    var club: BookCardClub?
    /// In Home's two-column rows the card is as tall as This week: cover and title stay at the
    /// top, the progress line and buttons move to the bottom.
    var fillsHeight = false
    /// A wide column (the Duo open sideways, iPad). In a narrower one that fills its height (the
    /// Duo open upright) everything about the book is beside its cover, and your progress and the
    /// club's go under it on one line.
    var isWide = false
    var onRead: (LocalBook) -> Void
    /// Opens the log sheet right here (the most common thing people do on Home).
    var onLog: () -> Void = {}
    /// A tap anywhere else on the card (cover, title, background) opens the book page. The
    /// Continue and Log buttons keep their own one-tap actions: a Button wins its own taps
    /// over the card's tap gesture.
    var onOpen: () -> Void = {}
    var onClub: (UUID) -> Void = { _ in }
    @Environment(LibraryStore.self) private var library
    /// At accessibility sizes the author wraps instead of being cut to "Bram St…".
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Beside This week in a narrow column (the Duo open upright).
    private var isColumn: Bool { fillsHeight && !isWide }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if isColumn {
                HStack(alignment: .top, spacing: HomeLayout.columnCoverGap) {
                    cover(width: HomeLayout.columnCoverWidth)
                    aboutBesideCover
                }
                // Whatever This week still has over goes evenly above and below.
                columnProgress
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: .infinity)
            } else {
                // At accessibility sizes the cover goes above the title, which otherwise had a
                // column so narrow it broke "Dracula" mid-word.
                AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))) {
                    cover(width: coverWidth)
                    titleBlock
                }
                // Whatever This week still has over goes above the percent.
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
                // Its natural height: the percent row's Spacer sits in an AnyLayout and would
                // stretch down too when the column is taller than the card (the Duo open
                // sideways, beside This week), leaving a gap above the percent.
                progress.fixedSize(horizontal: false, vertical: true)
            }
            if typeSize.isAccessibilitySize {
                // One full-width button per line, so neither is cut down to "Log".
                VStack(spacing: 10) {
                    if let local {
                        Button { onRead(local) } label: { Label("Continue", systemImage: "play.fill") }
                            .buttonStyle(PillButtonStyle(fullWidth: true))
                    }
                    Button("Log progress", action: onLog)
                        .buttonStyle(PillButtonStyle(kind: local == nil ? .primary : .secondary, fullWidth: true))
                }
            } else if isColumn {
                columnButtons
            } else {
                HStack(spacing: 10) {
                    // Shorter labels when the full ones don't fit (folded iPhone Duo cut them to
                    // "Conti…" and "Log pro…"). The percent is already shown above the bar.
                    ViewThatFits(in: .horizontal) {
                        actionButtons(continueTitle: "Continue · \(Percent.whole(entry.progressPercent))%", logTitle: "Log progress")
                        actionButtons(continueTitle: "Continue", logTitle: "Log progress")
                        actionButtons(continueTitle: "Continue", logTitle: "Log")
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        .glassPanel()
        .contentShape(.rect(cornerRadius: 24))
        // The book's page grows from the card's cover (CoverZoom.swift).
        .opensBookPage(of: entry.bookId, perform: onOpen)
        // Held, the same menu as every other cover (log, finish, move, shelves, remove…).
        .bookMenu(bookId: entry.bookId, title: entry.book.title, author: entry.book.authors.first,
                  coverURL: entry.coverUrl.flatMap(URL.init(string:)), image: library.entryCover(for: entry), known: entry)
        .accessibilityAction(named: "Open book page", onOpen)
    }

    private func cover(width: CGFloat) -> some View {
        BookCoverView(
            title: entry.book.title,
            author: entry.book.authors.first,
            image: library.entryCover(for: entry),
            url: entry.coverUrl.flatMap(URL.init),
            width: width,
            // The one big cover on Home keeps its full-size art when it fills its space.
            detail: .full
        )
    }

    /// Beside This week, the size that makes both cards the same height.
    private var coverWidth: CGFloat { fillsHeight ? HomeLayout.pairedCoverWidth : 96 }

    /// What goes under the chapter: your club, or more about the book.
    private enum Extras { case all, faces, oneLine, none }

    /// The title and, in the space it leaves beside the cover, as much of the rest as fits: a long
    /// title keeps the card the height it was. Where the title isn't beside the cover, all of it.
    @ViewBuilder private var titleBlock: some View {
        if typeSize.isAccessibilitySize {
            titleLines(.all)
        } else {
            titleLines(.none)
                .hidden()
                .frame(maxWidth: .infinity, minHeight: coverWidth * 1.5, alignment: .topLeading)
                .overlay(alignment: .topLeading) {
                    ViewThatFits(in: .vertical) {
                        titleLines(.all)
                        titleLines(.faces)
                        titleLines(.oneLine)
                        titleLines(.none)
                    }
                }
        }
    }

    private func titleLines(_ extras: Extras) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Overline("Continue reading", color: Theme.accent)
            Text(entry.book.title)
                .font(Theme.display(24))
                .foregroundStyle(Theme.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if let chapter = local?.chapter {
                Text(chapter).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(1)
            } else {
                author.font(.subheadline)
            }
            if extras != .none {
                if let club {
                    BookCardClubView(
                        club: club, myPercent: entry.progressPercent,
                        shows: extras == .all ? .all : extras == .faces ? .faces : .line
                    ) { onClub(club.clubId) }
                } else if let local, local.chapter != nil {
                    aboutTheBook(local, all: extras == .all)
                }
            }
        }
    }

    private var author: some View {
        Text(entry.book.authors.joined(separator: ", ")).foregroundStyle(Theme.inkMuted)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
    }

    /// With no club on the book: who wrote it (the line above is the chapter) and what is left of the chapter.
    @ViewBuilder private func aboutTheBook(_ local: LocalBook, all: Bool) -> some View {
        let left = ReaderPagesLeft.inChapter(of: local)
        VStack(alignment: .leading, spacing: 4) {
            if all || left == nil { author }
            if let left { Text(left).foregroundStyle(Theme.inkMuted).lineLimit(typeSize.isAccessibilitySize ? 3 : 1) }
        }
        .font(.footnote)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            // At accessibility sizes the time left goes under the percent and wraps,
            // instead of being cut to "223 pages le…".
            let ax = typeSize.isAccessibilitySize
            AnyLayout(ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())) {
                Text(Percent.text(entry.progressPercent)).monospacedDigit()
                    .rollsNumber(Percent.whole(entry.progressPercent))
                    .font(.body)
                if !ax { Spacer() }
                if let estimate {
                    Text([estimate.remaining, today.flatMap(estimate.finishText)].compactMap { $0 }.joined(separator: " · "))
                        .lineLimit(ax ? 4 : 1)
                        .minimumScaleFactor(ax ? 1 : 0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.footnote)
            .foregroundStyle(Theme.inkMuted)
            AuroraProgressBar(fraction: entry.progressPercent / 100)
        }
    }

    // MARK: In a narrow column

    /// How much there is to say beside the cover: a long title leaves room for less.
    private enum About { case all, noPagesLeft, titleAndPlace }
    /// Four short lines hold a title that three big ones would cut ("The Lighthouse Keeper's M…").
    private enum TitleSize { case big, small }

    /// The book from the cover's top to its foot: what it is, then where you are in it.
    private var aboutBesideCover: some View {
        aboutLines(.titleAndPlace, .small)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .frame(maxWidth: .infinity, minHeight: HomeLayout.columnCoverWidth * 1.5, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                ViewThatFits(in: .vertical) {
                    aboutLines(.all, .big)
                    aboutLines(.noPagesLeft, .big)
                    aboutLines(.noPagesLeft, .small)
                    aboutLines(.titleAndPlace, .small)
                }
            }
    }

    private func aboutLines(_ about: About, _ size: TitleSize) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Overline("Continue reading", color: Theme.accent, lines: 1)
                .minimumScaleFactor(0.7)
            Text(entry.book.title)
                .font(Theme.display(size == .big ? 24 : 20))
                .foregroundStyle(Theme.ink)
                // The big one is never cut: when it doesn't fit, the small one is used.
                .lineLimit(size == .big ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            if about != .titleAndPlace || local?.chapter == nil {
                author.font(.subheadline).padding(.top, 2)
            }
            Spacer(minLength: 4)
            if let local, let chapter = local.chapter {
                Text(chapter).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                if about == .all, let left = ReaderPagesLeft.inChapter(of: local) {
                    Text(left).font(.footnote).foregroundStyle(Theme.inkMuted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Under the cover: how far you are, then one line for you and your club together. Two lines,
    /// one with faces and one without, looked like leftovers (Connor, 2026-12-30).
    private var columnProgress: some View {
        VStack(alignment: .leading, spacing: 12) {
            let finish = today.flatMap { estimate?.finishText(today: $0, pace: club == nil) }
            // The percent is as wide as the cover, so what's left starts right under the chapter.
            HStack(alignment: .lastTextBaseline, spacing: HomeLayout.columnCoverGap) {
                Text(Percent.text(entry.progressPercent)).monospacedDigit()
                    .rollsNumber(Percent.whole(entry.progressPercent))
                    .font(Theme.display(38))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: HomeLayout.columnCoverWidth, alignment: .leading)
                if let estimate {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(estimate.remaining).font(.subheadline).foregroundStyle(Theme.ink)
                        if let finish, club != nil {
                            Text(finish).font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let club, club.race.count > 1 {
                BookCardClubView(club: club, myPercent: entry.progressPercent, filled: true) { onClub(club.clubId) }
            } else {
                AuroraProgressBar(fraction: entry.progressPercent / 100, height: 6, track: Theme.lineStrong)
                if let club {
                    BookCardClubView(club: club, myPercent: entry.progressPercent) { onClub(club.clubId) }
                } else if let finish {
                    // Where the club's date would be, so the card doesn't end in a gap.
                    Text(finish).font(.footnote).foregroundStyle(Theme.inkMuted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }

    /// Both edges of the row line up with the rest of the card.
    private var columnButtons: some View {
        HStack(spacing: 10) {
            if let local {
                Button { onRead(local) } label: { Label("Continue", systemImage: "play.fill") }
                    .buttonStyle(PillButtonStyle(fullWidth: true))
                Button(action: onLog) { Text("Log").padding(.horizontal, 14) }
                    .buttonStyle(.pillSecondary)
                    .fixedSize()
            } else {
                Button("Log progress", action: onLog).buttonStyle(PillButtonStyle(fullWidth: true))
            }
        }
    }

    private func actionButtons(continueTitle: String, logTitle: String) -> some View {
        HStack(spacing: 10) {
            if let local {
                Button { onRead(local) } label: {
                    Label(continueTitle, systemImage: "play.fill").lineLimit(1)
                }
                .buttonStyle(.pill)
                .fixedSize()
            }
            Button(action: onLog) { Text(logTitle).lineLimit(1) }
                .buttonStyle(PillButtonStyle(kind: local == nil ? .primary : .secondary))
                .fixedSize()
        }
    }
}

/// A shelf entry as a compact row.
struct ShelfRow: View {
    let entry: ShelfEntry
    var local: LocalBook?
    var estimate: ReadingStats.FinishEstimate?
    var today: String?
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(
                title: entry.book.title,
                author: entry.book.authors.first,
                image: library.entryCover(for: entry),
                url: entry.coverUrl.flatMap(URL.init),
                width: 44
            )
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.book.title).font(Theme.display(17)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(entry.book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if entry.status == "reading" {
                    HStack(spacing: 8) {
                        AuroraProgressBar(fraction: entry.progressPercent / 100)
                        Text(Percent.text(entry.progressPercent)).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                            .rollsNumber(Percent.whole(entry.progressPercent))
                    }
                    if let estimate, let text = today.flatMap(estimate.finishText) ?? Optional(estimate.remaining) {
                        Text(text).font(.caption2).foregroundStyle(Theme.inkFaint)
                    }
                } else if let rating = entry.rating {
                    Stars(rating: rating, size: 11)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Pages Home pushes onto its own stack.
enum HomeRoute: String, Hashable, Codable { case notifications, audibleSetup }

/// When Home lays its cards out in two columns. The same 600 the website uses, which an
/// unfolded iPhone Duo (669pt upright, 951pt sideways) clears and a folded one (466pt) doesn't.
/// Accessibility text sizes need twice that: in half an iPad mini, titles were cut to
/// "The Pictu…" and "Done by Sun, Dec 27" took four lines.
enum HomeLayout {
    static let twoColumnWidth: CGFloat = 600
    static let largeTextTwoColumnWidth: CGFloat = 1150
    static func twoColumns(width: CGFloat, largeText: Bool = false) -> Bool {
        width >= (largeText ? largeTextTwoColumnWidth : twoColumnWidth)
    }
    /// From here the two columns stack their cards independently (the Duo open sideways at
    /// 951pt, iPads) rather than in rows of equal height, under a top pair that ends level
    /// (`pairsTopCards`). The unfolded upright Duo (669pt) keeps the rows.
    static let stackedColumnsWidth: CGFloat = 800
    static func stackedColumns(width: CGFloat) -> Bool { width >= stackedColumnsWidth }
    /// This week at its shorter size, wherever it sits beside another card. Large text needs the
    /// full card, with a line for each thing.
    static func compactWeek(width: CGFloat, largeText: Bool) -> Bool { twoColumns(width: width) && !largeText }
    /// In two wide columns, Continue reading and This week share one height when both are there.
    /// Between books the first-day card leads, and past xLarge text This week grows so much more
    /// than the book's card that matching it left a hole there.
    static func pairsTopCards(hasBook: Bool, hasStats: Bool, largeText: Bool) -> Bool { hasBook && hasStats && !largeText }
    /// Continue reading's cover beside the compact This week: with the yearly goal and Almost
    /// there on that card, the two come out the same height.
    static let pairedCoverWidth: CGFloat = 118
    /// Continue reading's cover in a narrow column (the Duo open upright): tall
    /// enough that little height is left over beside This week, and "CONTINUE READING" still fits
    /// on one line next to it.
    static let columnCoverWidth: CGFloat = 100
    static let columnCoverGap: CGFloat = 14
    /// How many clubs get a full card on Home before "See all".
    static let clubCards = 3
}

/// This week's bars plus the yearly goal, like the website's Home card. On Home the bars
/// open the full stats page and the goal opens Goals, and "Almost there" sits at its foot as a second link (to
/// your achievements), as on the website.
struct ThisWeekCard: View {
    let stats: ReadingStats
    var showsLink = false
    /// Off while Home's goal card is asking, so the two don't both say "Set a goal".
    var asksForGoal = true
    var almost: AchievementBoardEntry?
    var username: String?
    /// In Home's two-column rows the card stretches to its neighbour's height.
    var fillsHeight = false
    /// Home's two columns (the Duo open, iPad): the links share a line with what they belong to
    /// and the chart is lower, so the card is no taller than Continue reading beside it. Height
    /// left over goes to the chart.
    var isCompact = false

    private var spacing: CGFloat { isCompact ? 12 : 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if showsLink {
                NavigationLink(value: ReadingRoute.stats) { week.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                week
            }
            goal
            if let almost, almost.next != nil, let username {
                Divider().overlay(Theme.line)
                NavigationLink(value: PersonRoute(username: username, section: .achievements)) { AlmostThereCard(entry: almost) }
                    .buttonStyle(.plain)
            }
        }
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
        .glassPanel()
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if isCompact {
                VStack(alignment: .leading, spacing: 4) {
                    SectionHeaderRow { title } trailing: {
                        if showsLink { MoreLabel("See all stats") }
                    }
                    SectionHeaderRow { streak } trailing: { amount }
                }
                WeekBars(days: stats.lastSevenDays, today: stats.today, height: nil)
                    .frame(minHeight: WeekBars.compactHeight, idealHeight: WeekBars.compactHeight,
                           maxHeight: fillsHeight ? .infinity : WeekBars.compactHeight)
            } else {
                SectionHeaderRow { title } trailing: { amount }
                if showsLink { MoreLabel("See all stats") }
                streak
                WeekBars(days: stats.lastSevenDays, today: stats.today)
            }
        }
    }

    private var title: some View {
        Text("This week").font(Theme.display(22)).foregroundStyle(Theme.ink)
    }

    private var amount: some View {
        Text(DateFormatting.amount(pages: stats.thisWeek.pages, seconds: stats.thisWeek.seconds))
            .font(.footnote).foregroundStyle(Theme.inkMuted)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var streak: some View {
        Text(StatsCopy.streak(stats.streaks, lastSevenDays: stats.lastSevenDays)).font(.footnote).foregroundStyle(Theme.inkMuted)
    }

    /// With a goal to show, the compact card's row says it opens with an arrow, like the rows of
    /// Also reading, instead of a line of its own.
    private var opensGoalsByArrow: Bool { isCompact && showsLink && stats.currentGoal != nil }

    /// The year's goal, or a way to set one. On Home it opens Goals.
    @ViewBuilder private var goal: some View {
        let words = VStack(alignment: .leading, spacing: 12) {
            if let goal = stats.currentGoal {
                HStack(spacing: 12) {
                    GoalSummary(goal: goal, year: stats.year.year, ring: isCompact ? 46 : 56)
                    if opensGoalsByArrow {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                            .accessibilityHidden(true)
                    }
                }
            }
            if showsLink && !opensGoalsByArrow { MoreLabel(stats.currentGoal == nil && stats.upcomingGoal?.choice == nil ? "Set a goal" : "See your goals") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if showsLink, asksForGoal || stats.currentGoal != nil {
            Divider().overlay(Theme.line)
            NavigationLink(value: ReadingRoute.goals) { words.contentShape(Rectangle()) }.buttonStyle(.plain)
                .accessibilityHint(opensGoalsByArrow ? "Opens your goals" : "")
        } else if stats.currentGoal != nil {
            Divider().overlay(Theme.line)
            words
        }
    }
}

/// Home's cheers, one line per thing cheered: "Priya and Ana cheered your progress in The
/// Lantern Keeper" instead of the same book title twice, each line cut short.
enum HomeCheers {
    struct Group { let subject: String; let cheers: [CheerReceived] }

    static func group(_ cheers: [CheerReceived], subject: (CheerReceived) -> String) -> [Group] {
        var order: [String] = []
        var bySubject: [String: [CheerReceived]] = [:]
        for c in cheers where c.from != nil && c.cheer != nil {
            let s = subject(c)
            if bySubject[s] == nil { order.append(s) }
            bySubject[s, default: []].append(c)
        }
        return order.map { Group(subject: $0, cheers: bySubject[$0] ?? []) }
    }

    /// "your progress in Dune", "your finish of Dune", "your review of Dune", "your shelf Cozy
    /// fantasy", "your Doorstopper stamp".
    static func subject(_ c: CheerReceived) -> String {
        if let achievement = c.achievement { return "your \(Achievements.copy(for: achievement.key).name) stamp" }
        if let shelf = c.shelf { return "your shelf \(shelf.name)" }
        if let copy = c.copy, let book = copy.book {
            return "your \(ReviewAnswers.part(review: copy.review, rating: copy.rating).rawValue) of \(book.title)"
        }
        guard let event = c.event, let book = event.book else { return "your reading" }
        return event.percent >= 100 ? "your finish of \(book.title)" : "your progress in \(book.title)"
    }

    /// "Priya", "Priya and Ana", "Priya, Ana and Leo".
    static func names(_ cheers: [CheerReceived]) -> String {
        var seen = Set<String>()
        let names = cheers.compactMap { c -> String? in
            guard let from = c.from else { return nil }
            let first = Words.firstName(from.displayName)
            return seen.insert(first).inserted ? first : nil
        }
        return Words.listed(names)
    }
}
