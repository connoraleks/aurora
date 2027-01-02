import StoreKit
import SwiftUI

struct MainTabView: View {
    let api: AuroraAPI
    @State private var shelf: ShelfModel
    @State private var notifications: NotificationsModel
    private var push = PushRegistration.shared
    private var quickActions = QuickActions.shared
    /// The tab that shows. Kept with the scene, so the app reopens on it after iOS has closed
    /// it in the background (LastPlace).
    @SceneStorage(LastPlace.tabKey) private var selection: Tab = .home
    /// Which half of Social shows. It opens on Friends; links and notifications can pick Clubs.
    @SceneStorage(LastPlace.socialKey) private var socialSection: SocialSection = .friends
    /// Whose place that is, and since which sign-in. Signing out, or another account signing
    /// in, starts on Home with every tab on its first screen.
    @SceneStorage(LastPlace.ownerKey) private var placeOwner = ""
    @SceneStorage(LastPlace.stampKey) private var placeStamp = ""
    /// The window's safe area and size, to tell when the status bar is a side column (the
    /// iPhone Duo folded, or unfolded sideways) and our own tab rail replaces the system bar.
    @State private var insets = EdgeInsets()
    @State private var windowSize = CGSize.zero
    @State private var reselect = TabReselect()
    /// Where the arrow on a tab that a link opened goes back to.
    @State private var tabReturn = TabReturn()
    @State private var showsSettings = false
    @State private var makeItYours: MakeItYoursOpening?
    /// Where each tab's toolbar buttons end in the Duo's side column, so the rail keeps clear.
    @State private var columnToolbar = ColumnToolbarMetrics()
    /// What the front camera takes of the side column's foot (see CameraFoot).
    @State private var cameraFoot: CGFloat = 0
    /// Where the keyboard begins, while it's up: the rail makes way for it.
    @State private var keyboardTop: CGFloat?
    @Environment(LibraryStore.self) private var library
    @Environment(DeepLinks.self) private var links
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @Environment(\.iconMetrics) private var iconMetrics
    /// The tab bar and the rail are Night or Paper like cards, whatever the page's color.
    private let barScheme = SchemeOnCard()
    private var reviewPrompt = ReviewPrompt.shared
    /// Your profile photo for the You tab, in place of the person icon.
    private var tabAvatar = TabAvatar.shared
    private var readingTimer = ReadingTimerStore.shared

    /// Four tabs, the same as the website's nav (src/domain/nav.ts): Home, Library, Social
    /// (clubs and friends behind one switch) and You (your profile and account). Stats is a
    /// page behind Home's "This week" card and your own profile. Search sits apart from the
    /// four (iOS draws it as its own round button at the end of the bar; the website has a
    /// box in its header and a round button by its phone tab bar).
    enum Tab: String, Hashable {
        case home, shelf, social, you, search

        var title: String {
            switch self {
            case .home: "Home"
            case .shelf: "Library"
            case .social: "Social"
            case .you: "You"
            case .search: "Search"
            }
        }
    }

    init(api: AuroraAPI) {
        self.api = api
        _shelf = State(initialValue: ShelfModel(api: api))
        _notifications = State(initialValue: NotificationsModel(api: api))
    }

    private var usesRail: Bool { DuoTabRailLayout.applies(insets: insets) }

    var body: some View {
        tabs
            // Cmd-1…4 switch sections with a keyboard (iPad, or a phone with one paired).
            .background { tabShortcuts }
            // Full-screen layer: the rail sits in the safe-area column itself.
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear.allowsHitTesting(false)
                    rail
                }
                .ignoresSafeArea()
            }
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { insets = proxy.safeAreaInsets; windowSize = proxy.size }
                        .onChange(of: proxy.safeAreaInsets) { _, new in insets = new }
                        .onChange(of: proxy.size) { _, new in windowSize = new }
                }
                // The window, not what the keyboard leaves of it. With the keyboard up (Search,
                // the Library filter) its height came in as a bottom inset, so the rail and
                // Search button rode up into the clock and battery on the folded Duo (Connor,
                // 2026-12-19), and the shorter size read as the unfolded Duo's status column.
                .ignoresSafeArea(.keyboard)
            }
            .tracksCameraFoot($cameraFoot)
            .tracksKeyboardTop($keyboardTop)
            .environment(reselect)
            .environment(columnToolbar)
            .environment(\.usesSideColumn, usesRail)
            .environment(\.tabBack, tabBack)
            // Nil until `onAppear` below has claimed the place for whoever is signed in now,
            // so a tab that shows before then doesn't bring back someone else's pages.
            .environment(\.lastPlaceOwner, LastPlace.owner(saved: placeOwner, stamp: placeStamp, signedIn: api.placeOwner))
            .onAppear {
                let owner = api.placeOwner ?? ""
                guard placeOwner != owner else { return }
                // Started by a book file: the Library stays up to add it.
                selection = IncomingFiles.shared.waiting.isEmpty ? .home : .shelf
                socialSection = .friends
                placeOwner = owner
                placeStamp = UUID().uuidString
            }
        // Your name or photo changed in Settings: Home's greeting and the You tab show it right away.
        .onReceive(NotificationCenter.default.publisher(for: .auroraProfileChanged)) { _ in
            Task { await shelf.load(force: true) }
        }
        // The You tab shows your photo once it's known (the last launch's straight away); a
        // missing photo before your profile has loaded isn't a removed one.
        .task(id: AvatarSource(url: shelf.avatarUrl, loaded: shelf.loadedAt != nil)) {
            if shelf.avatarUrl != nil || shelf.loadedAt != nil { await tabAvatar.show(shelf.avatarUrl) }
        }
        // Settings from a "What's new" button, over the tab you're on.
        .settingsSheet(isPresented: $showsSettings, api: api)
        // The walkthrough of the ways to customize the app, from What's new or Search, or by itself once.
        .sheet(item: $makeItYours) { MakeItYoursView(api: api, byItself: $0 == .byItself) }
        .environment(shelf)
        .environment(notifications)
        // Stop on the reading timer (bar or Lock Screen): the book's log form with the time read.
        .sheet(item: Binding(get: { readingTimer.logging }, set: { readingTimer.logging = $0 })) { logging in
            ReadingTimerLogSheet(api: api, logging: logging)
                .environment(shelf)
        }
        // The reading timer lives on the account: read it now and whenever the app comes back.
        .task { await readingTimer.attach(api: api) }
        // Signed out: no timer, and none left on the Lock Screen; the next sign-in starts on Home.
        .onDisappear {
            readingTimer.reset()
            placeOwner = ""
        }
        // Notifications: the list and badges, this phone's push token, taps on a push.
        // Three tasks that run side by side: the badges used to wait for push setup (iOS's
        // notification settings, then a time-zone save) and the profanity setting, and on
        // a fresh install showed ~35 s late. The filter applies when rows draw and starts on,
        // so the list can load before it.
        .task { await notifications.refreshIfStale() }
        .task { await notifications.loadProfanitySetting() }
        .task { await push.attach(api: api) }
        .onChange(of: push.received) { _, _ in Task { await notifications.refresh() } }
        // Just finished a book: let the sheet close and the finish moment play, then let iOS
        // decide whether to ask for a rating.
        .onChange(of: reviewPrompt.askCount) { _, _ in
            Task {
                try? await Task.sleep(for: .seconds(1.5 + FinishMoment.shared.style.seconds))
                requestReview()
            }
        }
        // The stamp or confetti for a book finished today, over every tab.
        .showsFinishMoment()
        // The choice may have been changed on the website.
        .task {
            if let saved = try? await api.finishMoment() { FinishMoment.shared.store(saved) }
        }
        .onChange(of: push.openedPath, initial: true) { _, path in
            guard let path else { return }
            push.openedPath = nil
            links.pending = .notification(path)
        }
        // A shortcut from the app's icon (hold it on the Home Screen).
        .onChange(of: quickActions.pending, initial: true) { _, action in
            guard let action else { return }
            quickActions.pending = nil
            links.pending = action.route
        }
        .environment(\.auroraAPI, api)
        // New achievements are stamped on screen moments after what earned them (AchievementCenter).
        .achievementUnlocks(api: api, trigger: shelf.version, unread: notifications.known?.unread)
        // Make it yours once, or What's new after an update (its list comes from the website).
        .opensAtStart(api: api) { makeItYours = .byItself }
        // "A newer version is out" on Home and in Settings (checked again when the app comes back),
        // and over everything when this one is too old.
        .task { await AppUpdateCheck.shared.refresh() }
        .asksForNeededUpdate()
        // Pick up settings changed on the website (theme, background, usage-stats switch).
        .task { await api.syncDeviceSettings() }
        // Progress logged as an audiobook or paper copy moves the in-app book along too.
        .onChange(of: shelf.version) { _, _ in
            library.noteShelfProgress(shelf.entries)
            library.noteSeries(shelf.entries)
            BookPlaces.shared.shelfChanged(shelf.entries)
        }
        // From the start too: a file can be what opened the app, and the Library, which adds it,
        // isn't there until its tab first shows.
        .onChange(of: IncomingFiles.shared.waiting.isEmpty, initial: true) { _, none in
            guard !none else { return }
            selection = .shelf
            PlaceLinks.shared.followed(to: .shelf)
        }
        // Widgets: refresh their snapshot whenever the shelf reloads (once its stats are in
        // too: they show the streak and time left), and on the way out.
        .task(id: shelf.settledVersion) { await WidgetSync.update(shelf: shelf, library: library) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await WidgetSync.update(shelf: shelf, library: library) } }
            if phase == .active {
                Task {
                    // Logs made from a widget while the app couldn't save them.
                    await WidgetActions.flush()
                    // A timer started, paused or stopped on the website (or the Lock Screen).
                    await readingTimer.refreshIfStale()
                    await shelf.load()
                }
                Task { await notifications.refreshIfStale() }
                Task { await AppUpdateCheck.shared.refresh() }
            }
        }
        .onChange(of: links.pending, initial: true) { _, route in
            let from = selection
            switch route {
            case .stats, .goals, .history:
                // HomeView pushes the page and clears the link.
                selection = .home
            case .home:
                showFirstScreen(.home)
                links.pending = nil
            case .shelf:
                showFirstScreen(.shelf)
                links.pending = nil
            case .discover, .importBooks, .importFile, .libraryTag, .lendingShelf:
                // ShelfView switches to Discover, opens the sheet or the shelf, or narrows to the tag, and clears the link.
                selection = .shelf
            case .clubs:
                showSocial(.clubs)
                showFirstScreen(.social)
                links.pending = nil
            case .friends:
                showSocial(.friends)
                showFirstScreen(.social)
                links.pending = nil
            case .messages:
                showSocial(.messages)
                showFirstScreen(.social)
                links.pending = nil
            case .chat:
                // SocialView pushes the chat over the Messages list and clears the link.
                showSocial(.messages)
            case .you:
                showFirstScreen(.you)
                links.pending = nil
            case .settings:
                links.pending = nil
                showsSettings = true
            case .makeItYours:
                links.pending = nil
                makeItYours = .asked
            case .search, .findBook, .author, .series:
                // SearchView puts the words in its box, gets ready to find a book or opens the
                // author, and clears the link.
                selection = .search
            case .league, .cheers:
                // SocialView switches to Friends, pushes the league page, or scrolls to
                // the cheers, and clears the link.
                selection = .social
            case .join, .club:
                // ClubsView opens the join sheet or pushes the club screen, and clears the link.
                showSocial(.clubs)
            case .book, .logProgress, .continueReading, .startTimer:
                // HomeView opens the book (or its log form, or starts its timer) and clears the link.
                selection = .home
            case .notification(let path):
                let destination = AppNotification.destination(forPath: path)
                if destination == .friends {
                    showSocial(.friends)
                    showFirstScreen(.social)
                    links.pending = nil
                } else if destination == .league {
                    links.pending = .league
                } else if destination == .cheers {
                    links.pending = .cheers
                } else if destination == .myLending {
                    links.pending = .lendingShelf
                } else if destination == .clubs {
                    showSocial(.clubs)
                    showFirstScreen(.social)
                    links.pending = nil
                } else if destination == .messages {
                    links.pending = .messages
                } else if case .some(.chat(let id)) = destination {
                    links.pending = .chat(.conversation(id))
                } else if case .some(.club(let route)) = destination {
                    // Club screens open under the Social tab.
                    links.pending = .club(route)
                } else {
                    // HomeView pushes the screen and clears the link.
                    selection = .home
                }
            case nil:
                break
            }
            // The tab a link leads to opens the way the link says, not on the pages it had
            // open last time (LastPlace).
            if route != nil { PlaceLinks.shared.followed(to: selection) }
            if route != nil, links.leavesWayBack {
                links.leavesWayBack = false
                tabReturn.followed(from: from, to: selection)
            }
        }
        .onChange(of: selection) { _, tab in tabReturn.showing(tab) }
        .toolbarBackground(.ultraThinMaterial, for: .tabBar)
    }

    /// The four sections. On iPad (iOS 18+) they become a sidebar that folds back into the
    /// top tab bar when the window is narrow or the reader hides it; iPhone keeps its tab bar.
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            TabView(selection: tabSelection) {
                SwiftUI.Tab("Home", systemImage: "house", value: Tab.home) {
                    HomeView(api: api)
                        .miniPlayer(api: api)
                }
                SwiftUI.Tab("Library", systemImage: "books.vertical", value: Tab.shelf) {
                    ShelfView(api: api)
                        .miniPlayer(api: api)
                }
                SwiftUI.Tab("Social", systemImage: "person.2", value: Tab.social) {
                    SocialView(api: api, section: $socialSection)
                        .miniPlayer(api: api)
                }
                .badge(notifications.badges.socialTotal)
                SwiftUI.Tab(value: Tab.you) {
                    YouView(api: api)
                        .miniPlayer(api: api)
                } label: {
                    Label { Text("You") } icon: { youIcon }
                }
                SwiftUI.Tab(value: Tab.search, role: .search) {
                    SearchView(api: api)
                        .miniPlayer(api: api)
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .tabViewSidebarHeader {
                HStack(spacing: 8) {
                    Circle().fill(Theme.aurora).frame(width: 16, height: 16)
                    Text("Book Worms").font(Theme.display(20, upTo: .extraExtraExtraLarge)).foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        } else if #available(iOS 18.0, *) {
            // Where the status bar is a column down the right edge, iOS shrinks this bar to
            // an icon-only pill in that column; it's hidden there and `rail` draws the tabs.
            TabView(selection: tabSelection) {
                SwiftUI.Tab("Home", systemImage: "house", value: Tab.home) {
                    HomeView(api: api)
                        .miniPlayer(api: api)
                        .environment(\.columnToolbarTab, .home)
                        .hidesTabBar(usesRail)
                        .tabBarOnCard()
                }
                SwiftUI.Tab("Library", systemImage: "books.vertical", value: Tab.shelf) {
                    ShelfView(api: api)
                        .miniPlayer(api: api)
                        .environment(\.columnToolbarTab, .shelf)
                        .hidesTabBar(usesRail)
                        .tabBarOnCard()
                }
                SwiftUI.Tab("Social", systemImage: "person.2", value: Tab.social) {
                    SocialView(api: api, section: $socialSection)
                        .miniPlayer(api: api)
                        .environment(\.columnToolbarTab, .social)
                        .hidesTabBar(usesRail)
                        .tabBarOnCard()
                }
                .badge(notifications.badges.socialTotal)
                SwiftUI.Tab(value: Tab.you) {
                    YouView(api: api)
                        .miniPlayer(api: api)
                        .environment(\.columnToolbarTab, .you)
                        .hidesTabBar(usesRail)
                        .tabBarOnCard()
                } label: {
                    Label { Text("You") } icon: { youIcon }
                }
                // Its own round button at the end of the bar on iOS 26 and later.
                SwiftUI.Tab("Search", systemImage: "magnifyingglass", value: Tab.search, role: searchRole) {
                    SearchView(api: api)
                        .miniPlayer(api: api)
                        .environment(\.columnToolbarTab, .search)
                        .hidesTabBar(usesRail)
                        .tabBarOnCard()
                }
            }
        } else {
            TabView(selection: tabSelection) {
                HomeView(api: api)
                    .miniPlayer(api: api)
                    .environment(\.columnToolbarTab, .home)
                    .hidesTabBar(usesRail)
                    .tabBarOnCard()
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(Tab.home)
                ShelfView(api: api)
                    .miniPlayer(api: api)
                    .environment(\.columnToolbarTab, .shelf)
                    .hidesTabBar(usesRail)
                    .tabBarOnCard()
                    .tabItem { Label("Library", systemImage: "books.vertical") }
                    .tag(Tab.shelf)
                SocialView(api: api, section: $socialSection)
                    .miniPlayer(api: api)
                    .environment(\.columnToolbarTab, .social)
                    .hidesTabBar(usesRail)
                    .tabBarOnCard()
                    .tabItem { Label("Social", systemImage: "person.2") }
                    .badge(notifications.badges.socialTotal)
                    .tag(Tab.social)
                YouView(api: api)
                    .miniPlayer(api: api)
                    .environment(\.columnToolbarTab, .you)
                    .hidesTabBar(usesRail)
                    .tabBarOnCard()
                    .tabItem { Label { Text("You") } icon: { youIcon } }
                    .tag(Tab.you)
                SearchView(api: api)
                    .miniPlayer(api: api)
                    .environment(\.columnToolbarTab, .search)
                    .hidesTabBar(usesRail)
                    .tabBarOnCard()
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(Tab.search)
            }
        }
    }

    /// What sets Search apart on iPhone: iOS 27 draws a `.search` tab as one more in the row,
    /// and gives the round button to `.prominent`.
    @available(iOS 18.0, *)
    private var searchRole: TabRole {
        if #available(iOS 27.0, *) { .prominent } else { .search }
    }

    /// The Duo's side-column tab rail, sized to the column and to the free height under
    /// the status items.
    @ViewBuilder private var rail: some View {
        if usesRail, UIDevice.current.userInterfaceIdiom == .phone {
            let fullHeight = windowSize.height + insets.top + insets.bottom
            let free = fullHeight - DuoTabRailLayout.statusBottom(size: windowSize) - insets.bottom - 12
            // Above the front camera when the folded phone is turned to the right.
            let bottomPadding = max(insets.bottom, 8, cameraFoot)
            // Search is a round button of its own under the four, as iOS draws it at the end
            // of its tab bar; the rail fits in what's left above it.
            let searchSide = DuoTabRailLayout.searchButtonSide(metrics: iconMetrics)
            let searchRoom = searchSide + DuoTabRailLayout.searchButtonGap
            let fit = DuoTabRailLayout.fit(
                toolbarBottom: columnToolbar.bottom(for: selection).map { $0 + ColumnToolbarLayout.debugOffset },
                railBottom: fullHeight - bottomPadding - searchRoom,
                tabs: 4,
                metrics: iconMetrics
            )
            let foot = fullHeight - bottomPadding
            let covered = DuoTabRailLayout.isCovered(top: foot - searchRoom - fit.height(tabs: 4), foot: foot, keyboardTop: keyboardTop)
            ZStack(alignment: .bottomTrailing) {
                if !covered {
                    VStack(spacing: DuoTabRailLayout.searchButtonGap) {
                        DuoTabRail(
                            items: [
                                .init(tab: .home, title: "Home", systemImage: "house"),
                                .init(tab: .shelf, title: "Library", systemImage: "books.vertical"),
                                .init(tab: .social, title: "Social", systemImage: "person.2", badge: notifications.badges.socialTotal),
                                .init(tab: .you, title: "You", systemImage: "person.crop.circle",
                                      image: tabAvatar.tabImage(selected: selection == .you, ring: UIColor(Theme.accent), scheme: barScheme.value)),
                            ],
                            selection: $selection,
                            width: insets.trailing - 12,
                            height: max(4 * 56 + 12, (free - searchRoom) * DuoTabRailLayout.fraction),
                            onReselect: { reselect.reselect($0) },
                            fit: fit
                        )
                        DuoSearchButton(selected: selection == .search, side: searchSide) {
                            open(.search)
                        }
                        .frame(width: insets.trailing - 12)
                    }
                    // Under the clock and the column's toolbar buttons, which iOS centers a few
                    // points left of the column's middle.
                    .padding(.trailing, 6 + DuoTabRailLayout.systemCenterShift)
                    .padding(.bottom, bottomPadding)
                    .transition(.opacity)
                }
            }
            .settles(on: covered)
        }
    }

    /// Your photo, ringed in the accent color while You is open, or the person icon.
    private var youIcon: Image { tabAvatar.icon(selected: selection == .you, scheme: barScheme.value) }

    /// What the You tab's photo comes from.
    private struct AvatarSource: Equatable {
        let url: String?
        let loaded: Bool
    }

    /// What the system tab bar and sidebar pick. A tap on the tab that's showing sets the same
    /// tab again: iOS goes back and scrolls to the top by itself, and the tab hears of it for
    /// what iOS leaves out (TabReselect).
    private var tabSelection: Binding<Tab> {
        Binding {
            selection
        } set: { tab in
            if tab == selection { reselect.systemTap(tab) } else { selection = tab }
        }
    }

    /// A tab picked on our own controls (the Duo's Search button, a keyboard shortcut): it
    /// comes forward, or, already showing, goes back and to its top as from the tab bar.
    private func open(_ tab: Tab) {
        if selection == tab { reselect.reselect(tab) } else { selection = tab }
    }

    /// A link to a tab itself (a widget's "Library", one of Home's steps): the tab comes forward
    /// on its first screen, whatever page was left open on it, as a tap on the tab would.
    private func showFirstScreen(_ tab: Tab) {
        selection = tab
        reselect.reselect(tab)
    }

    /// Back to the tab a link was tapped on, as it was left.
    private var tabBack: TabBack? {
        tabReturn.origin.map { tab in
            // Still the way back: a search that ends because the reader left Search asks too.
            TabBack(title: tab.title) { if tabReturn.origin == tab { selection = tab } }
        }
    }

    /// Opens the Social tab on Friends, Clubs or Messages.
    private func showSocial(_ section: SocialSection) {
        socialSection = section
        selection = .social
    }

    /// Invisible buttons that carry the Cmd-number shortcuts (they show in the iPad's
    /// hold-Command list and the menu bar).
    private var tabShortcuts: some View {
        Group {
            Button("Home") { open(.home) }.keyboardShortcut("1", modifiers: .command)
            Button("Library") { open(.shelf) }.keyboardShortcut("2", modifiers: .command)
            Button("Social") { open(.social) }.keyboardShortcut("3", modifiers: .command)
            Button("You") { open(.you) }.keyboardShortcut("4", modifiers: .command)
            Button("Search") { open(.search) }.keyboardShortcut("5", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension View {
    /// Hides the system's tab bar where the rail stands in for it. It says nothing otherwise: even
    /// `.automatic` here would overrule a page that hides the bar for itself (a chat). Said from
    /// behind the tab, so a Duo folding or unfolding keeps the page and what's being typed in it.
    func hidesTabBar(_ hidden: Bool) -> some View {
        background {
            if hidden { Color.clear.toolbar(.hidden, for: .tabBar) }
        }
    }
}
