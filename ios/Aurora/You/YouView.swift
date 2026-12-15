import SwiftUI

/// The You tab: your own profile, one tap from anywhere. Its gear menu holds the rest of
/// your account: settings, password, what's new, the website and sign out. Matches the
/// website, where You opens /people/<you> and the profile has the same Account menu.
struct YouView: View {
    let api: AuroraAPI
    @Environment(AuthModel.self) private var auth
    @Environment(ShelfModel.self) private var shelf
    @Environment(DeepLinks.self) private var links
    @State private var path = NavigationPath()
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
                    .navigationTitle("You")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { accountOptions }
            }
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
        .sheet(isPresented: $showsSettings, onDismiss: {
            // A new photo or name shows straight away.
            Task { await shelf.load(force: true) }
        }) {
            SettingsView(api: api)
        }
        .sheet(isPresented: $showsPassword) { SetPasswordView() }
        // A "What's new" button was tapped: get out of the way so the app can go there.
        .onChange(of: links.pending) { _, route in
            if route != nil { showsSettings = false }
        }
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
            Image(systemName: "gearshape").foregroundStyle(Theme.ink)
        }
        .accessibilityLabel("Account and settings")
    }
}
