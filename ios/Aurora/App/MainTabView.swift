import SwiftUI

struct MainTabView: View {
    let api: AuroraAPI
    @Binding var incomingFile: URL?
    @State private var shelf: ShelfModel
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
                .tag(Tab.clubs)
            FriendsView(api: api)
                .tabItem { Label("Friends", systemImage: "person.2") }
                .tag(Tab.friends)
        }
        .environment(shelf)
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
            case .join:
                // ClubsView opens the join sheet and clears the link.
                selection = .clubs
            case .book:
                // HomeView opens the book and clears the link.
                selection = .home
            case nil:
                break
            }
        }
        .toolbarBackground(.ultraThinMaterial, for: .tabBar)
    }
}
