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
