import UIKit
import XCTest
@testable import Aurora

final class AppleArtworkTests: XCTestCase {
    func testTitleMatchesWithSubtitlesAndArticles() {
        XCTAssertTrue(AppleArtwork.titleMatches("The Butcher's Masquerade: Dungeon Crawler Carl, Book 5", "The Butcher’s Masquerade"))
        XCTAssertTrue(AppleArtwork.titleMatches("Butcher's Masquerade", "The Butcher's Masquerade"))
        XCTAssertFalse(AppleArtwork.titleMatches("The Gate of the Feral Gods", "The Butcher's Masquerade"))
    }

    func testAuthorMatchesOnSurname() {
        XCTAssertTrue(AppleArtwork.authorMatches("Matt Dinniman & Jeff Hays", ["Matt Dinniman"]))
        XCTAssertFalse(AppleArtwork.authorMatches("Someone Else", ["Matt Dinniman"]))
    }

    func testLargeArtworkURL() {
        let small = "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/aa/bb/cover.jpg/100x100bb.jpg"
        XCTAssertEqual(AppleArtwork.largeArtworkURL(small)?.absoluteString,
                       "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/aa/bb/cover.jpg/2000x2000bb.jpg")
    }

    func testSamePictureNeedsSameArtShapeAndMoreDetail() {
        let cover = painted(CGSize(width: 330, height: 500), top: .systemGreen, bottom: .black)
        let big = painted(CGSize(width: 1250, height: 2000), top: .systemGreen, bottom: .black)
        XCTAssertTrue(AppleArtwork.isSamePicture(big, as: cover))
        // A different design.
        XCTAssertFalse(AppleArtwork.isSamePicture(painted(CGSize(width: 1250, height: 2000), top: .systemPink, bottom: .white), as: cover))
        // A square audiobook version.
        XCTAssertFalse(AppleArtwork.isSamePicture(painted(CGSize(width: 2000, height: 2000), top: .systemGreen, bottom: .black), as: cover))
        // Not bigger.
        XCTAssertFalse(AppleArtwork.isSamePicture(cover, as: big))
    }

    private func painted(_ size: CGSize, top: UIColor, bottom: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            top.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height / 2))
            bottom.setFill()
            ctx.fill(CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2))
            UIColor.yellow.setFill()
            ctx.fill(CGRect(x: size.width * 0.6, y: size.height * 0.6, width: size.width * 0.3, height: size.height * 0.2))
        }
    }
}
