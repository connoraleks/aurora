import XCTest
@testable import Aurora

/// Make it yours opens by itself once for each account, and What's new keeps out of its way.
@MainActor
final class MakeItYoursOnceTests: XCTestCase {
    /// The account's own record, shared by its devices.
    private final class Account {
        let id = UUID().uuidString
        var seen = false
        var offline = false
        var asked = 0
        struct Offline: Error {}
    }

    private func phone(_ account: Account, _ defaults: UserDefaults) -> MakeItYoursOnce {
        MakeItYoursOnce(account: account.id, defaults: defaults, ask: {
            account.asked += 1
            if account.offline { throw Account.Offline() }
            return account.seen
        }, tell: {
            if account.offline { throw Account.Offline() }
            account.seen = true
        })
    }

    /// A phone of its own.
    private func storage() -> UserDefaults {
        let name = "MakeItYoursOnceTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func testItOpensOnceForAnAccountOnAllItsDevices() async {
        let account = Account(), first = phone(account, storage())
        let start = await first.start { false }
        XCTAssertEqual(start, .walkthrough)
        await first.opened()
        XCTAssertTrue(account.seen)
        let sameRun = await first.start { false }
        XCTAssertEqual(sameRun, .nothing, "What's new waits for the next start")

        account.asked = 0
        let other = Account()
        other.seen = true
        let second = phone(other, storage())
        let elsewhere = await second.start { false }
        XCTAssertEqual(elsewhere, .whatsNew, "had it on another device")
        let again = await second.start { false }
        XCTAssertEqual(again, .whatsNew)
        XCTAssertEqual(other.asked, 1, "the phone keeps a note")
    }

    func testItWaitsBehindALinkOrASheet() async {
        let account = Account(), phone = phone(account, storage())
        let busy = await phone.start { true }
        XCTAssertEqual(busy, .nothing)
        XCTAssertFalse(account.seen)
        let next = await phone.start { false }
        XCTAssertEqual(next, .walkthrough)
    }

    func testOfflineItNeverOpensOnAGuess() async {
        let account = Account(), phone = phone(account, storage())
        account.offline = true
        let start = await phone.start { false }
        XCTAssertEqual(start, .nothing)
    }

    func testOpenedOfflineTheAccountHearsAtTheNextStart() async {
        let account = Account(), phone = phone(account, storage())
        account.offline = true
        await phone.opened()
        XCTAssertFalse(account.seen)
        account.offline = false
        _ = await phone.start { false }
        XCTAssertTrue(account.seen)
        XCTAssertEqual(account.asked, 0)
    }

    func testOpenedFromSettingsWhileTheAccountIsAsked() async {
        let account = Account(), defaults = storage()
        var phone = phone(account, defaults)
        phone.ask = {
            defaults.set("here", forKey: MakeItYoursOnce.noteKey(account.id))
            return false
        }
        let start = await phone.start { false }
        XCTAssertEqual(start, .nothing)
    }

    func testALinkHasTheStartToItself() {
        let links = DeepLinks(), places = PlaceLinks()
        XCTAssertFalse(places.hasLed)
        places.opened(byLink: true)
        XCTAssertTrue(MakeItYoursOnce.isBusy(links: links, places: places))
        places.opened(byLink: false)
        XCTAssertFalse(places.hasLed)
        places.followed(to: .social)
        XCTAssertTrue(MakeItYoursOnce.isBusy(links: links, places: places))
        links.pending = .join("ABC")
        XCTAssertTrue(MakeItYoursOnce.isBusy(links: links, places: PlaceLinks()))
    }

    func testTheShortLineIsTheStartOfTheWholeOne() {
        XCTAssertTrue(MakeItYours.intro.hasPrefix(MakeItYours.introShort))
        XCTAssertNotEqual(MakeItYours.intro, MakeItYours.introShort)
    }
}
