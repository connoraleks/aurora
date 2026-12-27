import XCTest
import UIKit
@testable import Aurora
@testable import ReaderKit

/// The arithmetic of selecting text, and the words that come out of a selection.
final class SelectionMathTests: XCTestCase {
    func testPressAndDragSelectsFromTheFirstWordToTheWordUnderTheFinger() {
        let anchor = NSRange(location: 20, length: 5)
        XCTAssertEqual(SelectionMath.extend(anchor: anchor, to: NSRange(location: 40, length: 6)), NSRange(location: 20, length: 26))
        // Dragging back before the first word keeps that word selected.
        XCTAssertEqual(SelectionMath.extend(anchor: anchor, to: NSRange(location: 4, length: 3)), NSRange(location: 4, length: 21))
        // A gap between words is an empty range.
        XCTAssertEqual(SelectionMath.extend(anchor: anchor, to: NSRange(location: 31, length: 0)), NSRange(location: 20, length: 11))
        XCTAssertEqual(SelectionMath.extend(anchor: anchor, to: NSRange(location: 22, length: 0)), anchor)
    }

    func testDraggingAHandle() {
        // The end handle, out and back.
        XCTAssertEqual(SelectionMath.drag(fixed: 10, to: 30, movingEnd: true, length: 100), NSRange(location: 10, length: 20))
        // Past the other end, the handles swap sides.
        XCTAssertEqual(SelectionMath.drag(fixed: 10, to: 4, movingEnd: true, length: 100), NSRange(location: 4, length: 6))
        // Never empty: one character stays, on the side the handle came from.
        XCTAssertEqual(SelectionMath.drag(fixed: 10, to: 10, movingEnd: true, length: 100), NSRange(location: 10, length: 1))
        XCTAssertEqual(SelectionMath.drag(fixed: 10, to: 10, movingEnd: false, length: 100), NSRange(location: 9, length: 1))
        // Kept inside the chapter.
        XCTAssertEqual(SelectionMath.drag(fixed: 90, to: 400, movingEnd: true, length: 100), NSRange(location: 90, length: 10))
        XCTAssertEqual(SelectionMath.drag(fixed: 100, to: 100, movingEnd: true, length: 100), NSRange(location: 99, length: 1))
        XCTAssertEqual(SelectionMath.drag(fixed: 0, to: 0, movingEnd: false, length: 100), NSRange(location: 0, length: 1))
        XCTAssertEqual(SelectionMath.drag(fixed: 0, to: 5, movingEnd: true, length: 0).length, 0)
    }

    func testTrimmingDropsSpaceAtBothEnds() {
        let text = "  One two. \n Three " as NSString
        XCTAssertEqual(text.substring(with: SelectionMath.trimmed(NSRange(location: 0, length: text.length), in: text)), "One two. \n Three")
        XCTAssertEqual(SelectionMath.trimmed(NSRange(location: 10, length: 3), in: text).length, 0)
        XCTAssertEqual(SelectionMath.trimmed(NSRange(location: 2, length: 400), in: text), NSRange(location: 2, length: 16))
    }

    func testANewHighlightTakesInTheOnesItTouches() {
        let others = [NSRange(location: 0, length: 10), NSRange(location: 30, length: 10), NSRange(location: 45, length: 5), NSRange(location: 80, length: 5)]
        // Overlaps the second, which doesn't reach the third.
        var merged = SelectionMath.merged(NSRange(location: 25, length: 10), with: others)
        XCTAssertEqual(merged.range, NSRange(location: 25, length: 15))
        XCTAssertEqual(merged.absorbed, [1])
        // Ends exactly where the first ends and the second starts: one highlight.
        merged = SelectionMath.merged(NSRange(location: 10, length: 20), with: others)
        XCTAssertEqual(merged.range, NSRange(location: 0, length: 40))
        XCTAssertEqual(merged.absorbed, [0, 1])
        // Taking one in reaches the next.
        merged = SelectionMath.merged(NSRange(location: 38, length: 7), with: others)
        XCTAssertEqual(merged.range, NSRange(location: 30, length: 20))
        XCTAssertEqual(merged.absorbed, [1, 2])
        // On its own.
        merged = SelectionMath.merged(NSRange(location: 60, length: 5), with: others)
        XCTAssertEqual(merged.range, NSRange(location: 60, length: 5))
        XCTAssertTrue(merged.absorbed.isEmpty)
    }

    func testQuoteTextIsTidied() {
        XCTAssertEqual(QuoteText.clean("  One  two\u{00AD}three \u{FFFC}\n\n  Next   paragraph. \n"), "One twothree\nNext paragraph.")
        XCTAssertEqual(QuoteText.clean("line\u{2028}break"), "line\nbreak")
        XCTAssertEqual(QuoteText.clean(" \n "), "")
    }

    func testAQuoteNamesTheAuthorAndTheBook() {
        XCTAssertEqual(
            QuoteText.quote("Beware; for I am fearless.", title: "Frankenstein", author: "Mary Shelley"),
            "\u{201C}Beware; for I am fearless.\u{201D}\nMary Shelley, Frankenstein"
        )
        XCTAssertEqual(QuoteText.quote("Words.", title: "A Book", author: nil), "\u{201C}Words.\u{201D}\nA Book")
        XCTAssertEqual(QuoteText.quote("Words.", title: " ", author: ""), "\u{201C}Words.\u{201D}")
    }

    func testOneWordGoesToTheWordSheet() {
        XCTAssertEqual(QuoteText.singleWord(" fearless "), "fearless")
        XCTAssertEqual(QuoteText.singleWord("mother-in-law"), "mother-in-law")
        XCTAssertNil(QuoteText.singleWord("two words"))
        XCTAssertNil(QuoteText.singleWord("1984"))
        XCTAssertNil(QuoteText.singleWord(""))
    }

    @MainActor
    func testHighlightColoursRoundTrip() {
        for colour in HighlightColour.allCases {
            XCTAssertEqual(HighlightColour(rawValue: colour.rawValue), colour)
            XCTAssertNotEqual(colour.fill(on: .night), colour.fill(on: .paper))
        }
    }

    func testANewHighlightIsYourThemesUntilYouPickAnother() {
        let kept = UserDefaults.standard.string(forKey: HighlightColour.lastUsedKey)
        defer { UserDefaults.standard.set(kept, forKey: HighlightColour.lastUsedKey) }
        UserDefaults.standard.removeObject(forKey: HighlightColour.lastUsedKey)
        XCTAssertEqual(HighlightColour.lastUsed, .theme)
        HighlightColour.lastUsed = .pink
        XCTAssertEqual(HighlightColour.lastUsed, .pink)
    }
}

/// Your theme's accent on the book's page: highlights, selected text and the marks for a place.
@MainActor
final class ReaderAccentTests: XCTestCase {
    private let pages: [(name: String, page: ReaderTheme)] = [("Paper", .paper), ("Sepia", .sepia), ("Night", .night)]

    /// The app's own look, every ready-made theme, and accents that are hard to read on something.
    private var themes: [PageTheme?] {
        [nil] + AppTheme.presets.map { PageTheme(backdrop: $0.backdrop, accent: $0.accent, font: $0.font) }
            + ["#000000", "#ffffff", "#808080", "#ffff00", "#0000ff", "#ff0000", "#c1fffe", "#005871", "#e8b86b"].map {
                PageTheme(backdrop: .custom, accent: .custom, accentColor: $0, backdropColor: "#2f6f73")
            }
    }

    func testWordsStayReadableOnEveryThemesHighlight() {
        for theme in themes {
            for (name, page) in pages {
                let what = "\(theme?.accentColor ?? theme?.accent.rawValue ?? "own look") on \(name)"
                let paper = ReaderAccent.hex(page.background), ink = ReaderAccent.hex(page.text)
                let wash = ReaderAccent.highlightWash(on: page, theme: theme)
                let behind = AppTheme.mix(paper, wash.color, wash.alpha)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(ink, behind), 4.5, "text, \(what)")
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(paper, behind), ReaderAccent.standsOut(page), "the highlight itself, \(what)")
                // Selected words: the same color, solid at the ends and thin over the text (SelectionOverlayView).
                let mark = ReaderAccent.markHex(on: page, theme: theme)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(mark, paper), 4.5, "the mark, \(what)")
                let selected = AppTheme.mix(paper, mark, page.isDark ? 0.3 : 0.22)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(AppTheme.mix(ink, mark, page.isDark ? 0.3 : 0.22), selected), 4.5, "selected text, \(what)")
            }
        }
    }

    func testTheHighlightKeepsTheAccentsHue() {
        let sky = PageTheme(backdrop: .rain, accent: .sky, font: .sans)
        let rose = PageTheme(backdrop: .sunset, accent: .rose, font: .serif)
        for (name, page) in pages {
            for theme in [sky, rose] {
                let accent = AppTheme.toHsl(AppTheme.accentTone(theme, .night)).h
                XCTAssertEqual(AppTheme.toHsl(ReaderAccent.highlightWash(on: page, theme: theme).color).h, accent, accuracy: 0.03, name)
            }
            XCTAssertNotEqual(ReaderAccent.highlight(on: page, theme: sky), ReaderAccent.highlight(on: page, theme: rose), name)
            XCTAssertNotEqual(ReaderAccent.mark(on: page, theme: sky), ReaderAccent.mark(on: page, theme: nil), name)
        }
    }
}

/// Where a selection falls on a page: its boxes, the letters under a point, and highlights.
@MainActor
final class PageSelectionTests: XCTestCase {
    private let pageSize = CGSize(width: 300, height: 400)

    private func makeLayout(_ body: String) throws -> ChapterLayout {
        let html = "<html xmlns:epub='http://www.idpf.org/2007/ops'><head><title>T</title></head><body>\(body)</body></html>"
        let dom = ChapterDOM(
            resource: EPUBResource(index: 0, href: "OEBPS/c.xhtml", mediaType: "application/xhtml+xml"),
            root: try XMLDocumentParser.parse(Data(html.utf8)),
            stylesheets: [],
            basePath: "OEBPS/c.xhtml"
        )
        let content = ChapterParser.parse(dom, resolver: StyleResolver(stylesheets: []), chapterIndex: 0)
        let typesetter = Typesetter(style: TextStyle(), theme: .paper, fonts: FontRegistry(document: nil), images: nil)
        return ChapterLayout.layout(typesetter.typeset(content, contentSize: pageSize), pageSize: pageSize)
    }

    private func makePage(_ layout: ChapterLayout, page: Int = 0) -> PageViewController {
        let controller = PageViewController(layout: layout, ref: PageRef(chapter: 0, page: page), theme: .paper, footer: "", insets: .zero)
        controller.prepare(size: pageSize)
        return controller
    }

    private func rendered(_ words: String, in layout: ChapterLayout) -> NSRange {
        (layout.text.attributed.string as NSString).range(of: words)
    }

    private let prose = "The quick brown fox jumps over the lazy dog and then keeps running through the long grass until the evening comes."

    func testASelectionIsBoxedLineByLine() throws {
        let layout = try makeLayout("<p>\(prose)</p>")
        let page = makePage(layout)
        // One word: one box, as wide as a word and as tall as its letters.
        let word = page.textRects(forRendered: rendered("brown", in: layout))
        XCTAssertEqual(word.count, 1)
        XCTAssertGreaterThan(word[0].width, 15)
        XCTAssertLessThan(word[0].width, 90)
        XCTAssertGreaterThan(word[0].height, 8)
        XCTAssertLessThan(word[0].height, 40)
        // The whole paragraph wraps: one box per line, top to bottom, inside the page.
        let all = page.textRects(forRendered: page.renderedRange)
        XCTAssertGreaterThan(all.count, 2)
        for (above, below) in zip(all, all.dropFirst()) { XCTAssertLessThan(above.midY, below.minY + 1) }
        for box in all { XCTAssertTrue(page.view.bounds.insetBy(dx: -1, dy: -1).contains(box), "\(box)") }
        // Nothing for text that isn't on this page.
        XCTAssertTrue(page.textRects(forRendered: NSRange(location: 5000, length: 10)).isEmpty)
    }

    func testAPointFindsTheGapBetweenLettersAndTheWord() throws {
        let layout = try makeLayout("<p>\(prose)</p>")
        let page = makePage(layout)
        let fox = rendered("fox", in: layout)
        let box = try XCTUnwrap(page.textRects(forRendered: fox).first)
        // Just inside either end of the word: the gap at that end.
        XCTAssertEqual(page.insertionIndex(at: CGPoint(x: box.minX + 0.5, y: box.midY)), fox.location)
        XCTAssertEqual(page.insertionIndex(at: CGPoint(x: box.maxX - 0.5, y: box.midY)), NSMaxRange(fox))
        XCTAssertEqual(page.wordRange(near: CGPoint(x: box.midX, y: box.midY)), fox)
        let hit = try XCTUnwrap(page.wordHit(at: CGPoint(x: box.midX, y: box.midY)))
        XCTAssertEqual(hit.rendered, fox)
        XCTAssertEqual(hit.picked.word, "fox")
        // Above the text is the start of the page; below it, the end.
        let shown = page.renderedRange
        XCTAssertEqual(page.insertionIndex(at: CGPoint(x: 150, y: -30)), shown.location)
        XCTAssertEqual(page.insertionIndex(at: CGPoint(x: 150, y: 399)), NSMaxRange(shown))
        XCTAssertEqual(page.wordRange(near: CGPoint(x: 150, y: 399)), NSRange(location: NSMaxRange(shown), length: 0))
    }

    /// A chapter with a forced page break is laid out as two storages; offsets on the
    /// second page must still be offsets in the chapter.
    func testOffsetsOnAPageAfterAForcedBreak() throws {
        let layout = try makeLayout("<p>First page words here.</p><h2 style='page-break-before: always'>Second</h2><p>The fearless creature spoke.</p>")
        XCTAssertEqual(layout.pageCount, 2)
        XCTAssertGreaterThan(layout.storageStart(ofPage: 1), 0)
        XCTAssertEqual(layout.storageStart(ofPage: 1), layout.range(ofPage: 1).location)
        let page = makePage(layout, page: 1)
        let fearless = rendered("fearless", in: layout)
        XCTAssertTrue(NSLocationInRange(fearless.location, page.renderedRange))
        let box = try XCTUnwrap(page.textRects(forRendered: fearless).first)
        let hit = try XCTUnwrap(page.wordHit(at: CGPoint(x: box.midX, y: box.midY)))
        XCTAssertEqual(hit.rendered, fearless)
        XCTAssertEqual(hit.picked.word, "fearless")
        // The saved position is in the chapter's canonical text, not the page's.
        let canonical = layout.text.offsetMap.canonical(fromRendered: fearless.location)
        XCTAssertEqual(hit.picked.offset, canonical)
        XCTAssertGreaterThan(canonical, 20)
        XCTAssertEqual(page.pickedWord(atRendered: fearless.location + 2)?.word, "fearless")
        XCTAssertEqual(page.insertionIndex(at: CGPoint(x: box.minX + 0.5, y: box.midY)), fearless.location)
    }

    func testHighlightsAreDrawnOnTheirPageAndFoundUnderAFinger() throws {
        let layout = try makeLayout("<p>\(prose)</p>")
        let page = makePage(layout)
        let words = rendered("lazy dog", in: layout)
        let map = layout.text.offsetMap
        let start = map.canonical(fromRendered: words.location)
        let span = HighlightSpan(id: UUID(), range: NSRange(location: start, length: words.length), colour: .yellow)
        XCTAssertEqual(try yellowPixels(in: page), 0)

        page.setHighlights([span, HighlightSpan(id: UUID(), range: NSRange(location: 90_000, length: 4), colour: .blue)])
        XCTAssertEqual(page.highlights.map(\.id), [span.id], "only highlights on this page are kept")
        XCTAssertEqual(page.highlights.first?.range, words)
        XCTAssertGreaterThan(try yellowPixels(in: page), 100)

        let box = try XCTUnwrap(page.textRects(forRendered: words).first)
        XCTAssertEqual(page.highlight(at: CGPoint(x: box.midX, y: box.midY))?.id, span.id)
        let elsewhere = try XCTUnwrap(page.textRects(forRendered: rendered("quick", in: layout)).first)
        XCTAssertNil(page.highlight(at: CGPoint(x: elsewhere.midX, y: elsewhere.midY)))

        page.setHighlights([])
        XCTAssertEqual(try yellowPixels(in: page), 0)
    }

    /// Pixels that are clearly yellow (the highlight's wash over white).
    private func yellowPixels(in page: PageViewController) throws -> Int {
        let view = try XCTUnwrap(page.pageView)
        view.layer.displayIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(view.bounds)
            view.layer.render(in: context.cgContext)
        }
        let cg = try XCTUnwrap(image.cgImage)
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let bitmap = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        var total = 0
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i] > 220 && pixels[i + 1] > 190 && pixels[i + 2] < 190 { total += 1 }
        return total
    }
}

@MainActor
final class HighlightStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func highlight(_ chapter: Int, _ offset: Int, _ length: Int, colour: HighlightColour = .yellow) -> Annotation {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return Annotation(
            id: UUID(), kind: .highlight, position: Position(index: chapter, offset: offset), length: length,
            colour: colour.rawValue, excerpt: "some words", note: nil, chapterTitle: "One", createdAt: now, updatedAt: now
        )
    }

    func testHighlightsPersistInReadingOrderApartFromBookmarks() {
        let store = AnnotationStore(bookKey: "k", directory: directory)
        let later = highlight(3, 10, 5)
        let earlier = highlight(1, 40, 8, colour: .blue)
        store.add(later)
        store.add(earlier)
        let reopened = AnnotationStore(bookKey: "k", directory: directory)
        XCTAssertEqual(reopened.highlights.map(\.id), [earlier.id, later.id])
        XCTAssertEqual(reopened.highlights(inChapter: 1).map(\.colour), ["blue"])
        XCTAssertTrue(reopened.bookmarks.isEmpty)
        XCTAssertTrue(reopened.words.isEmpty)
    }

    func testRecolouringAndMerging() {
        let store = AnnotationStore(bookKey: "k", directory: directory)
        let a = highlight(1, 0, 10)
        let b = highlight(1, 20, 10)
        store.add(a)
        store.add(b)
        store.update(id: a.id) { $0.colour = HighlightColour.pink.rawValue }
        XCTAssertEqual(AnnotationStore(bookKey: "k", directory: directory).highlights.first?.colour, "pink")

        let whole = highlight(1, 0, 30, colour: .green)
        store.replace(ids: [a.id, b.id], with: whole)
        let reopened = AnnotationStore(bookKey: "k", directory: directory)
        XCTAssertEqual(reopened.highlights.map(\.id), [whole.id])
        XCTAssertEqual(reopened.highlights.first?.length, 30)
    }

    // MARK: - Highlight as a toggle

    private let text = "over the angel, a devotion he\u{2019}s only ever heard" as NSString

    private func marked(_ words: String, note: String? = nil, colour: HighlightColour = .yellow) -> Annotation {
        let range = text.range(of: words)
        var mark = highlight(1, range.location, range.length, colour: colour)
        mark.excerpt = words
        mark.note = note
        return mark
    }

    private func covers(_ words: String, _ marks: [Annotation]) -> Bool {
        HighlightEdit.covers(text.range(of: words), with: marks.map(HighlightEdit.range(of:)), in: text)
    }

    func testOnlyWordsThatAreAllHighlightedCountAsHighlighted() {
        XCTAssertFalse(covers("the angel", []))
        XCTAssertFalse(covers("the angel", [marked("devotion")]))
        XCTAssertFalse(covers("the angel", [marked("angel")]), "a mix is highlighted, not cleared")
        XCTAssertTrue(covers("the angel", [marked("the angel")]))
        XCTAssertTrue(covers("angel", [marked("over the angel, a devotion")]), "part of a longer one")
        XCTAssertTrue(covers("the angel, a", [marked("the angel"), marked("a devotion")]), "two side by side")
        XCTAssertTrue(covers("angel, ", [marked("angel")]), "a comma and a space are not words")
        XCTAssertFalse(covers(", ", [marked("angel")]))
    }

    func testClearingAWholeHighlightRemovesIt() {
        let mark = marked("the angel")
        let change = HighlightEdit.clear(text.range(of: "the angel,"), from: [mark, marked("devotion")], in: text)
        XCTAssertEqual(change, HighlightEdit.Change(removed: [mark]))
        XCTAssertFalse(change.losesNote)
        XCTAssertTrue(HighlightEdit.clear(text.range(of: "the angel"), from: [marked("angel", note: "Who?")], in: text).losesNote)
    }

    func testClearingPartOfAHighlightKeepsTheRestAndItsNote() {
        let mark = marked("over the angel, a devotion", note: "Who?", colour: .pink)
        let store = AnnotationStore(bookKey: "k", directory: directory)
        store.add(mark)
        let change = HighlightEdit.clear(text.range(of: "angel"), from: store.highlights, in: text)
        XCTAssertFalse(change.losesNote)
        store.apply(change)

        let left = AnnotationStore(bookKey: "k", directory: directory).highlights
        XCTAssertEqual(left.map(\.excerpt), ["over the", "a devotion"])
        XCTAssertEqual(left.map { text.substring(with: HighlightEdit.range(of: $0)) }, ["over the", "a devotion"])
        XCTAssertEqual(left.map(\.note), ["Who?", nil])
        XCTAssertEqual(left.map(\.colour), ["pink", "pink"])
        XCTAssertEqual(left.first?.id, mark.id)

        // The start taken off: the rest is the same highlight, note and all.
        let end = HighlightEdit.clear(text.range(of: "over the angel"), from: [mark], in: text)
        XCTAssertEqual(end.changed.map(\.excerpt), ["a devotion"])
        XCTAssertEqual(end.changed.map(\.note), ["Who?"])
        XCTAssertTrue(end.added.isEmpty && end.removed.isEmpty)
    }

    func testClearingAcrossTwoHighlightsTrimsBoth() {
        let change = HighlightEdit.clear(text.range(of: "angel, a"), from: [marked("the angel"), marked("a devotion")], in: text)
        XCTAssertEqual(change.changed.map(\.excerpt), ["the", "devotion"])
    }

    func testHighlightsThatBecomeOneKeepTheirNotes() {
        XCTAssertEqual(HighlightEdit.note(joining: [marked("devotion", note: "Two"), marked("the angel", note: "One"), marked("over")]), "One\n\nTwo")
        XCTAssertNil(HighlightEdit.note(joining: [marked("over")]))
    }

    func testDraggingAHighlightsEndsMovesIt() {
        let mark = marked("the angel", note: "Who?", colour: .pink)
        let next = marked("devotion", note: "Two")
        let shorter = HighlightEdit.resize(mark, to: text.range(of: "angel"), words: "angel", among: [mark, next], in: text)
        XCTAssertEqual(shorter.changed.map(\.excerpt), ["angel"])
        XCTAssertEqual(shorter.changed.first?.note, "Who?")
        XCTAssertTrue(shorter.removed.isEmpty)

        // Dragged into another highlight, it takes that one in.
        let longer = HighlightEdit.resize(mark, to: text.range(of: "the angel, a dev"), words: "the angel, a dev", among: [mark, next], in: text)
        XCTAssertEqual(longer.changed.map(\.excerpt), ["the angel, a devotion"])
        XCTAssertEqual(longer.changed.map(HighlightEdit.range(of:)), [text.range(of: "the angel, a devotion")])
        XCTAssertEqual(longer.changed.first?.note, "Who?\n\nTwo")
        XCTAssertEqual(longer.changed.first?.colour, "pink")
        XCTAssertEqual(longer.changed.first?.id, mark.id)
        XCTAssertEqual(longer.removed, [next])
    }
}
