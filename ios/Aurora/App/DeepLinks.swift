import Foundation
import Observation

/// Where a link asked to go: `aurora://` from widgets, or a bookworms.live link (universal
/// links: club invites and book pages). `MainTabView`, `HomeView` and `ClubsView` pick it up
/// and clear it once handled.
@MainActor
@Observable
final class DeepLinks {
    enum Route: Equatable {
        case home
        case stats
        /// Your goals (aurora://goals, the Reading goal widget): a page on Home, like stats.
        case goals
        /// In-app only: your reading history, the page behind Stats, on a day (YYYY-MM-DD) or today.
        case history(String?)
        /// An Aurora book id: Home opens it (the reader if the file is on this device).
        case book(UUID)
        /// Switch to Library (Home's getting-started steps, and the Year bookshelf widget's
        /// aurora://library), or to the Social tab on Clubs, Friends or Messages (in-app only).
        case shelf, clubs, friends, messages
        /// In-app only: the You tab (your own profile and account).
        case you
        /// In-app only: Settings, over the tab you're on (a "What's new" button).
        case settings
        /// In-app only: the Make it yours walkthrough, over the tab you're on.
        case makeItYours
        /// League and duels: the app switches to Social's Friends half and pushes the page.
        case league
        /// In-app only: Social's Friends half, scrolled to Friend activity (Home's cheers line,
        /// a cheer notification).
        case cheers
        /// Library → Discover (Home's "Find your next read" card).
        case discover
        /// Library's Import books sheet.
        case importBooks
        /// In-app only: Library's file picker for a book, comic or audiobook.
        case importFile
        /// In-app only: the Search tab, ready to type (Library's + and every "Find a book" button).
        case findBook
        /// In-app only: Library, showing the books that carry one of your tags (a tag tapped
        /// on a book's page).
        case libraryTag(String)
        /// In-app only: Library, with your own Lending shelf open.
        case lendingShelf
        /// A club invite (bookworms.live/join/CODE): Social's Clubs half opens the join sheet with the code.
        case join(String)
        /// A club screen: the app switches to the Social tab and ClubsView pushes it there, so the
        /// tab bar shows where you are.
        case club(ClubRoute)
        /// A chat: Social opens on Messages and pushes it there, so Back leads to the list.
        case chat(ChatRoute)
        /// A notification tapped (push): a website path such as /clubs/<id>/books/<id>.
        /// Home opens the screen it points to.
        case notification(String)
        /// In-app only: the Search tab, searching for this ("" = just open it).
        case search(String)
        /// In-app only: the Search tab, with this author's page open.
        case author(AuthorRoute)
        /// In-app only: the Search tab, with this series' page open.
        case series(SeriesRoute)
        /// Home Screen shortcuts (QuickActions), about the book you're reading now: Home opens
        /// its log form, opens the book, or starts the reading timer on it.
        case logProgress, continueReading, startTimer
    }

    var pending: Route?
    /// The link waiting was tapped in the app: the tab it leads to gets an arrow back to the one
    /// the reader is on. MainTabView reads it and turns it off.
    @ObservationIgnored var leavesWayBack = false

    /// Follows a link tapped in the app to another tab. Links from outside set `pending` alone.
    func go(_ route: Route) {
        leavesWayBack = true
        pending = route
    }

    /// Returns true if the link was one of ours.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let route = Self.route(for: url) else { return false }
        pending = route
        return true
    }

    /// Hosts whose links open in the app (see the applinks entry in Aurora.entitlements and
    /// the website's apple-app-site-association).
    nonisolated static let webHosts: Set<String> = ["bookworms.live", "www.bookworms.live"]

    nonisolated static func route(for url: URL) -> Route? {
        if url.scheme == "https", let host = url.host?.lowercased(), webHosts.contains(host) {
            return webRoute(for: url)
        }
        guard url.scheme == "aurora" else { return nil }
        switch url.host {
        case "home": return .home
        case "stats": return .stats
        case "goals": return .goals
        case "library": return .shelf
        case "book":
            guard let id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:)) else { return nil }
            return .book(id)
        default: return nil
        }
    }

    /// A pasted invite link: bookworms.live/join/CODE, with or without https://.
    nonisolated static func webRoute(forInvite url: URL) -> Route? {
        if url.scheme == nil, let withScheme = URL(string: "https://\(url.absoluteString)") {
            return webRoute(forInvite: withScheme)
        }
        guard url.scheme == "https" || url.scheme == "http",
              let host = url.host?.lowercased(), webHosts.contains(host),
              case .join(let code)? = webRoute(for: url), code.count == 10 else { return nil }
        return .join(code)
    }

    /// bookworms.live/join/CODE, bookworms.live/books/<id>, someone's page
    /// (bookworms.live/people/<username>, the address on a library card), and a club's reading
    /// goal: bookworms.live/goal (the App Store event's link) and bookworms.live/clubs/<id>/goal,
    /// and bookworms.live/audible (how to set up Audible logging, the link people send friends).
    nonisolated static func webRoute(for url: URL) -> Route? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if parts == ["goal"] { return .club(.goals) }
        if parts == ["audible"] { return .notification("/audible") }
        if parts.count == 3, parts[0] == "clubs", parts[2] == "goal", let id = UUID(uuidString: parts[1]) {
            return .club(.goal(id, year: ClubGoal.year(inAddress: url.absoluteString)))
        }
        guard parts.count >= 2 else { return nil }
        switch parts[0] {
        case "join":
            // Same clean-up as InviteCode.normalize: letters and digits, upper case.
            let code = String(parts[1].uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
            return code.isEmpty ? nil : .join(code)
        case "books":
            return UUID(uuidString: parts[1]).map(Route.book)
        case "shelves":
            // A shelf's own page, the address a shared shelf goes out with. The fragment
            // (#replies) rides along, so the page opens where the link pointed.
            guard parts.count == 2, let shelf = UUID(uuidString: parts[1]) else { return nil }
            let place = url.fragment.map { "#\($0)" } ?? ""
            return .notification("/shelves/\(shelf.uuidString.lowercased())\(place)")
        case "people":
            // A username as the website makes them: 3 to 24 of a-z, 0-9 and _.
            let name = parts[1]
            let allowed = name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") }
            return parts.count == 2 && allowed && (3 ... 24).contains(name.count) ? .notification("/people/\(name)") : nil
        default:
            return nil
        }
    }
}
