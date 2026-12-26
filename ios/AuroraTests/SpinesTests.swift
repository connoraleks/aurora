import XCTest
@testable import Aurora

/// The Spines view's rules, checked against what the website works out for the same books
/// (src/domain/spines.ts; numbers from running it).
final class SpinesTests: XCTestCase {
    func testHashMatchesTheWebsite() {
        XCTAssertEqual(Spines.hash("Dune"), 0.24475401715486172, accuracy: 1e-12)
        XCTAssertEqual(Spines.hash("The Hitchhiker’s Guide to the Galaxy"), 0.12501684183371645, accuracy: 1e-12)
        XCTAssertEqual(Spines.hash("Piranesi"), 0.41182782929666056, accuracy: 1e-12)
    }

    /// A layout in a line, to compare with the website's.
    private func told(_ l: Spines.Layout) -> String {
        func n(_ v: Double) -> String { String(format: "%.4f", v) }
        let author = l.author.map { "\($0.text) \(n($0.size))\($0.across ? " across" : "")" } ?? "no author"
        return "\(n(l.width)) x \(n(l.height)) \(l.style.rawValue) \(l.binding.rawValue), \(l.title.lines.joined(separator: " / ")) \(n(l.title.size)), \(author)"
    }

    func testLayoutsMatchTheWebsite() {
        XCTAssertEqual(told(Spines.layout(title: "Dune", author: "Frank Herbert", pages: 600, genre: "science-fiction")),
                       "0.2309 x 0.8943 tech jacket, Dune 0.0943, Herbert 0.0470")
        XCTAssertEqual(told(Spines.layout(title: "The Hitchhiker’s Guide to the Galaxy", author: "Douglas Adams", pages: 216, genre: "humor")),
                       "0.1100 x 0.8775 rounded block, The Hitchhiker's / Guide to the Galaxy 0.0442, no author")
        XCTAssertEqual(told(Spines.layout(title: "The Name of the Wind", author: "Patrick Rothfuss", pages: 662, genre: "fantasy")),
                       "0.2538 x 0.9706 engraved label, The Name of / the Wind 0.0574, Rothfuss 0.0385")
        XCTAssertEqual(told(Spines.layout(title: "It", author: "Stephen King", pages: 1184, genre: "horror")),
                       "0.3600 x 0.8988 condensed jacket, It 0.1150, King 0.0470")
        XCTAssertEqual(told(Spines.layout(title: "Piranesi", author: "Susanna Clarke", pages: 272, genre: nil)),
                       "0.1101 x 0.9177 plain stripe, Piranesi 0.0485, no author")
        XCTAssertEqual(told(Spines.layout(title: "The Waste Lands", author: "Stephen King", pages: 566, genre: "fantasy", series: "darktower")),
                       "0.2184 x 0.9124 engraved bands, The Waste / Lands 0.0588, King 0.0470 across")
    }

    /// Everything stands on the spine, in its place, on every binding.
    func testMarksAndLetteringStayOnTheSpine() {
        for binding in Spines.Binding.allCases {
            for (width, author) in [(0.11, 0.0), (0.2, 0.2), (0.36, 0.25)] {
                for long in [false, true] where !long || author == 0 {
                    let frame = Spines.frame(binding, width: width, height: 0.86, author: author, long: long)
                    for box in frame.marks.map(\.box) + [frame.title] + [frame.author].compactMap({ $0 }) {
                        XCTAssertGreaterThanOrEqual(min(box.x, box.y), 0, "\(binding)")
                        XCTAssertLessThanOrEqual(box.x + box.w, width + 0.0001, "\(binding)")
                        XCTAssertLessThanOrEqual(box.y + box.h, 0.8601, "\(binding)")
                        XCTAssertGreaterThan(min(box.w, box.h), 0, "\(binding)")
                    }
                }
            }
        }
    }

    func testBooksOfASeriesMatch() {
        let titles = ["The Gunslinger", "The Drawing of the Three", "The Waste Lands", "Wizard and Glass"]
        let layouts = titles.map { Spines.layout(title: $0, author: "Stephen King", pages: 200 + 150 * $0.count, genre: "fantasy", series: "darktower") }
        XCTAssertEqual(Set(layouts.map(\.binding)), [.bands])
        XCTAssertEqual(Set(layouts.map(\.height)).count, 1)
        // On their own they'd each have a height of their own.
        XCTAssertEqual(Set(titles.map { Spines.layout(title: $0, author: nil, pages: 300, genre: "fantasy").height }).count, 4)
    }

    /// Colors as a press would print them, from the website's own answers.
    func testPaintMatchesTheWebsite() {
        func paint(_ base: String, _ accent: String, _ ink: String) -> [String] {
            let p = Spines.paint(.init(base: base, accent: accent, ink: ink))
            return [p.base, p.accent, p.ink, p.plate, p.plateInk, p.paper, p.paperInk]
        }
        XCTAssertEqual(paint("#010101", "#f1f703", "#f1f703"), ["#181814", "#d0d42b", "#d0d42b", "#d0d42b", "#1b1a1f", "#ece2b8", "#1b1a1f"])
        XCTAssertEqual(paint("#02ea02", "#b5b8b6", "#1b1a1f"), ["#359635", "#7d7e7e", "#18161a", "#8d8d8d", "#1b1a1f", "#e4d9c1", "#1b1a1f"])
        XCTAssertEqual(paint("#fbeec9", "#0d0908", "#0d0908"), ["#f6ecce", "#0d0908", "#0d0908", "#0d0908", "#f4ebdd", "#45423a", "#f4ebdd"])
    }

    func testPagesAndLimits() {
        XCTAssertEqual(Spines.pages(500, 300), 500)
        XCTAssertEqual(Spines.pages(nil, 300), 300)
        XCTAssertEqual(Spines.pages(0, nil), 320)
        XCTAssertEqual(Spines.width(pages: 10), Spines.minWidth)
        XCTAssertEqual(Spines.width(pages: 4000), Spines.maxWidth)
    }

    func testFallbackAndChecking() {
        XCTAssertEqual(Spines.fallback(title: "Piranesi"), Spines.fallback(title: "Piranesi"))
        XCTAssertNil(Spines.checked(.init(base: "red", accent: "#000000", ink: "#ffffff")))
        XCTAssertEqual(Spines.checked(.init(base: "#18285A", accent: "#ebc83c", ink: "#ebc83c"))?.base, "#18285a")
    }

    func testEveryFontIsBundled() {
        for style in Spines.Style.allCases {
            guard let name = Spines.types[style]?.font else { continue }
            XCTAssertNotNil(UIFont(name: name, size: 12), name)
        }
    }

    private static let sample = Spines.Palette(base: "#18285a", accent: "#ebc83c", ink: "#ebc83c")

    /// The Library's ask is canceled when the shelf reloads and a second one follows straight
    /// away: the colors still arrive, from one request.
    @MainActor func testColorsArriveWhenTheShelfReloadsMidAsk() async {
        let colors = SpineColors()
        var asks = 0
        let ask: @MainActor () async throws -> SpineColors.Answer = {
            asks += 1
            try await Task.sleep(for: .milliseconds(100))
            return (["https://a/1.jpg": Self.sample], 0)
        }
        let first = Task { await colors.load(user: nil, ask: ask) }
        try? await Task.sleep(for: .milliseconds(20))
        first.cancel()
        await colors.load(user: nil, ask: ask)
        XCTAssertEqual(colors.palettes.count, 1)
        XCTAssertEqual(asks, 1)
    }

    /// A failed ask is tried again on the next reload; a big shelf asks until nothing is
    /// pending; then it leaves the website alone.
    @MainActor func testColorsRetryAfterFailingAndStopWhenComplete() async {
        let colors = SpineColors()
        var asks = 0
        let ask: @MainActor () async throws -> SpineColors.Answer = {
            asks += 1
            if asks == 1 { throw URLError(.badServerResponse) }
            return (["https://a/\(asks).jpg": Self.sample], asks == 2 ? 5 : 0)
        }
        await colors.load(user: nil, pause: .zero, ask: ask)
        XCTAssertTrue(colors.palettes.isEmpty)
        await colors.load(user: nil, pause: .zero, ask: ask)
        XCTAssertEqual(asks, 3)
        XCTAssertEqual(colors.palettes.count, 2)
        await colors.load(user: nil, pause: .zero, ask: ask)
        XCTAssertEqual(asks, 3)
    }
}
