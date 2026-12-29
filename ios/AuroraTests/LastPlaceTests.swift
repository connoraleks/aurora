import SwiftUI
import XCTest
@testable import Aurora

/// Reopening where you left off: what is kept of a tab's open pages, and for whom.
@MainActor
final class LastPlaceTests: XCTestCase {
    private let me = "6F2C1F0E-0000-4000-8000-000000000001"
    private let someoneElse = "6F2C1F0E-0000-4000-8000-000000000002"
    private let bookId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let clubId = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let otherId = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!

    /// What a stack holds, as it is written down: each page's kind and contents. A stack that
    /// was read back keeps its pages as text until a screen shows them, so it never equals the
    /// original directly, and a page's fields are written in a different order each time.
    private func written(_ path: NavigationPath?) -> [NSObject]? {
        guard let pages = path?.codable, let data = try? JSONEncoder().encode(pages),
              let texts = try? JSONDecoder().decode([String].self, from: data) else { return nil }
        return texts.map { text in
            (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) as? NSObject ?? text as NSString
        }
    }

    /// The page itself survives being written and read, which `written` alone doesn't show.
    private func readsBack<Page: Hashable & Codable>(_ page: Page) -> Bool {
        (try? JSONDecoder().decode(Page.self, from: JSONEncoder().encode(page))) == page
    }

    func testOpenPagesComeBack() throws {
        let path = NavigationPath([ClubRoute.club(clubId), ClubRoute.discussion(clubId: clubId, clubBookId: otherId)])
        let data = try XCTUnwrap(LastPlace.data(for: path, owner: me))
        XCTAssertEqual(written(LastPlace.path(from: data, owner: me)), written(path))
    }

    func testPagesOfDifferentKindsComeBackInOrder() throws {
        var path = NavigationPath()
        path.append(PersonRoute(username: "wren"))
        path.append(BookRoute(bookId: bookId))
        path.append(AuthorRoute(name: "Ursula K. Le Guin"))
        let data = try XCTUnwrap(LastPlace.data(for: path, owner: me))
        let back = try XCTUnwrap(LastPlace.path(from: data, owner: me))
        XCTAssertEqual(back.count, 3)
        XCTAssertEqual(written(back), written(path))
    }

    /// Every kind of page a tab's stack can hold. One that stops being Codable would quietly
    /// stop that tab from reopening where it was.
    func testEveryKindOfPageCanBeKept() {
        let pages: [any (Hashable & Codable)] = [
            BookRoute(bookId: bookId),
            PersonRoute(username: "wren"),
            PersonRoute(username: "wren", section: .achievements),
            PersonRoute(username: "wren", section: .guestbook),
            ProfileStackRoute(username: "wren", stack: .series("earthsea")),
            ProfileStackRoute(username: "wren", stack: .own(otherId), kind: .comics, layout: .list),
            ProfileStackRoute(username: "wren", stack: nil, layout: .list),
            AuthorRoute(name: "Ursula K. Le Guin", openLibraryKey: "OL31353A"),
            SeriesRoute(name: "Earthsea", author: "Ursula K. Le Guin"),
            GenreRoute(slug: "fantasy"),
            AwardsRoute(), AwardRoute(slug: "pulitzer", name: "Pulitzer Prize", category: "history", decade: 1990),
            MoreLikeRef(bookId: bookId, title: "A Wizard of Earthsea", authors: ["Ursula K. Le Guin"]),
            BuddyReadRoute(id: otherId),
            ReviewRoute(id: otherId), ReviewRoute(id: otherId, shown: true),
            ShelfRoute(id: otherId), ShelfRoute(id: otherId, replies: true),
            LeagueRoute(),
            LeagueRoute(lastWeek: true),
            StackRoute(id: otherId),
            SeriesStackRoute(key: "earthsea"),
            PhoneBooksRoute(),
            NotificationsRoute(),
            LendingRoute(), BorrowRoute(copyId: otherId),
            ReadingRoute.stats, ReadingRoute.goals,
            HistoryRoute(), HistoryRoute(day: "2026-12-21"),
            NumbersRoute(), NumbersRoute(reader: NumbersRoute.Reader(id: otherId, firstName: "Wren"), scope: "2025"),
            NumbersBooksRoute(numbers: NumbersRoute(scope: "all"), chart: .all),
            NumbersBooksRoute(numbers: NumbersRoute(reader: NumbersRoute.Reader(id: otherId, firstName: "Wren")), chart: .genre, key: "fantasy"),
            TrophiesRoute(), TrophiesRoute(reader: TrophiesRoute.Reader(id: otherId, firstName: "Wren"), opensOn: "kingmaker"),
            HomeRoute.notifications, HomeRoute.audibleSetup,
            SearchPlace.whatsNew, SearchPlace.audible,
            ClubRoute.club(clubId), ClubRoute.invite(clubId),
            ClubRoute.discussion(clubId: clubId, clubBookId: otherId),
            ClubRoute.meetings(clubId), ClubRoute.meeting(clubId: clubId, meetingId: otherId),
            ClubRoute.vote(clubId), ClubRoute.polls(clubId), ClubRoute.wishlists(clubId), ClubRoute.library(clubId),
            ClubRoute.reports(clubId), ClubRoute.books(clubId), ClubRoute.people(clubId),
            ClubRoute.goal(clubId), ClubRoute.goal(clubId, year: 2026), ClubRoute.goals,
        ]
        for page in pages {
            var path = NavigationPath()
            path.append(page)
            guard let data = LastPlace.data(for: path, owner: me) else {
                XCTFail("\(page) can't be kept")
                continue
            }
            XCTAssertEqual(written(LastPlace.path(from: data, owner: me)), written(path), "\(page) came back different")
            XCTAssertTrue(readsBack(page), "\(page) can't be read back")
        }
    }

    func testATabOnItsFirstScreenKeepsNothing() {
        XCTAssertNil(LastPlace.data(for: NavigationPath(), owner: me))
    }

    func testAPageThatCantBeWrittenDownKeepsNothing() {
        struct Passing: Hashable {}
        var path = NavigationPath([BookRoute(bookId: bookId)])
        path.append(Passing())
        XCTAssertNil(LastPlace.data(for: path, owner: me))
    }

    func testAnotherAccountStartsFresh() throws {
        let data = try XCTUnwrap(LastPlace.data(for: NavigationPath([BookRoute(bookId: bookId)]), owner: me))
        XCTAssertNil(LastPlace.path(from: data, owner: someoneElse))
        XCTAssertNil(LastPlace.path(from: data, owner: nil))
    }

    func testThePlaceIsTheSignedInAccountsSinceThisSignIn() {
        XCTAssertEqual(LastPlace.owner(saved: me, stamp: "a", signedIn: me), "\(me)#a")
        // A new sign-in gets a new stamp, so pages kept before it don't match.
        XCTAssertNotEqual(LastPlace.owner(saved: me, stamp: "a", signedIn: me), LastPlace.owner(saved: me, stamp: "b", signedIn: me))
        // Not claimed yet: signed out since, another account, or nobody signed in.
        XCTAssertNil(LastPlace.owner(saved: "", stamp: "a", signedIn: me))
        XCTAssertNil(LastPlace.owner(saved: someoneElse, stamp: "a", signedIn: me))
        XCTAssertNil(LastPlace.owner(saved: "", stamp: "a", signedIn: nil))
        XCTAssertNil(LastPlace.owner(saved: "", stamp: "a", signedIn: ""))
    }

    func testSignedOutKeepsNothing() {
        XCTAssertNil(LastPlace.data(for: NavigationPath([BookRoute(bookId: bookId)]), owner: nil))
    }

    func testWhatCantBeReadIsIgnored() {
        XCTAssertNil(LastPlace.path(from: nil, owner: me))
        XCTAssertNil(LastPlace.path(from: Data("not a place".utf8), owner: me))
    }

    /// A page kind this version of the app doesn't have (renamed or removed in an update).
    /// `LastPlace` can't tell; the tab's stack drops it when it shows, and stays on its first screen.
    func testAPageThisVersionDoesntHaveIsDropped() throws {
        final class Stack: ObservableObject { @Published var path = NavigationPath() }
        struct Screen: View {
            @ObservedObject var stack: Stack
            var body: some View {
                NavigationStack(path: $stack.path) {
                    Text("First screen").navigationDestination(for: PersonRoute.self) { Text($0.username) }
                }
            }
        }
        let unknown = #"{"owner":"\#(me)","path":["Aurora.PageThatIsGone","{}"]}"#
        let stack = Stack()
        stack.path = try XCTUnwrap(LastPlace.path(from: Data(unknown.utf8), owner: me))
        XCTAssertEqual(stack.path.count, 1)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Screen(stack: stack))
        window.isHidden = false
        defer { window.isHidden = true }
        let deadline = Date().addingTimeInterval(5)
        while !stack.path.isEmpty, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertTrue(stack.path.isEmpty)
    }

    /// The names the tab and its pages are kept under. Changing one forgets everyone's place
    /// once, which is harmless, but it shouldn't happen by accident.
    func testTheNamesThingsAreKeptUnder() {
        XCTAssertEqual(MainTabView.Tab.home.rawValue, "home")
        XCTAssertEqual(MainTabView.Tab.shelf.rawValue, "shelf")
        XCTAssertEqual(MainTabView.Tab.social.rawValue, "social")
        XCTAssertEqual(MainTabView.Tab.you.rawValue, "you")
        XCTAssertEqual(MainTabView.Tab.search.rawValue, "search")
        XCTAssertEqual(SocialSection.friends.rawValue, "friends")
        XCTAssertEqual(SocialSection.clubs.rawValue, "clubs")
        XCTAssertEqual(SocialSection.messages.rawValue, "messages")
        let keys = [MainTabView.Tab.home, .shelf, .social, .you, .search].map(LastPlace.pathKey)
        XCTAssertEqual(Set(keys).count, 5)
        XCTAssertEqual(LastPlace.pathKey(.shelf), "place.path.shelf")
    }

    func testALinkThatOpenedTheAppWinsOverTheLastPlace() {
        let links = DeepLinks()
        let places = PlaceLinks()
        XCTAssertFalse(LastPlace.openedForSomethingElse(links, on: .home, places: places))
        links.pending = .book(bookId)
        XCTAssertTrue(LastPlace.openedForSomethingElse(links, on: .home, places: places))
        links.pending = nil
        QuickActions.shared.pending = .search
        XCTAssertTrue(LastPlace.openedForSomethingElse(links, on: .home, places: places))
        QuickActions.shared.pending = nil
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .home, places: places))
    }

    /// The link arrives after the first screen is drawn: until then nothing comes back.
    func testStartedByALinkNoTabComesBackUntilItsFollowed() {
        let places = PlaceLinks()
        places.opened(byLink: true)
        for tab in [MainTabView.Tab.home, .shelf, .social, .you, .search] {
            XCTAssertTrue(LastPlace.openedForSomethingElse(nil, on: tab, places: places))
        }
    }

    /// aurora://library means Library's first screen, not the book left open there. The tabs
    /// the link didn't touch still come back when they're shown.
    func testTheTabALinkLeadsToOpensTheWayTheLinkSays() {
        let places = PlaceLinks()
        places.opened(byLink: true)
        places.followed(to: .shelf)
        XCTAssertTrue(LastPlace.openedForSomethingElse(nil, on: .shelf, places: places))
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .social, places: places))
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .home, places: places))
    }

    func testALinkWhileTheAppIsRunningCountsForItsTabOnly() {
        let places = PlaceLinks()
        places.opened(byLink: false)
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .shelf, places: places))
        places.followed(to: .search)
        XCTAssertTrue(LastPlace.openedForSomethingElse(nil, on: .search, places: places))
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .shelf, places: places))
    }

    /// A window opened again in the same run starts over.
    func testANewWindowForgetsEarlierLinks() {
        let places = PlaceLinks()
        places.followed(to: .shelf)
        places.opened(byLink: false)
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil, on: .shelf, places: places))
    }
}
