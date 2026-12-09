import SwiftUI

struct MainTabView: View {
    let api: AuroraAPI
    @Binding var incomingFile: URL?
    @State private var shelf: ShelfModel
    @State private var selection: Tab = .home

    enum Tab: Hashable { case home, library, stats }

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
            LibraryView(api: api, incomingFile: $incomingFile)
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(Tab.library)
            StatsView(api: api)
                .tabItem { Label("Stats", systemImage: "flame") }
                .tag(Tab.stats)
        }
        .environment(shelf)
        .onChange(of: incomingFile) { _, url in
            if url != nil { selection = .library }
        }
        .toolbarBackground(.ultraThinMaterial, for: .tabBar)
    }
}
