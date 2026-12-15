@testable import Aurora
import ReaderKit
import XCTest

#if DEBUG
/// The open book's caches, as page turns rely on them.
@MainActor
final class BookSessionTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func session() throws -> BookSession {
        let url = folder.appendingPathComponent("book.epub")
        try ShowcaseBook.epub().write(to: url)
        return BookSession(document: try EPUBDocument.open(url: url))
    }

    /// A page turn into the next chapter waits for its layout, then looks it up in the cache.
    /// The layout is usually already under way (the neighbours are laid out ahead), so the
    /// turn joins it, and whichever caller is resumed first must find it cached.
    func testEveryCallerFindsTheLayoutCachedOnceItHasIt() async throws {
        let session = try session()
        let size = CGSize(width: 360, height: 600)
        for chapter in 0 ..< min(3, session.chapterCount) {
            let found = await withTaskGroup(of: Bool.self) { group in
                for _ in 0 ..< 6 {
                    group.addTask { @MainActor in
                        _ = await session.layout(at: chapter, style: TextStyle(), theme: .paper, pageSize: size)
                        return session.cachedLayout(at: chapter, style: TextStyle(), theme: .paper, pageSize: size) != nil
                    }
                }
                var all: [Bool] = []
                for await one in group { all.append(one) }
                return all
            }
            XCTAssertEqual(found, Array(repeating: true, count: 6), "chapter \(chapter)")
        }
    }

    func testEveryCallerFindsTheContentCachedOnceItHasIt() async throws {
        let session = try session()
        let found = await withTaskGroup(of: Bool.self) { group in
            for _ in 0 ..< 6 {
                group.addTask { @MainActor in
                    _ = await session.content(at: 0)
                    return session.cachedContent(at: 0) != nil
                }
            }
            var all: [Bool] = []
            for await one in group { all.append(one) }
            return all
        }
        XCTAssertEqual(found, Array(repeating: true, count: 6))
    }
}
#endif
