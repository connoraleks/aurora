import SwiftUI

/// The bell's list, pushed on Library's or Social's own stack, so the bell works from every
/// tab as on the website, whose header has it on every page. Home keeps its own route.
struct NotificationsRoute: Hashable, Codable {}

extension View {
    /// Registers the bell's list on this stack. The stack also needs `.socialDestinations`,
    /// which opens the people, books and club screens a notification points to.
    func notificationsDestination(path: Binding<NavigationPath>, onSocial: Bool = false) -> some View {
        navigationDestination(for: NotificationsRoute.self) { _ in
            TabNotificationsView(path: path, onSocial: onSocial)
        }
    }
}

private struct TabNotificationsView: View {
    @Binding var path: NavigationPath
    let onSocial: Bool
    @Environment(NotificationsModel.self) private var model
    @Environment(DeepLinks.self) private var links
    @Environment(\.openURL) private var openURL

    var body: some View {
        NotificationsView(open: open)
    }

    /// Where a tapped notification goes, as from Home's list. Anything with a page of its own
    /// opens on this stack, over the list, so Back returns to it. Only Social's own lists are
    /// a tab away; coming back to this tab still shows the list.
    private func open(_ n: AppNotification) {
        model.markRead(n)
        switch n.destination {
        case .person(let username): path.append(PersonRoute(username: username))
        case .book(let bookId): path.append(BookRoute(bookId: bookId))
        case .club(let route): path.append(route)
        case .buddyRead(let id): path.append(BuddyReadRoute(id: id))
        case .review(let id): path.append(ReviewRoute(id: id))
        case .shelf(let id, let replies): path.append(ShelfRoute(id: id, replies: replies))
        case .league: path.append(LeagueRoute())
        case .lending: path.append(LendingRoute())
        case .borrow(let copyId): path.append(BorrowRoute(copyId: copyId))
        case .awards: path.append(AwardsRoute())
        case .award(let slug): path.append(AwardRoute(slug: slug))
        case .numbers: path.append(NumbersRoute())
        case .myLending: goToTab(.lendingShelf)
        case .friends: goToTab(.friends)
        case .cheers: goToTab(.cheers)
        case .clubs: goToTab(.clubs)
        case .chat(let id): path.append(ChatRoute.conversation(id))
        case .messages: goToTab(.messages)
        case .list: break
        case .web(let webPath): openURL(AppConfig.webURL.appending(path: webPath))
        case .audibleSetup:
            // Home pushes the setup screen.
            goToTab(.notification("/audible"))
        }
    }

    private func goToTab(_ route: DeepLinks.Route) {
        // On Social itself the list covers what the notification is about.
        if onSocial { path = NavigationPath() }
        links.go(route)
    }
}
