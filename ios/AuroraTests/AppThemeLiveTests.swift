import SwiftUI
import UIKit
import XCTest
@testable import Aurora

/// Saving a new theme recolors what's already on screen, without leaving the page.
/// Pill buttons and accent touches use shape styles (PageTheming.swift), which SwiftUI resolves
/// outside a view's body: before carriesAppThemeColors() they read AppThemeStore directly and
/// kept the old color until the screen was rebuilt.
@MainActor
final class AppThemeLiveTests: XCTestCase {
    override func tearDown() {
        AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
        super.tearDown()
    }

    /// The shape styles take your app's colors from the environment (so a change there redraws
    /// them), and a themed profile's own colors over those.
    func testStylesPreferThePageThenTheAppColors() {
        var env = EnvironmentValues()
        env.appThemeColors = AppThemeColors(accent: .red, primary: .green, primaryInk: .blue)
        XCTAssertEqual(hex(PageAccentStyle().resolve(in: env)), hex(.red))
        XCTAssertEqual(hex(PagePrimaryStyle().resolve(in: env)), hex(.green))
        XCTAssertEqual(hex(PagePrimaryInkStyle().resolve(in: env)), hex(.blue))

        let page = PageTheme(backdrop: .night, accent: .rose, font: .serif)
        env.pageTheme = page
        XCTAssertEqual(hex(PagePrimaryStyle().resolve(in: env)), hex(page.primaryFill))
        XCTAssertEqual(hex(PageAccentStyle().resolve(in: env)), hex(page.tint))
    }

    /// The app's root hands down the new colors as soon as a theme is saved.
    func testTheRootHandsDownANewThemeAtOnce() throws {
        AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
        let seen = Seen()
        let host = UIHostingController(rootView: Probe(seen: seen).carriesAppThemeColors())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 120))
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        settle(host)
        let before = try XCTUnwrap(seen.colors).primary
        AppThemeStore.shared.update(
            theme: PageTheme(backdrop: .custom, accent: .custom, font: .rounded, accentColor: "#5b8def", backdropColor: "#2f6f73"),
            appWide: true
        )
        settle(host)
        let after = try XCTUnwrap(seen.colors).primary

        XCTAssertEqual(hex(before), hex(Theme.basePrimary), "starts as the app's cream pill")
        XCTAssertEqual(hex(after), hex(Theme.primary), "the new accent reached the screen")
        XCTAssertNotEqual(hex(before), hex(after))
    }

    private final class Seen { var colors: AppThemeColors? }

    private struct Probe: View {
        let seen: Seen
        @Environment(\.appThemeColors) private var colors
        var body: some View {
            seen.colors = colors
            return Color.clear.frame(width: 10, height: 10)
        }
    }

    private func settle(_ host: UIViewController) {
        for _ in 0..<5 {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// A color as Night shows it, "#rrggbb".
    private func hex(_ color: Color) -> String {
        let ui = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
