import XCTest
@testable import Aurora

/// The Make it yours walkthrough: which steps show, and that every pick is saved.
@MainActor
final class MakeItYoursTests: XCTestCase {
    override func setUp() async throws {
        let look = AppearancePrefs.deviceLook
        let shelf = UserDefaults.standard.string(forKey: ShelfLook.storageKey)
        addTeardownBlock { @MainActor in
            AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
            AppearancePrefs.store(look)
            UserDefaults.standard.set(shelf, forKey: ShelfLook.storageKey)
        }
    }

    func testStepsLeaveOutWhatThereIsnt() {
        XCTAssertEqual(MakeItYoursStep.steps(genres: true, shelfLook: true, icons: true), [.genres, .books, .theme, .picture, .bookcase, .icon, .widgets, .more])
        XCTAssertEqual(MakeItYoursStep.steps(genres: false, shelfLook: false, icons: false), [.books, .theme, .picture, .widgets, .more])
    }

    /// The website's rules too (addFavorite in src/domain/profile-space.ts).
    func testFavoritesNeverHoldABookTwiceOrANinth() {
        let books = (1 ... 9).map { SpaceBook(id: UUID(), title: "Book \($0)", authors: ["Ada Whitcombe"], coverUrl: nil) }
        var picked: [SpaceBook] = []
        FavoritePicks.add(books[0], to: &picked)
        FavoritePicks.add(books[0], to: &picked)
        XCTAssertEqual(picked, [books[0]])
        for book in books { FavoritePicks.add(book, to: &picked) }
        XCTAssertEqual(picked, Array(books.prefix(8)))
    }

    func testGenresAreKeptOnceAndStopAtTwelve() {
        var genres: [String] = []
        FavoritePicks.add(typed: "  cozy fantasy ", to: &genres)
        FavoritePicks.add(typed: "Cozy Fantasy", to: &genres)
        FavoritePicks.add(typed: "   ", to: &genres)
        XCTAssertEqual(genres, ["Cozy fantasy"])
        FavoritePicks.toggle("cozy fantasy", in: &genres)
        XCTAssertEqual(genres, [])
        for i in 1 ... 13 { FavoritePicks.toggle("Genre \(i)", in: &genres) }
        XCTAssertEqual(genres.count, ProfileShowcaseRules.genresMax)
    }

    func testEveryWidgetHasItsPicture() {
        XCTAssertEqual(WidgetPicture.allCases.filter { UIImage(named: $0.image) == nil }, [])
    }

    /// A stand-in for the account.
    private final class Account {
        var settings = MyPageSettings()
        var saves: [(settings: MyPageSettings, look: AppLook?)] = []
        var fails = false
        /// Runs while a save is on its way.
        var during: (@MainActor () -> Void)?
        struct Offline: Error {}

        init() {
            settings.shelfLookReady = true
            settings.look = AppLook(theme: "night", backdropStyle: "cover", backdropIntensity: 100)
        }
    }

    private func model(_ account: Account, pause: Duration = .seconds(60)) -> MakeItYoursModel {
        MakeItYoursModel(pause: pause, load: { account.settings }, send: { settings, look in
            await Task.yield()
            account.during?()
            account.during = nil
            if account.fails { throw Account.Offline() }
            account.saves.append((settings, look))
        })
    }

    func testAPickShowsAtOnceAndSavesOnce() async {
        let account = Account(), model = model(account)
        await model.start()
        XCTAssertTrue(model.loaded)
        model.change { $0.theme.backdrop = .library }
        model.change { $0.theme.backdrop = .rain }
        XCTAssertEqual(AppThemeStore.shared.theme?.backdrop, .rain)
        XCTAssertTrue(account.saves.isEmpty, "it waits for the next pick")
        let saved = await model.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(account.saves.map(\.settings.theme.backdrop), [.rain])
        XCTAssertNil(account.saves.first?.look, "Night or Paper didn't change, so it isn't written")
        XCTAssertFalse(model.isUnsaved)
        XCTAssertTrue(model.hasSaved)
    }

    func testItSavesByItselfAfterAPause() async throws {
        let account = Account(), model = model(account, pause: .milliseconds(20))
        await model.start()
        model.change { $0.look?.theme = "paper" }
        for _ in 0 ..< 100 where account.saves.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(account.saves.map(\.look?.theme), ["paper"])
    }

    func testAPickMadeDuringASaveIsSavedToo() async {
        let account = Account(), model = model(account)
        await model.start()
        model.change { $0.shelfLook.shelf = .oak }
        account.during = { model.change { $0.shelfLook.shelf = .walnut } }
        let saved = await model.save()
        XCTAssertTrue(saved)
        XCTAssertEqual(account.saves.map(\.settings.shelfLook.shelf), [.oak, .walnut])
        XCTAssertFalse(model.isUnsaved)
    }

    func testAFailedSaveSaysSoAndKeepsThePick() async {
        let account = Account(), model = model(account)
        await model.start()
        account.fails = true
        model.change { $0.theme.backdrop = .meadow }
        let saved = await model.save()
        XCTAssertFalse(saved)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.settings.theme.backdrop, .meadow)

        account.fails = false
        let again = await model.save()
        XCTAssertTrue(again)
        XCTAssertNil(model.error)
        XCTAssertEqual(account.saves.map(\.settings.theme.backdrop), [.meadow])
    }

    func testDroppingAFailedPickPutsTheAppBack() async {
        let account = Account(), model = model(account)
        account.settings.theme.backdrop = .library
        await model.start()
        account.fails = true
        model.change { $0.theme.backdrop = .meadow }
        await model.save()
        model.revert()
        XCTAssertEqual(AppThemeStore.shared.theme?.backdrop, .library)
        XCTAssertFalse(model.isUnsaved)
        XCTAssertNil(model.error)
    }
}
