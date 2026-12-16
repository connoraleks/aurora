import SwiftUI
import XCTest
@testable import Aurora

final class IconMetricsTests: XCTestCase {
    /// The folded Duo: the rail's foot at 644pt, four tabs.
    private let railBottom: CGFloat = 644

    /// Either size keeps every target at 44pt or more.
    func testTargetsAreAtLeast44() {
        for size in IconSize.allCases {
            for target in IconMetrics(size).targets { XCTAssertGreaterThanOrEqual(target, 44, "\(size)") }
        }
    }

    /// The account's copy: standard unless saved, sent with the other appearance settings,
    /// and an icon size this app doesn't know reads as standard.
    func testIconSizeIsAnAccountSetting() throws {
        XCTAssertEqual(AccountSettings.defaults.iconSize, "standard")
        let saved = try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper","icon_size":"large"}"#.utf8))
        XCTAssertEqual(saved.iconSize, "large")
        XCTAssertEqual(try JSONDecoder().decode(AccountSettings.self, from: Data(#"{"theme":"paper"}"#.utf8)).iconSize, "standard")
        let sent = try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any]
        XCTAssertEqual(sent?["icon_size"] as? String, "large")
        XCTAssertEqual(IconSize(rawValue: "huge") ?? .standard, .standard)
        // The same words as the website.
        XCTAssertEqual(IconSize.allCases.map(\.label), ["Standard", "Large"])
    }

    func testLargeIsBiggerAndFitsTheColumn() {
        let s = IconMetrics.standard, l = IconMetrics.large
        XCTAssertGreaterThan(l.railTab, s.railTab)
        XCTAssertGreaterThan(l.railIcon, s.railIcon)
        XCTAssertGreaterThan(l.inPageGlyph, s.inPageGlyph)
        // The folded column gives the rail 72pt (84 less 12).
        XCTAssertLessThanOrEqual(l.railWidth, 72)
        XCTAssertNil(s.toolbarGlyph, "standard leaves the system's toolbar glyphs alone")
    }

    /// Four column buttons end at 378: the large rail (240pt) fits untouched.
    func testLargeRailFitsBesideFourButtons() {
        let fit = DuoTabRailLayout.fit(toolbarBottom: 378, railBottom: railBottom, tabs: 4, metrics: .large)
        XCTAssertEqual(fit, .natural(.large))
        XCTAssertEqual(fit.height(tabs: 4), 240)
    }

    /// With a Live Activity (+60) the large rail shortens like the standard one, labels kept,
    /// and still keeps 8pt clear.
    func testLargeRailMakesRoomForALiveActivity() {
        let fit = DuoTabRailLayout.fit(toolbarBottom: 438, railBottom: railBottom, tabs: 4, metrics: .large)
        XCTAssertEqual(fit, DuoTabRailLayout.Fit(tabHeight: 47, padding: 4, showsLabels: true))
        XCTAssertLessThanOrEqual(fit.height(tabs: 4), railBottom - 438 - DuoTabRailLayout.toolbarGap)
    }

    /// However crowded, a tab never drops under 44pt.
    func testLargeRailNeverUnder44() {
        for bottom in stride(from: CGFloat(300), through: 600, by: 10) {
            let fit = DuoTabRailLayout.fit(toolbarBottom: bottom, railBottom: railBottom, tabs: 4, metrics: .large)
            XCTAssertGreaterThanOrEqual(fit.tabHeight, 44)
        }
    }
}
