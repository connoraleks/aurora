import StoreKit
import SwiftUI

struct MainTabView: View {
    let api: AuroraAPI
    @Binding var incomingFile: URL?
    @State private var shelf: ShelfModel
    @State private var notifications: NotificationsModel
    private var push = PushRegistration.shared
    @State private var selection: Tab = .home
    @Environment(LibraryStore.self) private var library
    @Environment(DeepLinks.self) private var links
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    private var reviewPrompt = ReviewPrompt.shared

    /// Four tabs. Stats is a page behind Home's "This week" card and your own profile.
    enum Tab: Hashable { case home, shelf, clubs, friends }

    init(api: AuroraAPI, incomingFile: Binding<URL?>) {
        self.api = api
        _incomingFile = incomingFile
        _shelf = State(initialValue: ShelfModel(api: api))
        _notifications = State(initialValue: NotificationsModel(api: api))
    }

    var body: some View {
        tabs
            // Cmd-1…4 switch sections with a keyboard (iPad, or a phone with one paired).
            .background { tabShortcuts }
        // Your name or photo changed in Settings: the account button shows it right away.
        .onReceive(NotificationCenter.default.publisher(for: .auroraProfileChanged)) { _ in
            Task { await shelf.load(force: true) }
        }
        .environment(shelf)
        .environment(notifications)
        // Notifications: the list and badges, this phone's push token, taps on a push.
        .task {
            await push.attach(api: api)
            await notifications.loadProfanitySetting()
            await notifications.refresh()
        }
        .onChange(of: push.received) { _, _ in Task { await notifications.refresh() } }
        // Just finished a book: let the sheet close, then let iOS decide whether to ask for a rating.
        .onChange(of: reviewPrompt.askCount) { _, _ in
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                requestReview()
            }
        }
        .onChange(of: push.openedPath, initial: true) { _, path in
            guard let path else { return }
            push.openedPath = nil
            links.pending = .notification(path)
        }
        .environment(\.auroraAPI, api)
        // New achievements are stamped on screen when the app opens or comes back.
        .achievementUnlocks(api: api, trigger: shelf.version)
        // Once after an update with new features (the list comes from the website).
        .whatsNewOnUpdate(api: api)
        // Pick up appearance changed on the website (theme, background).
        .task {
            if let settings = try? await api.accountSettings() { AppearancePrefs.store(settings) }
        }
        // Progress logged as an audiobook or paper copy moves the in-app book along too.
        .onChange(of: shelf.version) { _, _ in
            library.noteShelfProgress(shelf.entries)
            library.noteSeries(shelf.entries)
        }
        .onChange(of: incomingFile) { _, url in
            if url != nil { selection = .shelf }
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
                    await shelf.load()
                }
                Task { await notifications.refresh() }
            }
        }
        .onChange(of: links.pending, initial: true) { _, route in
            switch route {
            case .stats:
                // HomeView pushes the stats page and clears the link.
                selection = .home
            case .home:
                selection = .home
                links.pending = nil
            case .shelf:
                selection = .shelf
                links.pending = nil
            case .discover, .importBooks, .findBook:
                // ShelfView switches to Discover or opens the sheet, and clears the link.
                selection = .shelf
            case .clubs:
                selection = .clubs
                links.pending = nil
            case .friends:
                selection = .friends
                links.pending = nil
            case .league:
                // FriendsView pushes the league page and clears the link.
                selection = .friends
            case .join, .club:
                // ClubsView opens the join sheet or pushes the club screen, and clears the link.
                selection = .clubs
            case .book:
                // HomeView opens the book and clears the link.
                selection = .home
            case .notification(let path):
                let destination = AppNotification.destination(forPath: path)
                if destination == .friends {
                    selection = .friends
                    links.pending = nil
                } else if destination == .league {
                    links.pending = .league
                } else if destination == .clubs {
                    selection = .clubs
                    links.pending = nil
                } else if case .some(.club(let route)) = destination {
                    // Club screens open under the Clubs tab.
                    links.pending = .club(route)
                } else {
                    // HomeView pushes the screen and clears the link.
                    selection = .home
                }
            case nil:
                break
            }
        }
        .toolbarBackground(.ultraThinMaterial, for: .tabBar)
    }

    /// The four sections. On iPad (iOS 18+) they become a sidebar that folds back into the
    /// top tab bar when the window is narrow or the reader hides it; iPhone keeps its tab bar.
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            TabView(selection: $selection) {
                SwiftUI.Tab("Home", systemImage: "house", value: Tab.home) {
                    HomeView(api: api)
                }
                SwiftUI.Tab("Library", systemImage: "books.vertical", value: Tab.shelf) {
                    ShelfView(api: api, incomingFile: $incomingFile)
                }
                SwiftUI.Tab("Clubs", systemImage: "person.3", value: Tab.clubs) {
                    ClubsView(api: api)
                }
                .badge(notifications.badges.clubsTotal)
                SwiftUI.Tab("Friends", systemImage: "person.2", value: Tab.friends) {
                    FriendsView(api: api)
                }
                .badge(notifications.badges.friends)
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
        } else {
            TabView(selection: $selection) {
                HomeView(api: api)
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(Tab.home)
                ShelfView(api: api, incomingFile: $incomingFile)
                    .tabItem { Label("Library", systemImage: "books.vertical") }
                    .tag(Tab.shelf)
                ClubsView(api: api)
                    .tabItem { Label("Clubs", systemImage: "person.3") }
                    .badge(notifications.badges.clubsTotal)
                    .tag(Tab.clubs)
                FriendsView(api: api)
                    .tabItem { Label("Friends", systemImage: "person.2") }
                    .badge(notifications.badges.friends)
                    .tag(Tab.friends)
            }
        }
    }

    /// Invisible buttons that carry the Cmd-number shortcuts (they show in the iPad's
    /// hold-Command list and the menu bar).
    private var tabShortcuts: some View {
        Group {
            Button("Home") { selection = .home }.keyboardShortcut("1", modifiers: .command)
            Button("Library") { selection = .shelf }.keyboardShortcut("2", modifiers: .command)
            Button("Clubs") { selection = .clubs }.keyboardShortcut("3", modifiers: .command)
            Button("Friends") { selection = .friends }.keyboardShortcut("4", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
