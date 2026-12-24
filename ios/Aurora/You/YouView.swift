import SwiftUI

/// The You tab: your own profile, one tap from anywhere. Its gear opens Settings, as on
/// every other tab (Connor 2026-12-16); password, what's new, the website and sign out
/// all live there. Matches the website, where You opens /people/<you>.
struct YouView: View {
    let api: AuroraAPI
    @Environment(AuthModel.self) private var auth
    @Environment(ShelfModel.self) private var shelf
    @State private var path = NavigationPath()
    @Environment(\.usesSideColumn) private var usesSideColumn
    @State private var showsSettings = false
    @State private var showsPassword = false
    @State private var confirmSignOut = false

    private var email: String? {
        if case .signedIn(_, let email) = auth.state { return email }
        return nil
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let username = shelf.username {
                    PersonView(api: api, username: username, showsEditButton: false)
                        // A new username (saved in Settings) loads the page afresh.
                        .id(username)
                } else {
                    // Profile not loaded yet (or no connection): the account actions alone.
                    List {
                        Section { Text(email ?? "Your account").foregroundStyle(Theme.inkMuted) }
                        Section {
                            Button { showsSettings = true } label: {
                                Label("Settings", systemImage: "gearshape").foregroundStyle(Theme.ink)
                            }
                            Button { showsPassword = true } label: {
                                Label(auth.hasPassword ? "Change password" : "Set a password", systemImage: "key").foregroundStyle(Theme.ink)
                            }
                            Button(role: .destructive) { confirmSignOut = true } label: {
                                Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        }
                    }
                    .themedForm()
                    .navigationTitle("You")
                }
            }
            .toolbar {
                // The bell and this gear in the same places as on every tab, and nothing else:
                // Customize, sharing and the bookcase's view options are on the page itself.
                TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                               settings: { showsSettings = true })
            }
            .notificationsDestination(path: $path)
            .socialDestinations(api: api)
            .confirmationDialog("Sign out of Book Worms?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await auth.signOut() }
                }
            }
        }
        // Holding a book's cover anywhere under this tab opens its menu (BookMenu.swift).
        .bookActions(api: api)
        .popsToRoot(on: .you, path: $path)
        // Same sheet as the gear on Home, Library and Social.
        .settingsSheet(isPresented: $showsSettings, api: api)
        .sheet(isPresented: $showsPassword) { SetPasswordView() }
        // Your profile, fetched ahead once your books are in, so the tab opens without a spinner.
        .task(id: shelf.settledVersion) {
            guard let username = shelf.username, shelf.settledVersion > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            PersonPageCache.prefetch(username, api: api)
        }
    }
}
