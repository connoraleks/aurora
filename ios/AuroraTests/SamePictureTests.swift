import UIKit
import XCTest
@testable import Aurora

final class SamePictureTests: XCTestCase {
    func testSamePictureNeedsSameArtShapeAndMoreDetail() {
        let cover = painted(CGSize(width: 330, height: 500), top: .systemGreen, bottom: .black)
        let big = painted(CGSize(width: 1250, height: 2000), top: .systemGreen, bottom: .black)
        XCTAssertTrue(SamePicture.isSame(big, as: cover))
        // A different design.
        XCTAssertFalse(SamePicture.isSame(painted(CGSize(width: 1250, height: 2000), top: .systemPink, bottom: .white), as: cover))
        // A square audiobook version.
        XCTAssertFalse(SamePicture.isSame(painted(CGSize(width: 2000, height: 2000), top: .systemGreen, bottom: .black), as: cover))
        // Not bigger.
        XCTAssertFalse(SamePicture.isSame(cover, as: big))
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
