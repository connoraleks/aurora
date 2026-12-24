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

    func testOpenPagesComeBack() throws {
        let path = NavigationPath([ClubRoute.club(clubId), ClubRoute.discussion(clubId: clubId, clubBookId: otherId)])
        let data = try XCTUnwrap(LastPlace.data(for: path, owner: me))
        XCTAssertEqual(LastPlace.path(from: data, owner: me), path)
    }

    func testPagesOfDifferentKindsComeBackInOrder() throws {
        var path = NavigationPath()
        path.append(PersonRoute(username: "wren"))
        path.append(BookRoute(bookId: bookId))
        path.append(AuthorRoute(name: "Ursula K. Le Guin"))
        let data = try XCTUnwrap(LastPlace.data(for: path, owner: me))
        let back = try XCTUnwrap(LastPlace.path(from: data, owner: me))
        XCTAssertEqual(back.count, 3)
        XCTAssertEqual(back, path)
    }

    /// Every kind of page a tab's stack can hold. One that stops being Codable would quietly
    /// stop that tab from reopening where it was.
    func testEveryKindOfPageCanBeKept() {
        let pages: [any (Hashable & Codable)] = [
            BookRoute(bookId: bookId),
            PersonRoute(username: "wren"),
            PersonRoute(username: "wren", section: .achievements),
            AuthorRoute(name: "Ursula K. Le Guin", openLibraryKey: "OL31353A"),
            GenreRoute(slug: "fantasy"),
            BuddyReadRoute(id: otherId),
            LeagueRoute(),
            LeagueRoute(lastWeek: true),
            StackRoute(id: otherId),
            SeriesStackRoute(key: "earthsea"),
            PhoneBooksRoute(),
            NotificationsRoute(),
            HomeRoute.stats, HomeRoute.notifications, HomeRoute.audibleSetup,
            SearchPlace.settings, SearchPlace.stats,
            ClubRoute.club(clubId), ClubRoute.invite(clubId),
            ClubRoute.discussion(clubId: clubId, clubBookId: otherId),
            ClubRoute.meetings(clubId), ClubRoute.meeting(clubId: clubId, meetingId: otherId),
            ClubRoute.vote(clubId), ClubRoute.polls(clubId), ClubRoute.wishlists(clubId),
            ClubRoute.reports(clubId), ClubRoute.books(clubId), ClubRoute.people(clubId),
            ClubRoute.goal(clubId), ClubRoute.goals,
        ]
        for page in pages {
            var path = NavigationPath()
            path.append(page)
            guard let data = LastPlace.data(for: path, owner: me) else {
                XCTFail("\(page) can't be kept")
                continue
            }
            XCTAssertEqual(LastPlace.path(from: data, owner: me), path, "\(page) came back different")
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
        // A page kind this version of the app doesn't have (renamed or removed in an update).
        let unknown = #"{"owner":"\#(me)","path":["Aurora.PageThatIsGone","{}"]}"#
        XCTAssertNil(LastPlace.path(from: Data(unknown.utf8), owner: me))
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
        let keys = [MainTabView.Tab.home, .shelf, .social, .you, .search].map(LastPlace.pathKey)
        XCTAssertEqual(Set(keys).count, 5)
        XCTAssertEqual(LastPlace.pathKey(.shelf), "place.path.shelf")
    }

    func testALinkThatOpenedTheAppWinsOverTheLastPlace() {
        let links = DeepLinks()
        XCTAssertFalse(LastPlace.openedForSomethingElse(links))
        links.pending = .book(bookId)
        XCTAssertTrue(LastPlace.openedForSomethingElse(links))
        links.pending = nil
        QuickActions.shared.pending = .search
        XCTAssertTrue(LastPlace.openedForSomethingElse(links))
        QuickActions.shared.pending = nil
        XCTAssertFalse(LastPlace.openedForSomethingElse(nil))
    }
}
