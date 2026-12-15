import UIKit
import XCTest
@testable import Aurora

/// Serif headings: unchanged up to the largest standard size, never smaller than body text
/// at accessibility sizes.
final class DisplayTypeTests: XCTestCase {
    private let sizes: [CGFloat] = [20, 24, 36, 38]

    private func body(_ category: UIContentSizeCategory) -> CGFloat {
        UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)).pointSize
    }

    private func oldRule(_ size: CGFloat, _ category: UIContentSizeCategory) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        return min(UIFontMetrics(forTextStyle: .title3).scaledValue(for: size, compatibleWith: traits), size * 1.5)
    }

    func testDefaultSizeIsTheDesignSize() {
        for size in sizes {
            XCTAssertEqual(Theme.scaledDisplaySize(size, category: .large), size, accuracy: 0.01)
        }
    }

    func testStandardSizesMatchTheEarlierRule() {
        for category: UIContentSizeCategory in [.extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge] {
            for size in sizes {
                XCTAssertEqual(Theme.scaledDisplaySize(size, category: category), oldRule(size, category), accuracy: 0.01, "\(size) at \(category.rawValue)")
            }
        }
    }

    func testPinnedValues() {
        // Default and the largest standard size: the 1.5x rule, as before.
        XCTAssertEqual(Theme.scaledDisplaySize(20, category: .extraExtraExtraLarge), oldRule(20, .extraExtraExtraLarge), accuracy: 0.01)
        XCTAssertEqual(Theme.scaledDisplaySize(38, category: .extraExtraExtraLarge), oldRule(38, .extraExtraExtraLarge), accuracy: 0.01)
        // The largest accessibility size: big headings stop at 1.15x the body size.
        let ax5 = body(.accessibilityExtraExtraExtraLarge)
        for size: CGFloat in [36, 38] {
            XCTAssertEqual(Theme.scaledDisplaySize(size, category: .accessibilityExtraExtraExtraLarge), ax5 * 1.15, accuracy: 0.01)
        }
    }

    func testHeadingsAreNeverSmallerThanBodyAtAccessibilitySizes() {
        let categories: [UIContentSizeCategory] = [
            .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
            .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
        ]
        for category in categories {
            for size in sizes {
                XCTAssertGreaterThanOrEqual(Theme.scaledDisplaySize(size, category: category), body(category), "\(size) at \(category.rawValue)")
            }
        }
    }
}
