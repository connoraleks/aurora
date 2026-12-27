import SwiftUI
import XCTest
@testable import Aurora

/// Building a page must leave room on the stack of an iPhone's main thread, which has 1 MB. A
/// simulator's has 8 MB, so a page that crashes every iPhone passes every other test here: the
/// book page did, on 2026-12-24. The fix for a page that fails is `boxed()` on its cards.
@MainActor
final class StackUseTests: XCTestCase {
    /// Out of the 1008 KB a phone gives. The book page used 1,034 to 1,112 KB when it crashed and
    /// 190 to 224 KB once its cards were boxed, so this catches it growing back early.
    private let limit = 384 * 1024

    func testTheBookPageFitsAPhonesStack() throws {
        for (state, entryId) in [("reading", ShowcaseFixtures.eLantern), ("finished", ShowcaseFixtures.ePines), ("want to read", ShowcaseFixtures.eEmber)] {
            let entry = try XCTUnwrap(ShowcaseFixtures.shelfEntry(entryId))
            // Folded and unfolded, sideways and upright: one, two and side by side columns.
            for size in [CGSize(width: 466, height: 678), CGSize(width: 669, height: 951), CGSize(width: 951, height: 669)] {
                let used = try stackUsed(showing: entry, size: size)
                print("[stack] book page, \(state), \(Int(size.width)) wide: \(used / 1024) KB")
                // Less than this and the page never came up, so nothing was measured.
                XCTAssertGreaterThan(used, 16 * 1024, "\(state) at \(Int(size.width))")
                XCTAssertLessThan(used, limit, "\(state) at \(Int(size.width)): \(used / 1024) KB of a phone's 1008 KB")
            }
        }
    }

    /// The reader has the page, its controls and Read along's pill and panel, all behind sheets of
    /// their own, and is opened from deep inside the app.
    func testTheReaderAndReadAlongFitAPhonesStack() throws {
        let library = LibraryStore(), sessions = SessionLog()
        ShowcaseBook.install(in: library, entryId: ShowcaseFixtures.eLantern, bookId: ShowcaseFixtures.lantern, percent: 42)
        defer { ShowcaseBook.unlink(in: library, keeping: false) }
        let book = try XCTUnwrap(library.books.first { $0.title == ShowcaseFixtures.lanternTitle })
        defer {
            UserDefaults.standard.removeObject(forKey: "readerChrome")
            UserDefaults.standard.removeObject(forKey: "readAlong.version")
        }

        for size in [CGSize(width: 466, height: 678), CGSize(width: 669, height: 951), CGSize(width: 951, height: 669)] {
            for controls in [false, true] {
                UserDefaults.standard.set(controls ? "1" : "0", forKey: "readerChrome")
                let reader = ReaderView(book: book, library: library, sessions: sessions, api: nil)
                try check("reader, controls \(controls ? "up" : "away")", reader, size: size)
            }
            let model = ReaderModel(book: book, library: library, sessions: sessions, api: nil)
            for version in model.readAlong.versions {
                model.readAlong.choose(version)
                try check("Read along panel, \(version.label)", ReadAlongSheet(model: model, onStart: {}), size: size)
            }
        }
    }

    private func check(_ name: String, _ page: some View, size: CGSize) throws {
        let used = try stackUsed(showing: page, size: size, for: 0.6)
        print("[stack] \(name), \(Int(size.width)) wide: \(used / 1024) KB")
        XCTAssertGreaterThan(used, 16 * 1024, "\(name) at \(Int(size.width))")
        XCTAssertLessThan(used, limit, "\(name) at \(Int(size.width)): \(used / 1024) KB of a phone's 1008 KB")
    }

    /// Home is built at launch and stays behind every other screen. It used 448 to 701 KB
    /// before its cards were boxed, and 246 to 291 KB after.
    func testHomeFitsAPhonesStack() throws {
        let reader = try sampleReader()
        let layouts: [(name: String, size: CGSize, posture: FoldPosture)] = [
            ("folded", CGSize(width: 466, height: 678), .flat),
            ("unfolded, upright", CGSize(width: 669, height: 951), .flat),
            ("unfolded, sideways", CGSize(width: 951, height: 669), .flat),
            ("half open like a book", CGSize(width: 951, height: 669), .book(crease: CGRect(x: 463, y: 0, width: 24, height: 669))),
            ("half open like a laptop", CGSize(width: 669, height: 951), .laptop(crease: CGRect(x: 0, y: 463, width: 669, height: 24))),
        ]
        for layout in layouts {
            let home = HomeView(api: reader.api).environment(\.foldPosture, layout.posture)
            try check("Home, \(layout.name)", home, reader, size: layout.size, for: 1.5)
        }
    }

    func testTheLibraryFitsAPhonesStack() throws {
        let reader = try sampleReader()
        for size in [CGSize(width: 466, height: 678), CGSize(width: 951, height: 669)] {
            for layout in BookcaseLayout.allCases {
                try check("Library, \(layout.rawValue), \(Int(size.width)) wide", library(reader, layout), reader, size: size, for: 1)
            }
            try check("Discover, \(Int(size.width)) wide", ShelfView(api: reader.api), reader, link: .discover, size: size, for: 1)
        }
    }

    /// Your own profile, with every card it can have in a row.
    func testAProfileFitsAPhonesStack() throws {
        let reader = try sampleReader()
        for size in [CGSize(width: 466, height: 678), CGSize(width: 669, height: 951)] {
            let page = NavigationStack { PersonView(api: reader.api, username: "samlee") }
            try check("Profile, \(Int(size.width)) wide", page, reader, size: size, for: 1.5)
        }
    }

    /// An author's page with every card on it: a book up next, a series, friends and the rest.
    func testAnAuthorsPageFitsAPhonesStack() throws {
        let reader = try sampleReader()
        for size in [CGSize(width: 466, height: 678), CGSize(width: 669, height: 951)] {
            let page = NavigationStack { AuthorView(api: reader.api, route: AuthorRoute(name: "Ines Calder")) }
            try check("Author, \(Int(size.width)) wide", page, reader, size: size, for: 1.5)
        }
    }

    /// Messages and a chat with every kind of message in it, and the club's page, which leads there.
    func testMessagesAndClubsFitAPhonesStack() throws {
        let reader = try sampleReader()
        for size in [CGSize(width: 466, height: 678), CGSize(width: 951, height: 669)] {
            let wide = "\(Int(size.width)) wide"
            func page(_ screen: some View) -> some View { NavigationStack { screen } }
            let list = MessagesView(api: reader.api, data: MessagesData(), section: .constant(.messages), path: .constant(NavigationPath()))
            try check("Messages, \(wide)", page(list), reader, size: size, for: 1)
            try check("Chat, \(wide)", page(ChatView(api: reader.api, route: .conversation(ShowcaseChats.club))), reader, size: size, for: 1.5)
            try check("Club, \(wide)", page(ClubView(api: reader.api, clubId: ShowcaseFixtures.club)), reader, size: size, for: 1.5)
            try check("Club library, \(wide)", page(ClubLibraryView(api: reader.api, clubId: ShowcaseFixtures.club)), reader, size: size, for: 1.5)
        }
    }

    /// Every step of Make it yours, with a theme of your own so its color wells show.
    func testMakeItYoursFitsAPhonesStack() throws {
        let reader = try sampleReader()
        var settings = MyPageSettings()
        settings.look = AppearancePrefs.deviceLook
        settings.showcaseReady = true
        settings.favoriteGenres = ["Fantasy", "Cozy mysteries"]
        settings.topBooks = Array(LayoutHarness.shelfBooks.prefix(5))
        settings.shelfLookReady = true
        settings.shelfBackReady = true
        settings.shelfEdgeReady = true
        settings.shelfLook = ShelfLook(shelf: .oak, keepsakes: [.plant])
        settings.theme = PageTheme(backdrop: .custom, accent: .custom, accentColor: "#c1fffe", backdropColor: "#005871")
        let shelfBefore = UserDefaults.standard.string(forKey: ShelfLook.storageKey)
        addTeardownBlock { @MainActor in
            AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
            AppearancePrefs.applyToWindows(nil, onPage: false)
            UserDefaults.standard.set(shelfBefore, forKey: ShelfLook.storageKey)
        }
        for step in MakeItYoursStep.allCases {
            let model = MakeItYoursModel(load: { settings }, send: { _, _ in })
            try check("Make it yours, \(step.rawValue)", MakeItYoursView(api: reader.api, model: model, step: step), reader,
                      size: CGSize(width: 466, height: 678), for: 0.8)
        }
    }

    /// A background color you picked wraps what's on the page and on its cards once more
    /// (PageGround.swift). Folded, where every page uses the most, with each shelf back.
    func testAPickedColorFitsAPhonesStack() throws {
        let reader = try sampleReader()
        let folded = CGSize(width: 466, height: 678)
        addTeardownBlock { @MainActor in
            AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
            AppearancePrefs.applyToWindows(nil, onPage: false)
        }
        for cards in [PageCards.match, .custom] {
            let theme = PageTheme(backdrop: .custom, accent: .custom, accentColor: "#c1fffe", backdropColor: "#005871",
                                  cards: cards, cardColor: cards == .custom ? AppTheme.defaultCustomCard : nil)
            AppThemeStore.shared.update(theme: theme, appWide: true)
            XCTAssertNotNil(AppThemeStore.shared.side, "the page isn't drawn as a color you picked")
            for back in ShelfLook.Back.allCases {
                for layout in [BookcaseLayout.covers, .spines] {
                    let name = "Library, \(layout.rawValue), \(back.rawValue) back, picked color, \(cards.rawValue) cards"
                    try check(name, library(reader, layout, back: back).carriesAppThemeColors(), reader, size: folded, for: 1)
                }
            }
            try check("Library, covers, thin edge, picked color, \(cards.rawValue) cards", library(reader, .covers, edge: .thin).carriesAppThemeColors(), reader, size: folded, for: 1)
            // The list has no shelves, so no back.
            try check("Library, list, picked color, \(cards.rawValue) cards", library(reader, .list).carriesAppThemeColors(), reader, size: folded, for: 1)
            try check("Home, picked color, \(cards.rawValue) cards", HomeView(api: reader.api).carriesAppThemeColors(), reader, size: folded, for: 1.5)
        }
    }

    /// The Library on boards with keepsakes out, the most a shelf draws.
    private func library(_ reader: SampleReader, _ layout: BookcaseLayout, back: ShelfLook.Back = .blur, edge: ShelfLook.Edge = .labels) throws -> some View {
        let settings = try XCTUnwrap(UserDefaults(suiteName: "StackUseTests"))
        settings.set(layout.rawValue, forKey: "shelf.layout")
        settings.set(ShelfLook(shelf: .oak, back: back, edge: edge, keepsakes: [.plant, .bookend_left, .bookends, .cat]).stored, forKey: ShelfLook.storageKey)
        addTeardownBlock { settings.removePersistentDomain(forName: "StackUseTests") }
        return ShelfView(api: reader.api).defaultAppStorage(settings)
    }

    private func check(_ name: String, _ screen: some View, _ reader: SampleReader, link: DeepLinks.Route? = nil,
                       size: CGSize, for seconds: TimeInterval) throws {
        let links = DeepLinks()
        links.pending = link
        let page = screen
            .environment(reader.shelf)
            .environment(reader.notifications)
            .environment(reader.auth)
            .environment(LibraryStore())
            .environment(SessionLog())
            .environment(links)
        let used = try stackUsed(showing: page, size: size, for: seconds)
        print("[stack] \(name): \(used / 1024) KB")
        XCTAssertGreaterThan(used, 16 * 1024, name)
        XCTAssertLessThan(used, limit, "\(name): \(used / 1024) KB of a phone's 1008 KB")
    }

    private struct SampleReader {
        let api: AuroraAPI
        let shelf: ShelfModel
        let notifications: NotificationsModel
        let auth: AuthModel
    }

    /// The sample reader of the website's screenshots, with their books, stats and clubs answered
    /// inside the app (ShowcaseHarness), so every card that can show does.
    private func sampleReader() throws -> SampleReader {
        let client = Showcase.makeClient()
        addTeardownBlock { URLProtocol.unregisterClass(ShowcaseURLProtocol.self) }
        let api = AuroraAPI(client: client)
        let reader = SampleReader(api: api, shelf: ShelfModel(api: api, showing: []),
                                  notifications: NotificationsModel(api: api), auth: AuthModel(client: client))
        let loaded = expectation(description: "the sample library")
        Task {
            _ = try? await client.auth.setSession(accessToken: Showcase.accessToken, refreshToken: "showcase")
            await reader.shelf.load(force: true)
            await reader.notifications.refresh()
            // The stats follow the books.
            for _ in 0..<100 where reader.shelf.stats == nil { try? await Task.sleep(for: .milliseconds(50)) }
            loaded.fulfill()
        }
        wait(for: [loaded], timeout: 20)
        XCTAssertFalse(reader.shelf.reading.isEmpty, "no books, so most cards are missing")
        XCTAssertNotNil(reader.shelf.stats, "no stats, so This week is missing")
        return reader
    }

    private func stackUsed(showing entry: ShelfEntry, size: CGSize) throws -> Int {
        let api = LayoutHarness.api
        let page = NavigationStack { BookDetailView(api: api, entryId: entry.id) }
            .environment(ShelfModel(api: api, showing: [entry]))
            .environment(LibraryStore())
            .environment(SessionLog())
            .environment(DeepLinks())
        // The page waits for its width, then comes up on a later turn of the run loop.
        return try stackUsed(showing: page, size: size, for: 0.6)
    }

    private func stackUsed(showing page: some View, size: CGSize, for seconds: TimeInterval) throws -> Int {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: page)
        defer { window.isHidden = true }
        return StackGauge.bytesUsed {
            window.isHidden = false
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
    }
}

/// How deep the stack got during some work: fills the unused stack below with a pattern, does
/// the work, and looks for the lowest place the pattern is gone.
private enum StackGauge {
    @inline(never)
    static func bytesUsed(by work: () -> Void) -> Int {
        var marker: UInt64 = 0
        let here = withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
        let thread = pthread_self()
        let end = UInt(bitPattern: pthread_get_stackaddr_np(thread)) - UInt(pthread_get_stacksize_np(thread))
        // Clear of this function's own frame and the calls that do the filling.
        let top = (here - 16 * 1024) & ~15
        let bottom = (max(end + 64 * 1024, top - 4 * 1024 * 1024) + 15) & ~15
        guard top > bottom, let floor = UnsafeMutableRawPointer(bitPattern: bottom) else { return 0 }
        let count = Int(top - bottom)
        memset(floor, 0xA5, count)
        work()
        var untouched = 0
        while untouched < count, floor.load(fromByteOffset: untouched, as: UInt64.self) == 0xA5A5_A5A5_A5A5_A5A5 { untouched += 8 }
        return Int(here - bottom) - untouched
    }
}
