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
        defer { UserDefaults.standard.removeObject(forKey: "readerChrome") }

        for size in [CGSize(width: 466, height: 678), CGSize(width: 669, height: 951), CGSize(width: 951, height: 669)] {
            for controls in [false, true] {
                UserDefaults.standard.set(controls ? "1" : "0", forKey: "readerChrome")
                let reader = ReaderView(book: book, library: library, sessions: sessions, api: nil)
                try check("reader, controls \(controls ? "up" : "away")", reader, size: size)
            }
            let model = ReaderModel(book: book, library: library, sessions: sessions, api: nil)
            try check("Read along panel", ReadAlongSheet(model: model, onStart: {}), size: size)
        }
    }

    private func check(_ name: String, _ page: some View, size: CGSize) throws {
        let used = try stackUsed(showing: page, size: size)
        print("[stack] \(name), \(Int(size.width)) wide: \(used / 1024) KB")
        XCTAssertGreaterThan(used, 16 * 1024, "\(name) at \(Int(size.width))")
        XCTAssertLessThan(used, limit, "\(name) at \(Int(size.width)): \(used / 1024) KB of a phone's 1008 KB")
    }

    private func stackUsed(showing entry: ShelfEntry, size: CGSize) throws -> Int {
        let api = LayoutHarness.api
        let page = NavigationStack { BookDetailView(api: api, entryId: entry.id) }
            .environment(ShelfModel(api: api, showing: [entry]))
            .environment(LibraryStore())
            .environment(SessionLog())
            .environment(DeepLinks())
        return try stackUsed(showing: page, size: size)
    }

    private func stackUsed(showing page: some View, size: CGSize) throws -> Int {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: page)
        defer { window.isHidden = true }
        return StackGauge.bytesUsed {
            window.isHidden = false
            window.layoutIfNeeded()
            // The page waits for its width, then comes up on a later turn of the run loop.
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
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
