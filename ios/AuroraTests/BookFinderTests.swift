import XCTest
@testable import Aurora

/// The search behind every screen that asks for a book (FindBook.swift).
@MainActor
final class BookFinderTests: XCTestCase {
    private struct Down: Error {}

    /// Stands in for the website's search. Each half waits until the test lets it answer.
    @MainActor private final class Catalog {
        private(set) var asked: [String] = []
        private var waiting: [String: CheckedContinuation<[BookCandidate], Error>] = [:]

        func search(_ words: String, suggest: Bool) async throws -> [BookCandidate] {
            let name = Self.name(words, suggest)
            asked.append(name)
            return try await withCheckedThrowingContinuation { waiting[name] = $0 }
        }

        func answer(_ words: String, suggest: Bool = false, _ titles: String...) async {
            await arrived(words, suggest)?.resume(returning: titles.map(BookFinderTests.book))
            await BookFinderTests.settle()
        }

        func fail(_ words: String, suggest: Bool = false) async {
            await arrived(words, suggest)?.resume(throwing: Down())
            await BookFinderTests.settle()
        }

        private func arrived(_ words: String, _ suggest: Bool) async -> CheckedContinuation<[BookCandidate], Error>? {
            let name = Self.name(words, suggest)
            for _ in 0 ..< 200 where waiting[name] == nil { try? await Task.sleep(for: .milliseconds(5)) }
            XCTAssertNotNil(waiting[name], "\(name) was never asked for")
            return waiting.removeValue(forKey: name)
        }

        private static func name(_ words: String, _ suggest: Bool) -> String { suggest ? "\(words), quick" : words }
    }

    nonisolated private static func book(_ title: String) -> BookCandidate {
        BookCandidate(title: title, subtitle: nil, authors: ["Frank Herbert"], coverUrl: nil, publishedYear: nil,
                      pageCount: nil, isbn13: nil, openLibraryId: nil, googleBooksId: nil)
    }

    /// Lets what was just answered reach the finder.
    private static func settle() async { try? await Task.sleep(for: .milliseconds(30)) }

    private let finder = BookFinder()
    private let catalog = Catalog()

    private func look(for text: String) -> Task<Void, Never> {
        Task { await finder.look(for: text, wait: .zero, ask: catalog.search) }
    }

    private var titles: [String] { finder.books.map(\.title) }

    func testTheQuickAnswerShowsUntilTheFullOneIsIn() async {
        let search = look(for: " dune ")
        await catalog.answer("dune", suggest: true, "Dune")
        XCTAssertEqual(titles, ["Dune"])
        XCTAssertEqual(finder.state, .loading)
        XCTAssertEqual(finder.answered, "")

        await catalog.answer("dune", "Dune", "Dune Messiah")
        await search.value
        XCTAssertEqual(titles, ["Dune", "Dune Messiah"])
        XCTAssertEqual(finder.state, .done)
        XCTAssertEqual(finder.answered, "dune")
    }

    func testAFullAnswerThatIsFirstStays() async {
        let search = look(for: "dune")
        await catalog.answer("dune", "Dune", "Dune Messiah")
        await catalog.answer("dune", suggest: true, "Dune")
        await search.value
        XCTAssertEqual(titles, ["Dune", "Dune Messiah"])
        XCTAssertEqual(finder.state, .done)
    }

    func testAFailedSearchKeepsWhatTheQuickHalfFound() async {
        let search = look(for: "dune")
        await catalog.fail("dune")
        XCTAssertEqual(finder.state, .loading)
        await catalog.answer("dune", suggest: true, "Dune")
        await search.value
        XCTAssertEqual(titles, ["Dune"])
        XCTAssertEqual(finder.state, .failed)
        XCTAssertEqual(finder.answered, "")
    }

    func testBooksForOtherWordsDontStayWhenASearchFails() async {
        let first = look(for: "dune")
        await catalog.answer("dune", "Dune")
        await catalog.answer("dune", suggest: true)
        await first.value

        let second = look(for: "emma")
        await catalog.fail("emma", suggest: true)
        await catalog.fail("emma")
        await second.value
        XCTAssertEqual(titles, [])
        XCTAssertEqual(finder.state, .failed)
    }

    func testTooFewLettersClearsWithoutAsking() async {
        let search = look(for: "dune")
        await catalog.answer("dune", "Dune")
        await catalog.answer("dune", suggest: true)
        await search.value

        await look(for: " d ").value
        XCTAssertEqual(titles, [])
        XCTAssertEqual(finder.state, .idle)
        XCTAssertEqual(catalog.asked.sorted(), ["dune", "dune, quick"])
    }

    func testTypingOnEndsTheSearchBefore() async {
        let first = look(for: "dun")
        await catalog.answer("dun", suggest: true)
        first.cancel()
        let second = look(for: "dune")
        await catalog.answer("dun", "The Dun Cow")
        await first.value
        XCTAssertEqual(titles, [])
        XCTAssertEqual(finder.state, .loading)

        await catalog.answer("dune", suggest: true)
        await catalog.answer("dune", "Dune")
        await second.value
        XCTAssertEqual(titles, ["Dune"])
        XCTAssertEqual(finder.answered, "dune")
    }

    func testTheSameWordsAreAskedOnce() async {
        let search = look(for: "dune")
        await catalog.answer("dune", "Dune")
        await catalog.answer("dune", suggest: true)
        await search.value
        await look(for: "dune ").value
        XCTAssertEqual(catalog.asked.count, 2)
        XCTAssertEqual(titles, ["Dune"])
    }
}
