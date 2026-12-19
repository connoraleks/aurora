import XCTest
@testable import Aurora

final class LargeCoverArtTests: XCTestCase {
    func testOnlyBigOpenLibraryCoversAskForLargeArt() {
        let ol = URL(string: "https://covers.openlibrary.org/b/id/12455001-L.jpg")!
        XCTAssertTrue(LargeCoverArt.wantsLarge(ol, maxPixels: 2400))
        XCTAssertFalse(LargeCoverArt.wantsLarge(ol, maxPixels: 540))
        XCTAssertFalse(LargeCoverArt.wantsLarge(URL(string: "https://covers.openlibrary.org/b/id/1-M.jpg")!, maxPixels: 2400))
        XCTAssertFalse(LargeCoverArt.wantsLarge(URL(string: "https://assets.hardcover.app/edition/1/a.jpg")!, maxPixels: 2400))
    }

    func testRemembersAnswersAndRetriesFailures() async {
        let art = LargeCoverArt(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let small = URL(string: "https://covers.openlibrary.org/b/id/424242-L.jpg")!
        let large = URL(string: "https://covers.openlibrary.org/b/id/424242.jpg")!
        let calls = Counter()
        await art.connect { _ in await calls.bump() == 1 ? nil : large }
        let first = await art.url(for: small)
        XCTAssertEqual(first, small) // failed: keep the -L copy
        let second = await art.url(for: small)
        XCTAssertEqual(second, large)
        let third = await art.url(for: small)
        XCTAssertEqual(third, large)
        let count = await calls.value
        XCTAssertEqual(count, 2)
    }
}

private actor Counter {
    var value = 0
    func bump() -> Int {
        value += 1
        return value
    }
}

final class CoverUpscalerTests: XCTestCase {
    func testOnlySmallCoversDrawnBigAreUpscaled() {
        XCTAssertTrue(CoverUpscaler.shouldUpscale(pixelHeight: 500, maxPixels: 2400))
        XCTAssertFalse(CoverUpscaler.shouldUpscale(pixelHeight: 500, maxPixels: 540)) // a shelf tile
        XCTAssertFalse(CoverUpscaler.shouldUpscale(pixelHeight: 1500, maxPixels: 2400)) // already big
        XCTAssertFalse(CoverUpscaler.shouldUpscale(pixelHeight: 0, maxPixels: 2400))
    }

    func testFitShrinksOnlyWhenTooBig() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 1324, height: 2000), format: format).image { _ in }
        let fitted = CoverImages.fit(big, maxPixels: 1000)
        XCTAssertEqual(fitted.cgImage?.height, 1000)
        XCTAssertEqual(fitted.cgImage?.width, 662)
        XCTAssertTrue(CoverImages.fit(fitted, maxPixels: 2000) === fitted)
    }
}

/// Opening the Library must not start a bigger-art lookup and a sharpening pass for every
/// cover in the grid (2026-12-15: 67 books, 66 lookups and about 39 sharpening passes at once).
final class CoverDetailTests: XCTestCase {
    private let openLibrary = URL(string: "https://covers.openlibrary.org/b/id/12455001-L.jpg")!

    func testCoverWithoutAStatedWidthIsNotABigDisplay() {
        // Library and profile bookcase tiles, stack tiles and the profile's top books take
        // the width their grid gives them.
        XCTAssertEqual(CoverImages.detail(forWidth: nil), .catalog)
        XCTAssertEqual(CoverImages.detail(forWidth: 172), .full)
    }

    func testGridTileNeverAsksForBiggerArtOrSharpening() {
        // What BookCoverView asks for when it has no width.
        let pixels = CoverImages.maxPixels(forWidth: nil)
        let detail = CoverImages.detail(forWidth: nil)
        XCTAssertFalse(CoverImages.usesLargeArt(openLibrary, maxPixels: pixels, detail: detail))
        // Open Library's -L copy is about 330x500.
        XCTAssertFalse(CoverImages.sharpens(pixelHeight: 500, maxPixels: pixels, detail: detail))
        XCTAssertFalse(CoverImages.sharpens(pixelHeight: 300, maxPixels: pixels, detail: detail))
    }

    func testBigDisplaysKeepBiggerArtAndSharpening() {
        // Home's big Continue reading cover (172 pt), the reader's full-screen cover, widgets.
        let hero = CoverImages.maxPixels(forWidth: 172)
        XCTAssertTrue(CoverImages.usesLargeArt(openLibrary, maxPixels: hero, detail: CoverImages.detail(forWidth: 172)))
        XCTAssertTrue(CoverImages.sharpens(pixelHeight: 500, maxPixels: hero, detail: .full))
        XCTAssertTrue(CoverImages.usesLargeArt(openLibrary, maxPixels: 2400, detail: .full))
        // The widget looks for real art elsewhere before sharpening.
        XCTAssertFalse(CoverImages.sharpens(pixelHeight: 500, maxPixels: 2400, detail: .full, upscale: false))
        // A small stated width was never a big display.
        XCTAssertFalse(CoverImages.usesLargeArt(openLibrary, maxPixels: CoverImages.maxPixels(forWidth: 110), detail: .full))
    }

    func testSquareArtIsShownWhole() {
        XCTAssertTrue(CoverFill.isSquare(CGSize(width: 2400, height: 2400)))   // audiobook art
        XCTAssertTrue(CoverFill.isSquare(CGSize(width: 500, height: 480)))
        XCTAssertFalse(CoverFill.isSquare(CGSize(width: 400, height: 600)))    // a book cover
        XCTAssertFalse(CoverFill.isSquare(CGSize(width: 1800, height: 1200)))  // a wraparound scan
        XCTAssertFalse(CoverFill.isSquare(.zero))
    }
}
