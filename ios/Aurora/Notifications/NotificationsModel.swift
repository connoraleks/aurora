import SwiftUI
import UIKit
import UserNotifications

/// The reader's notifications and unread counts, shared by Home ("New for you"), the list,
/// the tab badges and the app icon badge. Refreshes when the app comes forward and when a
/// push arrives.
@MainActor
@Observable
final class NotificationsModel {
    let api: AuroraAPI
    private(set) var items: [AppNotification] = []
    /// The unread counts, nil until they first arrive: their arriving is not news.
    private(set) var known: NotificationBadges?
    private(set) var filterProfanity = true
    private(set) var loaded = false
    @ObservationIgnored private let loads = SoloLoad()
    @ObservationIgnored private var lastLoaded: Date?

    init(api: AuroraAPI) {
        self.api = api
    }

    var badges: NotificationBadges { known ?? NotificationBadges() }
    var unreadItems: [AppNotification] { items.filter(\.unread) }

    func refresh() async { await loads.run { await self.fetch() } }

    /// As the app opens or comes to the front.
    func refreshIfStale() async { await loads.runIfStale(since: { lastLoaded }) { await self.fetch() } }

    private func fetch() async {
        async let list = api.notifications()
        async let counts = api.notificationBadges()
        let found = (try? await list, try? await counts)
        if let list = found.0 { items = list }
        if let counts = found.1 { apply(counts) }
        if found.0 != nil, found.1 != nil { lastLoaded = .now }
        loaded = true
    }

    func loadProfanitySetting() async {
        if let profile = try? await api.editableProfile() { filterProfanity = profile.filterProfanity }
    }

    func markRead(_ notification: AppNotification) {
        guard notification.unread else { return }
        markLocally { $0.id == notification.id }
        Task {
            try? await api.markNotificationsRead([notification.id])
            await refreshBadges()
        }
    }

    func markAllRead() {
        markLocally { _ in true }
        Task {
            try? await api.markNotificationsRead()
            await refreshBadges()
        }
    }

    /// Clearing the cheers on Home marks the cheer notifications read on the server; match it here.
    func cheersCleared() {
        markLocally { $0.kind == "cheer" }
        Task { await refreshBadges() }
    }

    /// Opening a discussion, a club or the friend list marks what's about it read.
    func seen(club: UUID? = nil, clubBook: UUID? = nil, friends: Bool = false) {
        markLocally { n in
            if let clubBook { return ["reply", "discussion"].contains(n.kind) && n.data.clubBookId == clubBook }
            if let club { return n.clubId == club && !["reply", "discussion"].contains(n.kind) }
            return friends && (["friend_request", "friend_accepted"].contains(n.kind) || n.kind.hasPrefix("duel_"))
        }
        Task {
            try? await api.markNotificationsSeen(club: club, clubBook: clubBook, friends: friends)
            await refreshBadges()
        }
    }

    func refreshBadges() async {
        if let counts = try? await api.notificationBadges() { apply(counts) }
    }

    private func markLocally(_ matches: (AppNotification) -> Bool) {
        let now = Timestamp.string(Date())
        items = items.map { n in
            guard n.unread, matches(n) else { return n }
            return AppNotification(id: n.id, kind: n.kind, clubId: n.clubId, subjectId: n.subjectId, data: n.data, createdAt: n.createdAt, updatedAt: n.updatedAt, readAt: now)
        }
    }

    private func apply(_ counts: NotificationBadges) {
        known = counts
        UNUserNotificationCenter.current().setBadgeCount(counts.unread)
    }
}

/// Asking for permission, and sending this phone's push token to the server.
@MainActor
@Observable
final class PushRegistration {
    static let shared = PushRegistration()

    private(set) var status: UNAuthorizationStatus = .notDetermined
    /// iOS has said what `status` is. Until then nobody is asked: they may have answered long ago.
    private var knowsStatus = false
    /// What the app's own card has been told so far, wherever it was (PushAsk).
    private var ask = PushAsk.saved() {
        didSet { if ask != oldValue { ask.save() } }
    }
    private var api: AuroraAPI?
    private var token: String?
    /// Taps on a notification, as a website path (`href` in the payload).
    var openedPath: String?
    /// Fires when a push arrives while the app is open.
    private(set) var received = 0

    private static let tokenKey = "aurora.push.token"

    func attach(api: AuroraAPI) async {
        self.api = api
        await refreshStatus()
        if status == .authorized || status == .provisional || status == .ephemeral {
            UIApplication.shared.registerForRemoteNotifications()
        }
        try? await api.saveTimeZone(TimeZone.current.identifier)
    }

    func refreshStatus() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        knowsStatus = true
    }

    // MARK: The app's own card, before the system prompt

    /// Whether the card belongs here now. Never once iOS has an answer, yes or no.
    func asks(at place: PushAsk.Place) -> Bool { knowsStatus && status == .notDetermined && ask.shows(at: place) }
    var asksForTheLastTime: Bool { ask.isLast }
    func seen(at place: PushAsk.Place) { ask.seen(at: place) }
    func notNow() { ask.notNow() }

    #if DEBUG
    func start(with sample: PushAsk) { ask = sample }
    #endif

    /// Shows the system prompt (once; afterwards Settings decides).
    func request() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        await refreshStatus()
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    func didRegister(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        UserDefaults.standard.set(hex, forKey: Self.tokenKey)
        guard let api else { return }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        let appVersion = "\(version ?? "?") (\(build ?? "?"))"
        Task { try? await api.registerPushDevice(token: hex, environment: environment, appVersion: appVersion) }
    }

    /// On sign-out, stop pushes for the old account on this phone.
    func signOut() async {
        guard let api, let token = token ?? UserDefaults.standard.string(forKey: Self.tokenKey) else { return }
        try? await api.unregisterPushDevice(token: token)
    }

    func noteReceived() { received += 1 }
}

/// Receives the push token, notification taps and Home Screen shortcuts (SwiftUI has no hook
/// for any of them).
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // A Done button above every number pad.
        NumberPadDone.install()
        return true
    }

    /// The scene keeps SwiftUI's own setup; the delegate class is added to hear a Home Screen
    /// shortcut (see QuickActions).
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }

    /// Books from a home server that finished downloading while the app wasn't running.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == PlaceNetwork.downloadsName else { return completionHandler() }
        PlaceNetwork.shared.wake(completionHandler)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushRegistration.shared.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("push registration failed:", error.localizedDescription)
    }

    /// In the foreground: show the banner too, and refresh the list.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { PushRegistration.shared.noteReceived() }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        // A button on the Audible screenshot's notification: done in the background, nothing opens.
        if response.actionIdentifier != UNNotificationDefaultActionIdentifier {
            guard let note = (info[AudibleNote.key] as? String).flatMap(AudibleNote.init(stored:)) else { return }
            await AudibleScreenshotLogger.answer(response.actionIdentifier, to: note)
            return
        }
        let href = info["href"] as? String
        await MainActor.run {
            PushRegistration.shared.openedPath = href ?? "/notifications"
            PushRegistration.shared.noteReceived()
        }
    }
}
