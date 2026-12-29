import SwiftUI

/// "There's a newer Book Worms": a card on Home and a row in Settings when the App Store has a
/// newer version than this phone runs, or (for testers) TestFlight has a newer build. The newest
/// versions come from bookworms.live/api/v1/app-version, which knows exactly what the club's
/// Discord updates announced (src/domain/app-update.ts), so the card appears as the post goes out
/// and never for a build testers can't install yet. Builds from Xcode never show it.
enum AppUpdate: Equatable {
    case appStore(version: String)
    case testFlight(build: Int)

    /// What this copy of the app is.
    struct Installed: Equatable {
        var version: String
        var build: Int
        var testFlight: Bool
    }

    /// What the website says is newest.
    struct Latest: Decodable, Equatable {
        var version: String?
        /// The oldest version that still works (OLDEST_IOS_VERSION on the website).
        var oldest: String?
        var testflightBuild: Int?
        var appStoreUrl: URL
        var testflightUrl: URL
    }

    /// A TestFlight copy hears about newer TestFlight builds first, then about a newer App Store
    /// version (someone who stopped testing still runs their TestFlight copy). An App Store copy
    /// hears only about the App Store.
    static func available(latest: Latest, installed: Installed) -> AppUpdate? {
        if installed.testFlight, let build = latest.testflightBuild, build > installed.build {
            return .testFlight(build: build)
        }
        if let version = latest.version, compare(version, installed.version) > 0 {
            return .appStore(version: version)
        }
        return nil
    }

    /// This copy no longer works with the database. Without anything newer to get, there is no
    /// use in asking.
    static func isNeeded(latest: Latest, installed: Installed) -> Bool {
        guard let oldest = latest.oldest else { return false }
        return compare(oldest, installed.version) > 0 && available(latest: latest, installed: installed) != nil
    }

    /// "1.10.0" vs "1.9": positive when `a` is newer; missing parts count as 0 (same as
    /// compareVersions on the website).
    static func compare(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0 ..< max(x.count, y.count) {
            let diff = (i < x.count ? x[i] : 0) - (i < y.count ? y[i] : 0)
            if diff != 0 { return diff }
        }
        return 0
    }

    /// Remembers which update the Home card was closed for, so the next one shows again.
    var dismissKey: String {
        switch self {
        case .appStore(let version): "app-store-\(version)"
        case .testFlight(let build): "testflight-\(build)"
        }
    }

    var title: String {
        switch self {
        case .appStore(let version): "Book Worms \(version) is out"
        case .testFlight: "A new test build is ready"
        }
    }

    /// Shorter, for the Settings row beside its button.
    var rowTitle: String {
        switch self {
        case .appStore(let version): "Book Worms \(version) is out"
        case .testFlight(let build): "Test build \(build) is ready"
        }
    }

    var detail: String {
        switch self {
        case .appStore: "Update to get the newest features and fixes."
        case .testFlight(let build): "Build \(build) is waiting for you in TestFlight."
        }
    }

    var buttonTitle: String {
        switch self {
        case .appStore: "Update"
        case .testFlight: "Open TestFlight"
        }
    }

    static var installed: Installed? {
        let info = Bundle.main.infoDictionary
        // Release builds carry the time their code was taken from main (release-testflight.sh);
        // a build from Xcode doesn't, and it's newer than anything published anyway.
        guard let stamp = info?["AuroraSourceDate"] as? String, TimeInterval(stamp) != nil,
              let version = info?["CFBundleShortVersionString"] as? String,
              let build = (info?["CFBundleVersion"] as? String).flatMap({ Int($0) })
        else { return nil }
        return Installed(version: version, build: build, testFlight: UsageStats.channel == "testflight")
    }
}

/// Asks the website what's newest when the app opens or comes back, at most every 30 minutes.
@MainActor
@Observable
final class AppUpdateCheck {
    static let shared = AppUpdateCheck()

    private(set) var update: AppUpdate?
    private(set) var latest: AppUpdate.Latest?
    /// This copy is too old to work right: the app asks over everything (`asksForNeededUpdate`).
    /// "Not now" clears it until the next look.
    var isNeeded = false
    private var checkedAt: Date?

    func refresh() async {
        #if DEBUG
        // `-showcaseUpdate appstore|testflight|needed`: the card and row, or the page for a copy
        // that is too old, with a made-up update, for screenshots (Xcode builds never see a real one).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-showcaseUpdate"), i + 1 < args.count {
            update = args[i + 1] == "testflight" ? .testFlight(build: 16) : .appStore(version: "1.2.0")
            isNeeded = args[i + 1] == "needed"
            return
        }
        #endif
        guard let installed = AppUpdate.installed else { return }
        if let checkedAt, Date().timeIntervalSince(checkedAt) < 30 * 60 { return }
        checkedAt = Date()
        struct Response: Decodable { let ios: AppUpdate.Latest }
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/app-version"))
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(Response.self, from: data)
        else {
            checkedAt = nil
            return
        }
        latest = body.ios
        update = AppUpdate.available(latest: body.ios, installed: installed)
        isNeeded = AppUpdate.isNeeded(latest: body.ios, installed: installed)
    }

    /// The App Store page, or Book Worms in the TestFlight app.
    func url(for update: AppUpdate) -> URL {
        switch update {
        case .appStore: latest?.appStoreUrl ?? AppConfig.appStoreURL
        case .testFlight: latest?.testflightUrl ?? AppConfig.appStoreURL
        }
    }
}

/// Opens the update, falling back to the App Store page when TestFlight isn't installed.
@MainActor
private struct OpenUpdate {
    let openURL: OpenURLAction

    func callAsFunction(_ update: AppUpdate) {
        let check = AppUpdateCheck.shared
        let fallback = check.latest?.appStoreUrl ?? AppConfig.appStoreURL
        openURL(check.url(for: update)) { opened in
            if !opened { openURL(fallback) }
        }
    }
}

/// Home's card. "Not now" hides it until the next version.
struct UpdateAvailableCard: View {
    /// One line (what's out, the button, a close): Home shows this above the book, where the
    /// full card would push Continue reading off the first screen.
    var compact = false
    @AppStorage("appUpdate.dismissed") private var dismissed = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    private var check = AppUpdateCheck.shared

    init(compact: Bool = false) { self.compact = compact }

    var body: some View {
        if compact, let update = check.update, update.dismissKey != dismissed {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text(update.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button(update.buttonTitle) { OpenUpdate(openURL: openURL)(update) }
                    .buttonStyle(.smallPill)
                    .fixedSize()
                CardCloseButton(label: "Not now") { dismissed = update.dismissKey }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(padding: 12)
            .accessibilityElement(children: .contain)
        } else if let update = check.update, update.dismissKey != dismissed {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(update.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        Text(update.detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))) {
                        Button(update.buttonTitle) { OpenUpdate(openURL: openURL)(update) }
                            .buttonStyle(.smallPill)
                        Button("Not now") { dismissed = update.dismissKey }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.inkMuted)
                            .frame(minHeight: 44)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(padding: 16)
            .accessibilityElement(children: .contain)
        }
    }
}

extension View {
    /// Over all of the app when this copy is too old to work right with the database.
    func asksForNeededUpdate() -> some View {
        // VoiceOver found Home's buttons through the page.
        accessibilityHidden(AppUpdateCheck.shared.isNeeded).overlay {
            if AppUpdateCheck.shared.isNeeded, let update = AppUpdateCheck.shared.update {
                NeededUpdateView(update: update).transition(.opacity)
            }
        }
        .settles(on: AppUpdateCheck.shared.isNeeded)
    }
}

/// It can be left: books on this phone still open, whatever the database has become.
private struct NeededUpdateView: View {
    let update: AppUpdate
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    VStack(spacing: 10) {
                        Text("Time to update Book Worms")
                            .font(Theme.display(28))
                            .foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("This version is too old, so some things in it no longer work. Your books and your progress are safe.")
                            .foregroundStyle(Theme.inkMuted)
                    }
                    .multilineTextAlignment(.center)
                    // Else the title is cut to one line on the folded Duo.
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        Button(update.buttonTitle) { OpenUpdate(openURL: openURL)(update) }
                            .buttonStyle(.pillWide)
                            .accessibilityIdentifier("needed-update")
                        Button("Not now") { AppUpdateCheck.shared.isNeeded = false }
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.inkMuted)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("needed-update-later")
                    }
                }
                .frame(maxWidth: 420)
                .padding(24)
                .frame(maxWidth: .infinity)
                // In the middle, and scrolling when large text needs more room.
                .frame(minHeight: screen.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .ambientBackground()
    }
}

/// Settings > About: stays while an update is waiting, even after the Home card was closed.
struct UpdateAvailableRow: View {
    @Environment(\.openURL) private var openURL
    private var check = AppUpdateCheck.shared

    var body: some View {
        if let update = check.update {
            Button {
                OpenUpdate(openURL: openURL)(update)
            } label: {
                HStack {
                    Label {
                        Text(update.rowTitle).foregroundStyle(Theme.ink)
                    } icon: {
                        Image(systemName: "arrow.down.app.fill").foregroundStyle(Theme.accent)
                    }
                    Spacer()
                    Text(update.buttonTitle)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }
}
