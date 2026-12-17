import SwiftUI

/// The bell's list, pushed on Library's or Social's own stack, so the bell works from every
/// tab as on the website, whose header has it on every page. Home keeps its own route.
struct NotificationsRoute: Hashable {}

extension View {
    /// Registers the bell's list on this stack. The stack also needs `.socialDestinations`,
    /// which opens the people and books a notification points to.
    func notificationsDestination(path: Binding<NavigationPath>) -> some View {
        navigationDestination(for: NotificationsRoute.self) { _ in
            TabNotificationsView(path: path)
        }
    }
}

private struct TabNotificationsView: View {
    @Binding var path: NavigationPath
    @Environment(NotificationsModel.self) private var model
    @Environment(DeepLinks.self) private var links
    @Environment(\.openURL) private var openURL

    var body: some View {
        NotificationsView(open: open)
    }

    /// Where a tapped notification goes, as from Home's list: people and books open on this
    /// stack; club screens, Friends, Clubs and the league open under the Social tab.
    private func open(_ n: AppNotification) {
        model.markRead(n)
        switch n.destination {
        case .person(let username): path.append(PersonRoute(username: username))
        case .book(let bookId): path.append(BookRoute(bookId: bookId))
        case .club(let route):
            path = NavigationPath()
            links.pending = .club(route)
        case .friends:
            path = NavigationPath()
            links.pending = .friends
        case .cheers:
            path = NavigationPath()
            links.pending = .cheers
        case .league:
            path = NavigationPath()
            links.pending = .league
        case .clubs:
            path = NavigationPath()
            links.pending = .clubs
        case .list: break
        case .web(let webPath): openURL(AppConfig.webURL.appending(path: webPath))
        case .audibleSetup:
            // Home pushes the setup screen.
            path = NavigationPath()
            links.pending = .notification("/audible")
        }
    }
}
