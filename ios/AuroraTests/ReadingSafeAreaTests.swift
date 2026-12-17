import UIKit
import XCTest
@testable import Aurora

final class ReadingSafeAreaTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "ReadingSafeAreaTests")
        defaults.removePersistentDomain(forName: "ReadingSafeAreaTests")
    }

    func testRemembersBySize() {
        let unfolded = CGSize(width: 951, height: 669)
        XCTAssertNil(ReadingSafeArea.remembered(for: unfolded, defaults: defaults))
        ReadingSafeArea.remember(UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0), for: unfolded, defaults: defaults)
        XCTAssertEqual(ReadingSafeArea.remembered(for: unfolded, defaults: defaults), UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0))
        // Another posture keeps its own.
        XCTAssertNil(ReadingSafeArea.remembered(for: CGSize(width: 466, height: 678), defaults: defaults))
    }

    func testLatestValueWins() {
        let size = CGSize(width: 669, height: 951)
        ReadingSafeArea.remember(UIEdgeInsets(top: 82, left: 0, bottom: 20, right: 0), for: size, defaults: defaults)
        ReadingSafeArea.remember(UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), for: size, defaults: defaults)
        XCTAssertEqual(ReadingSafeArea.remembered(for: size, defaults: defaults)?.top, 24)
    }

    func testSizesRoundToWholePoints() {
        ReadingSafeArea.remember(.zero, for: CGSize(width: 950.6, height: 669.2), defaults: defaults)
        XCTAssertEqual(ReadingSafeArea.remembered(for: CGSize(width: 951, height: 669), defaults: defaults), .zero)
    }
}
