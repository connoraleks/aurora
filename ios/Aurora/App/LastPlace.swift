import SwiftUI

/// Reopen where you left off. iOS closes an app in the background when it wants the memory,
/// and the next launch used to start over on Home. Now it comes back on the tab you were on,
/// on the same half of Social, with the pages you had open on each tab (a book, a club, a
/// profile) still open. iOS keeps this with the app's place in the app switcher, so swiping
/// the app away there starts fresh, as for any iPhone app. (The website needs nothing: the
/// address is the place, and the browser brings it back.)
///
/// What comes back:
/// - the tab and the Social half (`@SceneStorage` in MainTabView);
/// - each tab's pushed pages (`.popsToRoot(on:path:)` saves and restores its stack), as long
///   as every page on it was opened with a value that is `Codable`. A stack with one that
///   isn't is not saved, and that tab opens on its first screen.
///
/// What doesn't: sheets, the reader, a search you had typed. A link that opens the app (a
/// notification, a widget, a shortcut on the app's icon) wins over the saved place
/// (`PlaceLinks`).
enum LastPlace {
    /// A tab's pages, with whose they were (`owner(saved:stamp:signedIn:)`): after a sign-out,
    /// or for another account on the same phone, they don't come back.
    private struct Saved: Codable {
        let owner: String
        let path: NavigationPath.CodableRepresentation
    }

    /// The stack to keep, or nil for the tab's first screen or pages that can't be kept.
    static func data(for path: NavigationPath, owner: String?) -> Data? {
        guard let owner, !path.isEmpty, let pages = path.codable else { return nil }
        return try? JSONEncoder().encode(Saved(owner: owner, path: pages))
    }

    /// The stack that was kept, if it was this account's. A page this version of the app no
    /// longer has (after an update) can't be told apart here: the tab's stack drops it when
    /// it shows, and the tab opens on its first screen.
    static func path(from data: Data?, owner: String?) -> NavigationPath? {
        guard let data, let owner, let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.owner == owner else { return nil }
        return NavigationPath(saved.path)
    }

    /// The key a tab's pages are kept under.
    static func pathKey(_ tab: MainTabView.Tab) -> String { "place.path.\(tab.rawValue)" }
    static let tabKey = "place.tab"
    static let socialKey = "place.social"
    static let ownerKey = "place.owner"
    static let stampKey = "place.stamp"

    /// Whose pages are kept and brought back right now: the account signed in, since this
    /// sign-in (`stamp` changes with each one). Nil when the saved place is someone else's or
    /// from before a sign-out, until MainTabView has claimed it.
    static func owner(saved: String, stamp: String, signedIn: String?) -> String? {
        guard let signedIn, !signedIn.isEmpty, saved == signedIn else { return nil }
        return "\(signedIn)#\(stamp)"
    }

    /// Whether a link has the say over what `tab` shows first, instead of the pages it had
    /// open last time: one that has been followed (`PlaceLinks`), or one still waiting.
    @MainActor
    static func openedForSomethingElse(_ links: DeepLinks?, on tab: MainTabView.Tab, places: PlaceLinks = .shared) -> Bool {
        places.wins(on: tab) || links?.pending != nil || QuickActions.shared.pending != nil || PushRegistration.shared.openedPath != nil
    }
}

/// Links against the saved place, for one run of the app. A link wins where it leads:
/// - the app was started by one (a notification, a widget, a shared link, a shortcut on its
///   icon): until it has been followed, no tab brings its pages back. The link arrives after
///   the first screen is drawn, and the pages from last time would show in between.
/// - the tab a link leads to opens the way the link says. "Library" means Library's first
///   screen, not the book that was open there last time.
/// A tab no link has touched still comes back as it was when it's first shown.
@MainActor final class PlaceLinks {
    static let shared = PlaceLinks()

    private(set) var startedByLink = false
    private var led: Set<MainTabView.Tab> = []

    /// A window of the app opens: `byLink`, it was opened to go somewhere in particular.
    func opened(byLink: Bool) {
        startedByLink = byLink
        led = []
    }

    /// A link was followed to `tab`.
    func followed(to tab: MainTabView.Tab) {
        startedByLink = false
        led.insert(tab)
    }

    func wins(on tab: MainTabView.Tab) -> Bool { startedByLink || led.contains(tab) }

    /// A link has led somewhere, or is about to.
    var hasLed: Bool { startedByLink || !led.isEmpty }
}

extension EnvironmentValues {
    /// `LastPlace.owner`, from MainTabView to each tab's stack.
    @Entry var lastPlaceOwner: String?
}

extension AuroraAPI {
    /// Who is signed in, as last known on this phone (no network).
    var placeOwner: String? { client.auth.currentUser?.id.uuidString }
}
