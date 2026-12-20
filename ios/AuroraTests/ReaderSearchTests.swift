@testable import Aurora
import ReaderKit
import XCTest

/// Search inside a book: what matches, where the hit is, and the words shown around it.
final class ReaderSearchTests: XCTestCase {
    func testTooShortQueriesAreNotSearched() {
        XCTAssertNil(BookSearch.prepare(""))
        XCTAssertNil(BookSearch.prepare(" a "))
        XCTAssertEqual(BookSearch.prepare("  the   island "), "the island")
    }

    /// Typed on a keyboard, "doesn't" has a straight apostrophe; books use a curly one.
    func testStraightQuotesFindCurlyOnes() throws {
        let text = "\u{201C}Anyone who needs it,\u{201D} he said. \u{201C}It doesn\u{2019}t get to choose.\u{201D}"
        let query = try XCTUnwrap(BookSearch.prepare("doesn't"))
        let hits = BookSearch.matches(in: text, chapter: 3, query: query)
        XCTAssertEqual(hits.count, 1)
        let hit = try XCTUnwrap(hits.first)
        XCTAssertEqual(hit.chapter, 3)
        XCTAssertEqual(hit.match, "doesn\u{2019}t")
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: hit.offset, length: hit.length)), "doesn\u{2019}t")
    }

    func testCaseAndAccentsAreIgnored() throws {
        let text = "They met at the Café on the corner. The cafe was shut."
        let hits = BookSearch.matches(in: text, chapter: 0, query: try XCTUnwrap(BookSearch.prepare("CAFE")))
        XCTAssertEqual(hits.map(\.match), ["Café", "cafe"])
    }

    /// Offsets are UTF-16, like every other position in the reader, even after an emoji.
    func testOffsetsAreCanonicalUTF16() throws {
        let text = "Wren 🌊🌊 saw the island."
        let hit = try XCTUnwrap(BookSearch.matches(in: text, chapter: 0, query: "island").first)
        XCTAssertEqual(hit.offset, (text as NSString).range(of: "island").location)
        XCTAssertEqual(hit.length, 6)
    }

    func testEveryHitIsFoundUpToTheLimit() {
        let text = Array(repeating: "light", count: 10).joined(separator: " ")
        XCTAssertEqual(BookSearch.matches(in: text, chapter: 0, query: "light").count, 10)
        XCTAssertEqual(BookSearch.matches(in: text, chapter: 0, query: "light", limit: 4).count, 4)
    }

    /// The words around a hit come from its own paragraph, cut at spaces, with an ellipsis
    /// where the paragraph goes on.
    func testSnippetStaysInItsParagraphAndCutsAtWords() throws {
        let first = "The first paragraph ends here."
        let long = "Below them the sea moved in long grey shoulders and a fishing boat crept along the edge of the light, its own small lantern bobbing, while Wren held her breath until it rounded the point and was safe in the harbor at last."
        let text = first + "\n" + long + "\nAnother paragraph."
        let hit = try XCTUnwrap(BookSearch.matches(in: text, chapter: 0, query: "lantern").first)
        XCTAssertFalse(hit.snippet.contains("first paragraph"))
        XCTAssertFalse(hit.snippet.contains("Another"))
        XCTAssertFalse(hit.snippet.contains("\n"))
        XCTAssertTrue(hit.before.hasPrefix("…"))
        XCTAssertTrue(hit.after.hasSuffix("…"))
        // Whole words either side.
        let firstWord = hit.before.dropFirst().split(separator: " ").first.map(String.init) ?? ""
        XCTAssertTrue(long.contains(" " + firstWord + " "), "started mid-word: \(hit.before)")
        XCTAssertEqual(hit.match, "lantern")

        let short = try XCTUnwrap(BookSearch.matches(in: text, chapter: 0, query: "ends").first)
        XCTAssertEqual(short.before, "The first paragraph ")
        XCTAssertEqual(short.after, " here.")
    }

    /// Canonical text runs paragraphs together with no line between ("over it.But"): the
    /// chapter's blocks keep each snippet to its own paragraph.
    func testSnippetUsesTheChaptersParagraphs() throws {
        let first = "Old maps make mistakes, her uncle said, and hung his oilskin over it."
        let second = "But the oilskin slid off in the night."
        let text = first + second
        let paragraphs = [NSRange(location: 0, length: (first as NSString).length),
                          NSRange(location: (first as NSString).length, length: (second as NSString).length)]
        let hits = BookSearch.matches(in: text, chapter: 0, query: "oilskin", paragraphs: paragraphs)
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits[0].after, " over it.")
        XCTAssertEqual(hits[1].before, "But the ")
        XCTAssertEqual(hits[1].after, " slid off in the night.")
        XCTAssertEqual(BookSearch.enclosing(5, in: paragraphs), paragraphs[0])
        XCTAssertEqual(BookSearch.enclosing((first as NSString).length, in: paragraphs), paragraphs[1])
        XCTAssertNil(BookSearch.enclosing(text.utf16.count, in: paragraphs))
    }

    /// Folded on the Duo in book mode (close and the closed-book button above), five tools
    /// only fit down the side column closed up; four, or unfolded, fit at full size.
    func testSideColumnToolsCloseUpOnlyWhenShort() {
        let folded = { (cover: Bool, tools: Int) in
            ReaderView.railNeedsCompactTools(height: 678, closeTop: 246, button: 48, coverButton: cover, tools: tools)
        }
        XCTAssertTrue(folded(true, 5))
        XCTAssertFalse(folded(true, 4))
        XCTAssertFalse(folded(false, 5))
        XCTAssertFalse(ReaderView.railNeedsCompactTools(height: 669, closeTop: 124, button: 48, coverButton: false, tools: 5))
        // Closed up, it does fit: 44pt rows, 6pt gaps below the close buttons.
        let closedUp = 246 + 48 + 11 + 48 + 6 + ReaderToolCapsule.verticalHeight(tools: 5, compact: true) + 5 + 6 + 48 + 24
        XCTAssertLessThanOrEqual(closedUp, 678)
    }

    /// The whole book is searched, chapter by chapter, and each hit points at its text.
    @MainActor
    func testSearchesEveryChapterOfABook() async throws {
        #if DEBUG
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("book.epub")
        try ShowcaseBook.epub().write(to: url)
        let session = BookSession(document: try EPUBDocument.open(url: url))

        let search = ReaderSearch()
        search.query = "Oilskin"
        await search.run(in: session, debounce: .zero)
        XCTAssertFalse(search.isSearching)
        XCTAssertFalse(search.isCapped)
        XCTAssertGreaterThanOrEqual(search.results.count, 3)
        XCTAssertGreaterThan(Set(search.results.map(\.chapter)).count, 1, "hits from more than one chapter")
        XCTAssertEqual(search.results, search.results.sorted { ($0.chapter, $0.offset) < ($1.chapter, $1.offset) })
        for hit in search.results {
            let text = await session.content(at: hit.chapter).canonicalText as NSString
            XCTAssertEqual(text.substring(with: NSRange(location: hit.offset, length: hit.length)).lowercased(), "oilskin")
        }

        search.query = "zzqx"
        await search.run(in: session, debounce: .zero)
        XCTAssertTrue(search.results.isEmpty)
        XCTAssertEqual(search.searchedQuery, "zzqx")
        #endif
    }
}
