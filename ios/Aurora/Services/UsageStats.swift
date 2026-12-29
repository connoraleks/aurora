import CryptoKit
import Foundation
import SwiftUI
import UIKit

/// Anonymous usage stats (TelemetryDeck). Mirrors src/domain/usage-stats.ts: same signal names,
/// same screen names, same detail values, same salt, so the website and the app land in one
/// chart. A website test (src/domain/usage-parity.test.ts) reads this file and fails when the
/// two drift apart. The plan and the questions it answers: `.telemetry/tracking-plan.yaml`.
///
/// What's sent: the signal, details from the fixed lists below, the device's layout, theme,
/// text size, model and iOS version, the app version, and a one-way hash of the account id.
/// Never names, emails, book titles, club names or anything typed. Nothing while signed out.
/// Switched off per account in Settings → Help improve Book Worms (`share_usage_stats`,
/// mirrored on the device under `UsageStats.optOutKey` by `AppearancePrefs.store`).
enum UsageStats {
    /// Set once the TelemetryDeck app exists (same value as TELEMETRYDECK_APP_ID). Empty = off.
    static let appID = "7E263679-739B-4B85-B3D4-3ADC5F8C6D26"
    /// The organization's namespace endpoint (same as TELEMETRYDECK_URL).
    static let endpoint = URL(string: "https://nom.telemetrydeck.com/v2/namespace/com.bookworms/")!
    static let salt = "bookworms-usage-v1"
    /// Holds "off" when the reader opted out (same name as the website's cookie).
    static let optOutKey = "aurora-usage-stats"
    /// Remembers which screens were counted today (same name as the website's localStorage key).
    static let screensSeenKey = "aurora-usage-screens"

    // MARK: Signals and their details (mirrors USAGE_EVENTS and USAGE_PROPERTIES)

    enum Event: String, CaseIterable {
        case screenViewed = "Screen.viewed"
        case onboardingFinished = "Onboarding.finished"
        case bookAdded = "Book.added"
        case progressLogged = "Progress.logged"
        case readerOpened = "Reader.opened"
        case clubJoined = "Club.joined"
        case discussionPosted = "Discussion.posted"
        case friendRequested = "Friend.requested"
        case storeOpened = "Store.opened"
        case searchNoResults = "Search.noResults"
        case errorShown = "Error.shown"
        case feedbackSent = "Feedback.sent"
    }

    /// Every screen name, for the website and the app alike (SCREENS). Add a new one there first.
    static let screens: [String] = [
        "Landing", "Sign in", "Welcome", "Join a club", "Home", "Library", "Find a book", "Search", "Author", "Series", "Book", "Give a book",
        "Discover", "Awards", "Help me pick", "Import", "Stats", "Reading history", "Books in numbers", "Goals", "Clubs", "Club", "Club discussion", "Club meetings",
        "Club vote", "Club polls", "Club settings", "Club wishlists", "Club library", "Club goal", "Club books", "Club members", "Friends", "League", "Lending shelf", "Buddy read", "Review", "Shelf",
        "Messages", "Chat", "People", "Profile", "Trophies", "Customize page", "Make it yours", "Widgets", "Notifications", "Settings", "Send feedback", "Acknowledgements",
        "What's new", "Reports inbox", "Reader", "Story so far", "Book places", "Other",
    ]

    /// Values that come from the database rather than from code are checked against these.
    static let bookStatuses: [String] = ["want_to_read", "reading", "finished", "did_not_finish"]
    static let progressFormats: [String] = ["physical", "ebook", "audiobook"]
    static let storeNames: [String] = [
        "standard_ebooks", "gutenberg", "librivox", "libby", "hoopla", "bookshop", "kobo",
        "ebooks_com", "libro_fm", "kindle", "audible", "apple_books", "other",
    ]

    /// Where a book was added from.
    enum BookVia: String, CaseIterable {
        case search
        case bookPage = "book page"
        case discover
        case club
        case series
        /// A file on the phone tied to a book that wasn't on the list yet.
        case file
        case other
    }

    enum Kind: String, CaseIterable {
        case book
        case comic
    }

    /// What the in-app reader opened. A file to listen to is a kind of its own here, where
    /// a book on the list is only ever a book or a comic.
    enum ReaderKind: String, CaseIterable {
        case book
        case comic
        case audiobook
    }

    /// How the reader said where they are.
    enum ProgressMode: String, CaseIterable {
        case page
        case percent
        case chapter
        case time
        case left
        case finished
    }

    /// Where the reader logged from.
    enum ProgressVia: String, CaseIterable {
        case home
        case bookPage = "book page"
        case club
        case screenshot
        case shortcut
        /// Logged when the reading timer was stopped.
        case timer
        case other
    }

    enum ClubVia: String, CaseIterable {
        case inviteLink = "invite link"
        case inAppInvite = "in-app invite"
        case created
    }

    enum DiscussionKind: String, CaseIterable {
        case comment
        case reply
        /// An emoji on a passage.
        case reaction
    }

    enum SearchKind: String, CaseIterable {
        case book
        case comic
        case people
    }

    // MARK: Sending each signal

    /// A book newly on the reader's list (never a move between lists, never an import).
    static func bookAdded(status: String, via: BookVia, comic: Bool) {
        guard bookStatuses.contains(status) else { return }
        send(.bookAdded, ["Book.status": status, "Book.via": via.rawValue, "Book.kind": (comic ? Kind.comic : Kind.book).rawValue])
    }

    /// Progress the reader logged by hand (the reader saving its own place doesn't count).
    static func progressLogged(format: String, mode: ProgressMode, via: ProgressVia, finished: Bool) {
        guard progressFormats.contains(format) else { return }
        send(.progressLogged, [
            "Progress.format": format, "Progress.mode": mode.rawValue, "Progress.via": via.rawValue,
            "Progress.finished": String(finished),
        ])
    }

    static func readerOpened(_ kind: ReaderKind) {
        send(.readerOpened, ["Reader.kind": kind.rawValue])
    }

    static func clubJoined(_ via: ClubVia) {
        send(.clubJoined, ["Club.via": via.rawValue])
    }

    static func discussionPosted(_ kind: DiscussionKind) {
        send(.discussionPosted, ["Discussion.kind": kind.rawValue])
    }

    static func friendRequested() {
        send(.friendRequested)
    }

    /// A Get a copy link followed. `id` is the link's fixed id, never the address.
    static func storeOpened(_ id: String) {
        send(.storeOpened, ["Store.name": storeNames.contains(id) ? id : "other"])
    }

    /// A search that found nothing. The words are never sent.
    static func searchNoResults(_ kind: SearchKind) {
        send(.searchNoResults, ["Search.kind": kind.rawValue])
    }

    /// An error message shown to the reader, with the screen it was on. The message is never sent.
    static func errorShown() {
        send(.errorShown, ["Screen.name": currentScreen])
    }

    /// The screen on show, by its name in `screens`.
    static var currentScreen: String { lock.withLock { lastScreen } }

    static func onboardingFinished() {
        send(.onboardingFinished)
    }

    static func feedbackSent() {
        send(.feedbackSent)
    }

    /// Counts this screen, the first time today on this device (see `countScreenOnce`).
    static func screen(_ name: String) {
        let screen = screens.contains(name) ? name : "Other"
        refreshDeviceDetails()
        let (who, layout): (String?, String) = lock.withLock {
            lastScreen = screen
            return (clientUser.map { String($0.prefix(12)) }, self.layout)
        }
        CrashReports.onScreen(screen, layout: layout)
        guard let who, !appID.isEmpty, !isOff else { return }
        let defaults = UserDefaults.standard
        let result = countScreenOnce(stored: defaults.string(forKey: screensSeenKey), screen: screen, day: today(), who: who)
        guard result.send else { return }
        defaults.set(result.next, forKey: screensSeenKey)
        send(.screenViewed, ["Screen.name": screen])
    }

    // MARK: Who and whether

    /// Hashed ids (see `hash`) of accounts whose activity isn't a reader's: the App Review demo
    /// account. Mirrors USAGE_EXCLUDED_USERS; listed by hash so the id itself is never written.
    static let excludedUsers: Set<String> = [
        "c91e9fe6633e970cd50fceed29ef0fd8e5f0f795611d23a6283a7ccd26af65a4",
    ]

    /// One per launch, so TelemetryDeck can tell visits apart.
    private static let sessionID = UUID().uuidString
    private static let lock = NSLock()
    nonisolated(unsafe) private static var clientUser: String?
    nonisolated(unsafe) private static var accountMade: Date?
    nonisolated(unsafe) private static var lastScreen = "Other"
    nonisolated(unsafe) private static var layout = UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone"
    nonisolated(unsafe) private static var textSize: String?
    /// Signals that couldn't be sent (no connection), kept for the next send. Never saved to disk.
    nonisolated(unsafe) private static var unsent: [[String: Any]] = []
    private static let unsentLimit = 20

    /// Called on sign-in and sign-out (AuthModel). `createdAt` is only ever sent as a bucket.
    static func setUser(_ userId: UUID?, createdAt: Date? = nil) {
        let hashed = userId.map(hash)
        lock.withLock {
            clientUser = hashed.flatMap { excludedUsers.contains($0) ? nil : $0 }
            accountMade = createdAt
            if userId == nil { unsent = [] }
        }
    }

    static func hash(_ userId: UUID) -> String {
        // Matches the website: sha256("<salt>:<lowercased uuid>").
        let digest = SHA256.hash(data: Data("\(salt):\(userId.uuidString.lowercased())".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Whether stats can be sent at all. Settings shows the switch only then.
    static var isConfigured: Bool { !appID.isEmpty }

    static var isOff: Bool { UserDefaults.standard.string(forKey: optOutKey) == "off" }

    /// Set once this device's own switch (how it worked before the account held it) has been
    /// handed to the account: `AuroraAPI.syncDeviceSettings`.
    static var switchMoved: Bool {
        get { UserDefaults.standard.bool(forKey: "aurora-usage-switch-moved") }
        set { UserDefaults.standard.set(newValue, forKey: "aurora-usage-switch-moved") }
    }

    /// The reader flipped the switch here: obeyed at once, before the account has saved it.
    static func storeOptOut(_ off: Bool) {
        if off {
            UserDefaults.standard.set("off", forKey: optOutKey)
            lock.withLock { unsent = [] }
        } else {
            UserDefaults.standard.removeObject(forKey: optOutKey)
        }
        CrashReports.followSwitch()
    }

    /// Copies the account's switch onto the device (AppearancePrefs.store). Waits until this
    /// device's own earlier choice has been handed over, so that choice is never lost.
    static func mirrorAccountSwitch(on: Bool) {
        guard switchMoved else { return }
        storeOptOut(!on)
    }

    // MARK: Details sent with every signal

    /// How long ago the account was made, as a bucket (ACCOUNT_AGES). The date is never sent.
    static func accountAge(createdAt: Date?, now: Date = Date()) -> String {
        guard let createdAt else { return "older" }
        let days = now.timeIntervalSince(createdAt) / 86_400
        return days < 1 ? "first day" : days < 7 ? "first week" : days < 30 ? "first month" : "older"
    }

    /// "phone", "folded", "unfolded" or "tablet" (LAYOUTS; the website adds "desktop").
    static func layoutName(isPad: Bool, fold: FoldState) -> String {
        if isPad { return "tablet" }
        switch fold {
        case .folded: return "folded"
        case .unfolded: return "unfolded"
        case .unknown: return "phone"
        }
    }

    /// "night", "paper" or "system" (USAGE_THEMES).
    static func themeName(_ stored: String?) -> String {
        guard let stored, ["night", "paper", "system"].contains(stored) else { return "system" }
        return stored
    }

    /// "app store" or "testflight" (CHANNELS; the website sends "web"). TestFlight and
    /// development builds carry a sandbox receipt.
    static let channel: String = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "app store"

    /// The fold and the text size can only be read on the main thread; screens appear there,
    /// so each one refreshes what later signals (sent from anywhere) carry.
    private static func refreshDeviceDetails() {
        guard Thread.isMainThread else { return }
        let (nowLayout, nowSize): (String, String) = MainActor.assumeIsolated {
            (
                layoutName(isPad: UIDevice.current.userInterfaceIdiom == .pad, fold: FoldDetector.current()),
                UIApplication.shared.preferredContentSizeCategory.rawValue.replacingOccurrences(of: "UICTContentSizeCategory", with: "")
            )
        }
        lock.withLock {
            layout = nowLayout
            textSize = nowSize
        }
    }

    /// Everything a signal carries: the shared details, then the signal's own.
    static func details(_ payload: [String: String], layout: String, theme: String, accountAge: String, textSize: String?) -> [String: String] {
        var data: [String: String] = [
            "BookWorms.platform": "ios",
            "BookWorms.channel": channel,
            "BookWorms.layout": layout,
            "BookWorms.theme": theme,
            "BookWorms.accountAge": accountAge,
            "TelemetryDeck.Device.modelName": modelIdentifier,
            "TelemetryDeck.Device.systemVersion": systemVersion,
        ]
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            data["TelemetryDeck.AppInfo.version"] = version
        }
        if let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            data["TelemetryDeck.AppInfo.buildNumber"] = build
        }
        if let textSize {
            data["TelemetryDeck.Accessibility.preferredContentSizeCategory"] = textSize
        }
        data.merge(payload) { _, new in new }
        return data
    }

    private static let systemVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()

    /// "iPhone19,4": the model, not the device's name.
    private static let modelIdentifier: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()

    // MARK: Screens count once a day

    /// Whether to count this screen now: each screen counts once per person per device per day
    /// (the same rule and the same stored shape as the website's countScreenOnce). TelemetryDeck's
    /// free plan stops at 50,000 signals a month; "how many readers reach this screen" needs
    /// only the first opening.
    static func countScreenOnce(stored: String?, screen: String, day: String, who: String) -> (send: Bool, next: String) {
        var seen: [String] = []
        if let data = stored?.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           parsed["d"] as? String == day, parsed["u"] as? String == who,
           let list = parsed["s"] as? [Any] {
            seen = list.compactMap { $0 as? String }
        }
        let already = seen.contains(screen)
        if !already { seen.append(screen) }
        let next = (try? JSONSerialization.data(withJSONObject: ["d": day, "u": who, "s": seen], options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return (!already, next)
    }

    /// The reader's own calendar day, "2026-12-15".
    private static func today() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Sending

    private static func send(_ event: Event, _ payload: [String: String] = [:]) {
        guard !appID.isEmpty, !isOff else { return }
        let state: (user: String, made: Date?, layout: String, textSize: String?, waiting: [[String: Any]])? = lock.withLock {
            guard let clientUser else { return nil }
            let waiting = unsent
            unsent = []
            return (clientUser, accountMade, layout, textSize, waiting)
        }
        guard let state else { return }
        let signal: [String: Any] = [
            "appID": appID,
            "clientUser": state.user,
            "sessionID": sessionID,
            "type": event.rawValue,
            "isTestMode": isTestMode,
            "payload": details(
                payload, layout: state.layout,
                theme: themeName(UserDefaults.standard.string(forKey: AppearancePrefs.themeKey)),
                accountAge: accountAge(createdAt: state.made), textSize: state.textSize
            ),
        ]
        let batch = state.waiting + [signal]
        guard let json = try? JSONSerialization.data(withJSONObject: batch) else { return }
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = json
        // Best-effort. With no connection the batch waits (in memory only) for the next signal;
        // an answer of any kind, even a refusal, ends it.
        URLSession.shared.dataTask(with: request) { _, _, error in
            guard error != nil, !isOff else { return }
            lock.withLock {
                guard clientUser == state.user else { return }
                unsent = Array((batch + unsent).suffix(unsentLimit))
            }
        }.resume()
    }

    private static var isTestMode: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}

/// Counts a search that came up empty: once per visit to the screen, and only after the empty
/// answer has stood for two seconds, so half-typed words don't count (the website's rule).
private struct NoResultsSignal: ViewModifier {
    let kind: UsageStats.SearchKind
    let empty: Bool
    @State private var sent = false

    func body(content: Content) -> some View {
        content.task(id: empty) {
            guard empty, !sent else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            sent = true
            UsageStats.searchNoResults(kind)
        }
    }
}

extension View {
    /// Counts this screen (a name from `UsageStats.screens`, the same list as the website).
    func usageScreen(_ name: String) -> some View {
        onAppear { UsageStats.screen(name) }
    }

    /// Counts a search on this screen that found nothing. The words are never sent.
    func usageNoResults(_ kind: UsageStats.SearchKind, when empty: Bool) -> some View {
        modifier(NoResultsSignal(kind: kind, empty: empty))
    }
}
