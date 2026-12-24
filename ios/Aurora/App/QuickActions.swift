import Observation
import UIKit

/// Hold the app's icon on the Home Screen: Log progress, Continue reading, Search and Start
/// timer. The four are listed in Info.plist (`UIApplicationShortcutItems`), so they are there
/// before the app has ever been opened; the first three act on the book you are reading now.
/// (The installed website has the same four: `shortcuts` in src/app/manifest.ts.)
enum QuickAction: String, CaseIterable {
    case logProgress = "com.connoraleks.aurora.log-progress"
    case continueReading = "com.connoraleks.aurora.continue-reading"
    case search = "com.connoraleks.aurora.search"
    case startTimer = "com.connoraleks.aurora.start-timer"

    /// Where the app goes for it.
    var route: DeepLinks.Route {
        switch self {
        case .logProgress: .logProgress
        case .continueReading: .continueReading
        case .search: .findBook
        case .startTimer: .startTimer
        }
    }

    init?(_ item: UIApplicationShortcutItem) {
        self.init(rawValue: item.type)
    }
}

/// The shortcuts Home carries out itself (Search goes to the Search tab).
enum HomeQuickAction {
    static func handles(_ route: DeepLinks.Route) -> Bool {
        switch route {
        case .logProgress, .continueReading, .startTimer: true
        default: false
        }
    }
}

/// The shortcut that was tapped, waiting for the tabs to pick it up (as a tapped notification
/// waits in `PushRegistration.openedPath`).
@MainActor
@Observable
final class QuickActions {
    static let shared = QuickActions()
    var pending: QuickAction?

    /// True if the item was one of ours.
    @discardableResult
    func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard let action = QuickAction(item) else { return false }
        pending = action
        return true
    }
}

/// SwiftUI has no hook for a Home Screen shortcut; the scene's delegate hears about it, both
/// when the shortcut starts the app and when the app was already running. It's also the first
/// to know that the app was opened by a link of any kind (`PlaceLinks`).
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        // Opened to go somewhere (a link, a widget, a notification, a shortcut): that wins over
        // the place the app was left in, and is known here before the first screen is drawn.
        PlaceLinks.shared.opened(byLink: !connectionOptions.urlContexts.isEmpty || !connectionOptions.userActivities.isEmpty
            || connectionOptions.notificationResponse != nil || connectionOptions.shortcutItem != nil)
        if let item = connectionOptions.shortcutItem {
            QuickActions.shared.open(item)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(QuickActions.shared.open(shortcutItem))
    }
}
