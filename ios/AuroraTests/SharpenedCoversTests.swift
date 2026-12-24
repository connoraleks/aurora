import XCTest
@testable import Aurora

/// Each sharpening pass writes about 69 MB of temporary files (iOS logged 1 GB in 8 minutes on
/// 2026-12-23), so a cover is sharpened once and kept, and never for a blurred glow.
final class SharpenedCoversTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("sharpened-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func picture(_ width: Int, _ height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// A store in `folder` whose sharpener counts its passes and answers 4x the size.
    private func store(_ passes: Passes, limit: Int = 100_000_000) -> SharpenedCovers {
        let big = picture(1332, 2000)
        return SharpenedCovers(directory: folder.appendingPathComponent("kept", isDirectory: true), byteLimit: limit) { _ in
            await passes.add()
            return big
        }
    }

    /// A small cover on disk, loaded through CoverImages like any remote one.
    private func smallCover() throws -> URL {
        let url = folder.appendingPathComponent("\(UUID().uuidString).jpg")
        try XCTUnwrap(picture(333, 500).jpegData(compressionQuality: 0.9)).write(to: url)
        return url
    }

    func testBackdropGlowIsNeverSharpened() async throws {
        let passes = Passes()
        let image = await CoverLoader.image(for: try smallCover(), sharpened: store(passes))
        XCTAssertEqual(image?.cgImage?.height, 500)
        let count = await passes.count
        XCTAssertEqual(count, 0)
    }

    func testBigDisplayIsSharpened() async throws {
        let passes = Passes()
        let image = await CoverImages.image(for: try smallCover(), maxPixels: 900, sharpened: store(passes))
        XCTAssertEqual(image?.cgImage?.height, 900)
        let count = await passes.count
        XCTAssertEqual(count, 1)
    }

    func testSharpenedCoverIsKeptForTheNextLaunch() async throws {
        let passes = Passes()
        let cover = URL(string: "https://example.com/a.jpg")!
        _ = await store(passes).image(for: cover, small: picture(333, 500))
        let again = await store(passes).image(for: cover, small: picture(333, 500))
        XCTAssertEqual(again?.cgImage?.height, 2000)
        let count = await passes.count
        XCTAssertEqual(count, 1)
    }

    func testTwoScreensAskingAtOnceShareOnePass() async throws {
        let passes = Passes()
        let covers = store(passes)
        let cover = URL(string: "https://example.com/a.jpg")!
        let small = picture(333, 500)
        async let first = covers.image(for: cover, small: small)
        async let second = covers.image(for: cover, small: small)
        let both = await [first, second]
        XCTAssertEqual(both.compactMap { $0 }.count, 2)
        let count = await passes.count
        XCTAssertEqual(count, 1)
    }

    func testEachCoverKeepsItsOwnPicture() async throws {
        let passes = Passes()
        let covers = store(passes)
        _ = await covers.image(for: URL(string: "https://example.com/a.jpg")!, small: picture(333, 500))
        _ = await covers.image(for: URL(string: "https://example.com/b.jpg")!, small: picture(333, 500))
        let count = await passes.count
        XCTAssertEqual(count, 2)
    }

    func testAFailedPassIsNotKept() async throws {
        let passes = Passes()
        let cover = URL(string: "https://example.com/a.jpg")!
        let failing = SharpenedCovers(directory: folder.appendingPathComponent("kept", isDirectory: true)) { _ in nil }
        let none = await failing.image(for: cover, small: picture(333, 500))
        XCTAssertNil(none)
        let later = await store(passes).image(for: cover, small: picture(333, 500))
        XCTAssertNotNil(later)
    }

    func testOldestPicturesGoWhenTheFolderIsFull() async throws {
        let passes = Passes()
        let one = try XCTUnwrap(picture(1332, 2000).jpegData(compressionQuality: 0.9)).count
        let covers = store(passes, limit: one * 5 / 2) // room for two
        for name in ["a", "b", "c"] {
            _ = await covers.image(for: URL(string: "https://example.com/\(name).jpg")!, small: picture(333, 500))
            try await Task.sleep(for: .milliseconds(20))
        }
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("kept").path)
        XCTAssertEqual(kept.count, 2)
        // The newest is still there; the first one is sharpened again.
        _ = await covers.image(for: URL(string: "https://example.com/c.jpg")!, small: picture(333, 500))
        var count = await passes.count
        XCTAssertEqual(count, 3)
        _ = await covers.image(for: URL(string: "https://example.com/a.jpg")!, small: picture(333, 500))
        count = await passes.count
        XCTAssertEqual(count, 4)
    }
}

private actor Passes {
    private(set) var count = 0
    func add() { count += 1 }
}
