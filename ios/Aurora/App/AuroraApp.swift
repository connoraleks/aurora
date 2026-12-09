import Supabase
import SwiftUI

@main
struct AuroraApp: App {
    @State private var services = AppServices.make()
    @AppStorage(AppearancePrefs.themeKey) private var theme = "system"

    var body: some Scene {
        WindowGroup {
            Group {
                if let services {
                    RootView(api: services.api)
                        .environment(services.auth)
                        .environment(services.library)
                        .environment(services.sessions)
                } else {
                    MissingConfigView()
                }
            }
            .tint(Theme.accent)
            // Settings → Appearance (Night / Paper / Match device), synced with the website.
            .preferredColorScheme(AppearancePrefs.colorScheme(for: theme))
        }
    }
}

/// Long-lived objects shared across the app.
@MainActor
struct AppServices {
    let auth: AuthModel
    let library: LibraryStore
    let sessions: SessionLog
    let api: AuroraAPI

    static func make() -> AppServices? {
        guard let url = AppConfig.supabaseURL, let key = AppConfig.supabaseKey else { return nil }
        let client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: .init(redirectToURL: URL(string: "aurora://auth-callback"), emitLocalSessionAsInitialSession: true)
            )
        )
        return AppServices(auth: AuthModel(client: client), library: LibraryStore(), sessions: SessionLog(), api: AuroraAPI(client: client))
    }
}

struct RootView: View {
    @Environment(AuthModel.self) private var auth
    let api: AuroraAPI
    @State private var incomingFile: URL?

    var body: some View {
        Group {
            switch auth.state {
            case .loading:
                ZStack {
                    Theme.bg.ignoresSafeArea()
                    ProgressView()
                }
            case .signedOut:
                SignInView()
            case .signedIn:
                MainTabView(api: api, incomingFile: $incomingFile)
            }
        }
        .task { await auth.observe() }
        .onOpenURL { url in
            if url.isFileURL {
                // "Open in Aurora" from Files or another app.
                incomingFile = url
            } else if url.scheme == "aurora" {
                // OAuth redirects (Sign in with Apple/Google, once enabled).
                auth.client.auth.handle(url)
            }
        }
    }
}

private struct MissingConfigView: View {
    var body: some View {
        ContentUnavailableView(
            "Aurora isn't configured",
            systemImage: "gearshape",
            description: Text("Copy ios/Config/Secrets.example.xcconfig to Secrets.xcconfig, add the Supabase publishable key, then rebuild.")
        )
    }
}
