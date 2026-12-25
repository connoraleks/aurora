import SwiftUI
import UIKit
import XCTest
@testable import Aurora

/// VoiceOver in the reader, Increase Contrast colours and what the stats charts say aloud.
@MainActor
final class AccessibilityTests: XCTestCase {
    // MARK: - The reader's page, for VoiceOver

    private final class Host: PageAccessibilityHost {
        var canTurn = true
        var turns: [Bool] = []
        var controlsShown = 0
        func accessibilityTurnPage(forward: Bool) -> Bool {
            guard canTurn else { return false }
            turns.append(forward)
            return true
        }

        func accessibilityShowControls() { controlsShown += 1 }
        func accessibilityOpenClubMark(_ id: UUID) {}
    }

    /// A page of plain text. The storage is returned too: the layout manager doesn't keep it alive.
    private func makePage(_ text: String) -> (view: PageTextView, storage: NSTextStorage) {
        let size = CGSize(width: 300, height: 400)
        let storage = NSTextStorage(string: text)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: size)
        manager.addTextContainer(container)
        return (PageTextView(manager: manager, container: container, size: size), storage)
    }

    func testThePageReadsItsTextAndAsksForTheNextPageAtItsEnd() {
        let page = makePage("Call me Ishmael.")
        XCTAssertTrue(page.view.isAccessibilityElement)
        XCTAssertEqual(page.view.accessibilityLabel, "Call me Ishmael.")
        XCTAssertTrue(page.view.accessibilityTraits.contains(.causesPageTurn))
        XCTAssertTrue(page.view.accessibilityTraits.contains(.staticText))
    }

    func testThreeFingerSwipesTurnThePage() {
        let page = makePage("Call me Ishmael.")
        let host = Host()
        page.view.accessibilityHost = host
        // Swiping left brings the next page in, as in Apple Books.
        XCTAssertTrue(page.view.accessibilityScroll(.left))
        XCTAssertTrue(page.view.accessibilityScroll(.right))
        XCTAssertTrue(page.view.accessibilityScroll(.next))
        XCTAssertTrue(page.view.accessibilityScroll(.previous))
        XCTAssertEqual(host.turns, [true, false, true, false])
        // Up and down are not page turns.
        XCTAssertFalse(page.view.accessibilityScroll(.up))
        XCTAssertFalse(page.view.accessibilityScroll(.down))
        XCTAssertEqual(host.turns.count, 4)
    }

    func testTheEndsOfTheBookSayThereIsNothingFurther() {
        let page = makePage("The end.")
        let host = Host()
        host.canTurn = false
        page.view.accessibilityHost = host
        // False makes VoiceOver play its boundary sound instead of pretending to turn.
        XCTAssertFalse(page.view.accessibilityScroll(.left))
        XCTAssertFalse(page.view.accessibilityScroll(.right))
    }

    func testThePageOffersTheTurnsAsActions() throws {
        let page = makePage("Call me Ishmael.")
        XCTAssertNil(page.view.accessibilityCustomActions, "No reader, no actions")
        XCTAssertFalse(page.view.accessibilityScroll(.left))

        let host = Host()
        page.view.accessibilityHost = host
        let actions = try XCTUnwrap(page.view.accessibilityCustomActions)
        XCTAssertEqual(actions.map(\.name), ["Next page", "Previous page", "Show reader controls"])
        for action in actions {
            XCTAssertEqual(action.actionHandler?(action), true)
        }
        XCTAssertEqual(host.turns, [true, false])
        XCTAssertEqual(host.controlsShown, 1)
    }

    // MARK: - Increase Contrast

    private func traits(dark: Bool, high: Bool) -> UITraitCollection {
        UITraitCollection { mutable in
            mutable.userInterfaceStyle = dark ? .dark : .light
            mutable.accessibilityContrast = high ? .high : .normal
        }
    }

    private func luminance(_ color: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let linear = [r, g, b].map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    /// `text` over `ground`, as a WCAG contrast ratio. `text` may be translucent.
    private func contrast(_ text: UIColor, on ground: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var gr: CGFloat = 0, gg: CGFloat = 0, gb: CGFloat = 0, ga: CGFloat = 0
        text.getRed(&r, green: &g, blue: &b, alpha: &a)
        ground.getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
        let mixed = UIColor(red: r * a + gr * (1 - a), green: g * a + gg * (1 - a), blue: b * a + gb * (1 - a), alpha: 1)
        let pair = [luminance(mixed), luminance(ground)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }

    func testDynamicColorPicksTheHighContrastValueOnlyWhenAskedTo() {
        let color = Theme.dynamicColor(light: .red, dark: .green, highContrastLight: .blue, highContrastDark: .white)
        XCTAssertEqual(color.resolvedColor(with: traits(dark: false, high: false)), .red)
        XCTAssertEqual(color.resolvedColor(with: traits(dark: true, high: false)), .green)
        XCTAssertEqual(color.resolvedColor(with: traits(dark: false, high: true)), .blue)
        XCTAssertEqual(color.resolvedColor(with: traits(dark: true, high: true)), .white)
        // Without high-contrast values, Increase Contrast changes nothing.
        let plain = Theme.dynamicColor(light: .red, dark: .green)
        XCTAssertEqual(plain.resolvedColor(with: traits(dark: false, high: true)), .red)
        XCTAssertEqual(plain.resolvedColor(with: traits(dark: true, high: true)), .green)
    }

    func testSecondaryTextMeetsContrastInBothThemes() {
        for dark in [false, true] {
            for high in [false, true] {
                let with = traits(dark: dark, high: high)
                let ground = Theme.UI.bg.resolvedColor(with: with)
                for (name, color) in [("muted", Theme.UI.inkMuted), ("faint", Theme.UI.inkFaint), ("accent", Theme.UI.accent), ("success", Theme.UI.success)] {
                    let ratio = contrast(color.resolvedColor(with: with), on: ground)
                    // 4.5:1 is WCAG AA for text; with Increase Contrast the grey text reaches 7:1.
                    let needed: CGFloat = high && (name == "muted" || name == "faint") ? 7 : 4.5
                    XCTAssertGreaterThanOrEqual(ratio, needed, "\(name), dark \(dark), high contrast \(high)")
                }
            }
        }
    }

    /// What SwiftUI actually paints with Increase Contrast on, on whichever iOS runs the tests:
    /// the grey text colours drawn over the page must reach 7:1.
    func testSwiftUIPaintsTheIncreaseContrastGreys() {
        for dark in [false, true] {
            for (name, color) in [("muted", Theme.inkMuted), ("faint", Theme.inkFaint)] {
                let image = render(dark: dark, high: true) {
                    HStack(spacing: 0) {
                        Theme.bg
                        Theme.bg.overlay(color)
                    }
                }
                let width = Int(image.size.width), height = Int(image.size.height)
                let ground = pixel(image, x: width / 4, y: height / 2)
                let text = pixel(image, x: width * 3 / 4, y: height / 2)
                // A blank capture would read as 1:1; make sure the page colour really was drawn.
                let page = Theme.UI.bg.resolvedColor(with: traits(dark: dark, high: true))
                XCTAssertLessThan(contrast(ground, on: page), 1.05, "\(name), dark \(dark): nothing was drawn")
                let ratio = contrast(text, on: ground)
                XCTAssertGreaterThanOrEqual(ratio, 7, "\(name), dark \(dark): SwiftUI painted \(ratio):1")
            }
        }
    }

    /// A SwiftUI view drawn in a real window with the given appearance, at 1x.
    private func render<V: View>(dark: Bool, high: Bool, @ViewBuilder _ content: () -> V) -> UIImage {
        // A window only draws inside a scene; the test host (the app) has one. Full screen, with
        // the content filling it edge to edge (no safe-area insets), so nothing lands off-capture.
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let bounds = scene?.screen.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: bounds)
        window.frame = bounds
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.traitOverrides.accessibilityContrast = high ? .high : .normal
        let host = UIHostingController(rootView: content().frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea())
        host.safeAreaRegions = []
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = bounds
        host.view.layoutIfNeeded()
        // Let SwiftUI commit its first frames.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        let attachment = XCTAttachment(image: image)
        attachment.name = "render dark \(dark) high \(high)"
        attachment.lifetime = .keepAlways
        add(attachment)
        return image
    }

    /// One opaque sRGB pixel of an image (x, y from the top left, in pixels).
    private func pixel(_ image: UIImage, x: Int, y: Int) -> UIColor {
        guard let cg = image.cgImage, let srgb = CGColorSpace(name: CGColorSpace.sRGB) else { return .clear }
        var data = [UInt8](repeating: 0, count: 4)
        data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.draw(cg, in: CGRect(x: -x, y: y + 1 - cg.height, width: cg.width, height: cg.height))
        }
        return UIColor(red: CGFloat(data[0]) / 255, green: CGFloat(data[1]) / 255, blue: CGFloat(data[2]) / 255, alpha: 1)
    }

    // MARK: - Charts

    /// `top` painted over `ground`, as one opaque color.
    private func over(_ top: UIColor, _ ground: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var gr: CGFloat = 0, gg: CGFloat = 0, gb: CGFloat = 0, ga: CGFloat = 0
        top.getRed(&r, green: &g, blue: &b, alpha: &a)
        ground.getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
        return UIColor(red: r * a + gr * (1 - a), green: g * a + gg * (1 - a), blue: b * a + gb * (1 - a), alpha: 1)
    }

    func testATextFieldsEdgeCanBeFoundInBothThemes() {
        for dark in [false, true] {
            for high in [false, true] {
                let with = traits(dark: dark, high: high)
                let page = UIColor(Theme.bg).resolvedColor(with: with)
                // The edge is stroked over the field's glass fill (GlassFieldStyle).
                let fill = over(UIColor(Theme.surface).resolvedColor(with: with), page)
                let edge = over(UIColor(Theme.fieldEdge).resolvedColor(with: with), fill)
                // 3:1 is WCAG AA for the outline of a control (1.4.11).
                XCTAssertGreaterThanOrEqual(contrast(edge, on: page), 3, "dark \(dark), high contrast \(high)")
            }
        }
    }

    func testMonthBarsSayEachMonthWithABook() {
        let counts = [0, 2, 0, 1, 0, 0, 0, 0, 0, 0, 0, 3]
        XCTAssertEqual(MonthBars.summary(of: counts, through: 11), "February 2, April 1, December 3")
        // Months after this one are not said.
        XCTAssertEqual(MonthBars.summary(of: counts, through: 5), "February 2, April 1")
        XCTAssertEqual(MonthBars.summary(of: Array(repeating: 0, count: 12), through: 11), "None yet this year")
    }

    func testHeatmapSaysHowManyDaysHadReading() {
        func cell(_ date: String, read: Bool, future: Bool = false) -> ReadingStats.HeatmapCell {
            ReadingStats.HeatmapCell(
                date: date,
                level: read ? 2 : 0,
                day: read ? ReadingStats.DayActivity(date: date, pages: 12, seconds: 0, percent: 3) : nil,
                future: future
            )
        }
        let weeks = [
            [cell("2026-12-07", read: true), cell("2026-12-08", read: false), cell("2026-12-09", read: true)],
            [cell("2026-12-14", read: true), cell("2026-12-15", read: false), cell("2026-12-16", read: false, future: true)],
        ]
        XCTAssertEqual(ActivityHeatmap.summary(of: weeks), "3 days with reading")
        XCTAssertEqual(ActivityHeatmap.summary(of: [[cell("2026-12-07", read: true)]]), "1 day with reading")
        XCTAssertEqual(ActivityHeatmap.summary(of: []), "0 days with reading")
    }
}
