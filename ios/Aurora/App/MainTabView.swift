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

    /// Four tabs. Stats is a page behind Home's "This week" card and your own profile.
    enum Tab: Hashable { case home, shelf, clubs, friends }

    init(api: AuroraAPI, incomingFile: Binding<URL?>) {
        self.api = api
        _incomingFile = incomingFile
        _shelf = State(initialValue: ShelfModel(api: api))
        _notifications = State(initialValue: NotificationsModel(api: api))
    }

    var body: some View {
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
        .onChange(of: shelf.version) { _, _ in library.noteShelfProgress(shelf.entries) }
        .onChange(of: incomingFile) { _, url in
            if url != nil { selection = .shelf }
        }
        // Widgets: refresh their snapshot whenever the shelf reloads, and on the way out.
        .task(id: shelf.version) { await WidgetSync.update(shelf: shelf, library: library) }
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
}
