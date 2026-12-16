import SwiftUI

/// The You tab: your own profile, one tap from anywhere. Its gear menu holds the rest of
/// your account: settings, password, what's new, the website and sign out. Matches the
/// website, where You opens /people/<you> and the profile has the same Account menu.
struct YouView: View {
    let api: AuroraAPI
    @Environment(AuthModel.self) private var auth
    @Environment(ShelfModel.self) private var shelf
    @State private var path = NavigationPath()
    @Environment(\.usesSideColumn) private var usesSideColumn
    @State private var showsSettings = false
    @State private var showsPassword = false
    @State private var confirmSignOut = false

    /// Pages You pushes onto its own stack.
    private enum Route: Hashable { case whatsNew }

    private var email: String? {
        if case .signedIn(_, let email) = auth.state { return email }
        return nil
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let username = shelf.username {
                    PersonView(api: api, username: username, showsEditButton: false, showsShareButton: false)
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
                    .navigationTitle("You")
                }
            }
            .toolbar {
                // The bell and this gear in the same places as on every tab; the page's own
                // buttons (bookcase options, customize) come from PersonView.
                TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                               gear: { accountOptions }) { EmptyToolbarContent() }
            }
            .notificationsDestination(path: $path)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .whatsNew: WhatsNewListView()
                }
            }
            .socialDestinations(api: api)
            .confirmationDialog("Sign out of Book Worms?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await auth.signOut() }
                }
            }
        }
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

    /// The gear menu: everything about your account.
    private var accountOptions: some View {
        Menu {
            if let username = shelf.username {
                // First: it was the page's own share button, before the bell joined the gear.
                ShareLink(item: AppConfig.webURL.appending(path: "people/\(username)")) {
                    Label("Share my profile", systemImage: "square.and.arrow.up")
                }
                .accessibilityLabel("Share my profile")
            }
            if let email {
                // Label and address on lines of their own: run together, a long address
                // wrapped and hyphenated mid-word.
                Button {} label: {
                    Text("Signed in as")
                    Text(email)
                }
                .disabled(true)
            }
            // One entry: Settings opens with your profile (name, photo, bio) at the top.
            Button { showsSettings = true } label: {
                Text("Settings")
                Text("Profile, appearance, privacy")
                Image(systemName: "gearshape")
            }
            Button(auth.hasPassword ? "Change password" : "Set a password", systemImage: "key") { showsPassword = true }
            Button("What's new", systemImage: "sparkles") { path.append(Route.whatsNew) }
            Link(destination: AppConfig.webURL) {
                Label("Open Book Worms on the web", systemImage: "safari")
            }
            Section {
                Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmSignOut = true }
            }
        } label: {
            Image(systemName: "gearshape").foregroundStyle(Theme.ink).toolbarGlyph()
        }
        .accessibilityLabel("Account and settings")
    }
}
