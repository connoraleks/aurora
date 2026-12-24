import Supabase
import SwiftUI

@main
struct AuroraApp: App {
    /// Push tokens and notification taps.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var services = AppServices.shared
    @State private var links = DeepLinks()
    @AppStorage(AppearancePrefs.themeKey) private var theme = "system"

    #if DEBUG
    private static let harnessMode = LayoutHarness.mode
    #else
    private static let harnessMode: String? = nil
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                if let mode = Self.harnessMode {
                    #if DEBUG
                    LayoutHarnessView(mode: mode)
                    #endif
                } else if let services {
                    RootView(api: services.api)
                        .environment(services.auth)
                        .environment(services.library)
                        .environment(services.sessions)
                        .environment(links)
                } else {
                    MissingConfigView()
                }
            }
            // Your theme's accent as the tint, and its colors in the environment, redrawn the
            // moment you save a new theme (a tint read here alone didn't follow a change).
            .carriesAppThemeColors()
            // Standard or large icons (IconMetrics), live.
            .iconSizeFromSettings()
            // Tap off a text field and the keyboard goes away, on every screen and sheet.
            .dismissesKeyboardOnTapOutside()
            // iPhone Duo part-way open: book or laptop posture, for screens that use the crease.
            .tracksFoldPosture()
            // Customize your page > Theme (Night / Paper / Match device), synced with the website.
            .preferredColorScheme(AppearancePrefs.colorScheme(for: theme))
            // Open sheets follow too (see applyToWindows).
            .onChange(of: theme, initial: true) { _, new in AppearancePrefs.applyToWindows(theme: new) }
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

    /// One set for the whole process: the app's screens and Shortcuts actions run in the
    /// background (LogAudibleScreenshotIntent) share one Supabase client, so they never refresh
    /// the same sign-in twice.
    static let shared = make()

    private static func make() -> AppServices? {
        guard let url = AppConfig.supabaseURL, let key = AppConfig.supabaseKey else { return nil }
        let client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: .init(redirectToURL: URL(string: "aurora://auth-callback"), emitLocalSessionAsInitialSession: true)
            )
        )
        let api = AuroraAPI(client: client)
        // Widget + buttons save with this client's access token (see WidgetActions).
        WidgetSync.connect(api: api)
        // Big covers ask the website for full-size art (see LargeCoverArt).
        Task { await LargeCoverArt.shared.connect { url in await api.largeCoverURL(for: url) } }
        let library = LibraryStore()
        let sessions = SessionLog()
        // One audiobook player for the app: it keeps playing behind every screen.
        AudiobookPlayer.shared.connect(library: library, sessions: sessions, api: api)
        return AppServices(auth: AuthModel(client: client), library: library, sessions: sessions, api: api)
    }
}

/// What shows while the app finds out who is signed in: the launch screen's own color
/// (`LaunchBackground`, named by `UILaunchScreen` in Info.plist; iOS draws that before any of
/// our code runs, so it can't follow Night or Paper). Holding the same color here makes
/// opening the app one fade into the first real screen, whatever its theme. The spinner only
/// joins after most of a second, for the rare slow start; on a normal one it never shows.
struct LaunchHold: View {
    @State private var slow = false

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            // The color is dark in both appearances, so the spinner is always the light one.
            ProgressView().environment(\.colorScheme, .dark).opacity(slow ? 1 : 0)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeIn(duration: 0.2)) { slow = true }
        }
    }
}

struct RootView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(DeepLinks.self) private var links
    let api: AuroraAPI
    @State private var incomingFile: URL?

    /// Which of the three screens is up, for the fade between them.
    private var phase: Int {
        switch auth.state {
        case .loading: 0
        case .signedOut: 1
        case .signedIn: 2
        }
    }

    var body: some View {
        Group {
            switch auth.state {
            case .loading:
                LaunchHold().transition(.opacity)
            case .signedOut:
                SignInView(api: api).transition(.opacity)
            case .signedIn(let userId, _):
                SignedInRoot(api: api, userId: userId, incomingFile: $incomingFile)
                    .id(userId)
                    .transition(.opacity)
            }
        }
        // The app fades in over its own background instead of cutting from a spinner.
        .animation(.easeOut(duration: 0.25), value: phase)
        .task { await auth.observe() }
        .sheet(isPresented: Binding(get: { auth.offersPasswordSetup }, set: { auth.offersPasswordSetup = $0 })) {
            SetPasswordView(isOffer: true)
        }
        .onOpenURL { url in
            if url.isFileURL {
                // "Open in Aurora" from Files or another app.
                incomingFile = url
            } else if url.scheme == "https" {
                // Universal links (club invites, book pages). Anything else opens in Safari.
                if !links.handle(url) { UIApplication.shared.open(url) }
            } else if url.scheme == "aurora" {
                // Widgets link to aurora://book/<id>, aurora://stats, aurora://library and aurora://home.
                if links.handle(url) { return }
                // Sign in with Google returns here (the web sheet usually catches it first).
                auth.client.auth.handle(url)
            }
        }
    }
}

/// Sends readers who haven't picked a name and username yet (accounts made in the app)
/// to "Make it yours" before the tabs. Once done it's remembered on this device, so later
/// launches go straight to Home, even offline.
private struct SignedInRoot: View {
    let api: AuroraAPI
    let userId: UUID
    @Binding var incomingFile: URL?
    @State private var needsWelcome: Bool?
    @Environment(\.scenePhase) private var scenePhase

    private var doneKey: String { "onboarded.\(userId.uuidString)" }

    var body: some View {
        Group {
            switch needsWelcome {
            case false?:
                MainTabView(api: api, incomingFile: $incomingFile).transition(.opacity)
            case true?:
                WelcomeView(api: api) {
                    UserDefaults.standard.set(true, forKey: doneKey)
                    needsWelcome = false
                }
                .transition(.opacity)
            case nil:
                LaunchHold().transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: needsWelcome)
        // Highlights, notes, bookmarks and saved words follow this reader's account: in step on
        // sign-in, whenever the app comes forward, and before it goes away.
        .task(id: userId) {
            if let library = AppServices.shared?.library {
                AnnotationSync.shared.connect(api: api, userId: userId, library: library)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { Task { await AnnotationSync.shared.sync() } }
        }
        .onDisappear { AnnotationSync.shared.disconnect(userId: userId) }
        .task(id: userId) {
            // Your theme across the app: this device's copy at once, then the saved one.
            AppThemeStore.shared.restore(userId: userId)
            if let saved = try? await api.myAppTheme() {
                AppThemeStore.shared.update(theme: saved.theme, appWide: saved.appWide)
            }
        }
        .task {
            if UserDefaults.standard.bool(forKey: doneKey) {
                needsWelcome = false
                return
            }
            do {
                let done = try await api.isOnboarded()
                if done { UserDefaults.standard.set(true, forKey: doneKey) }
                needsWelcome = !done
            } catch {
                // Can't tell (offline): don't hold the app hostage; ask next launch.
                needsWelcome = false
            }
        }
    }
}

private struct MissingConfigView: View {
    var body: some View {
        ContentUnavailableView(
            "Book Worms isn't configured",
            systemImage: "gearshape",
            description: Text("Copy ios/Config/Secrets.example.xcconfig to Secrets.xcconfig, add the Supabase publishable key, then rebuild.")
        )
    }
}
