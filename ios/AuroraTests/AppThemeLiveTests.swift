import SwiftUI
import UIKit
import XCTest
@testable import Aurora

/// Saving a new theme recolors what's already on screen, without leaving the page.
/// Pill buttons and accent touches use shape styles (PageTheming.swift), which SwiftUI resolves
/// outside a view's body: before followsAppTheme() they kept the old color until the screen
/// was rebuilt.
@MainActor
final class AppThemeLiveTests: XCTestCase {
    override func tearDown() {
        AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
        super.tearDown()
    }

    func testStylesPreferThePageThenTheAppColors() {
        var env = EnvironmentValues()
        env.appThemeColors = AppThemeColors(accent: .red, primary: .green, primaryInk: .blue)
        XCTAssertEqual(PageAccentStyle().resolve(in: env), .red)
        XCTAssertEqual(PagePrimaryStyle().resolve(in: env), .green)
        XCTAssertEqual(PagePrimaryInkStyle().resolve(in: env), .blue)

        // A themed profile still shows its own colors over yours.
        let page = PageTheme(backdrop: .night, accent: .rose, font: .serif)
        env.pageTheme = page
        XCTAssertEqual(PagePrimaryStyle().resolve(in: env), page.primaryFill)
    }

    func testAPrimaryPillOnScreenTakesANewThemeAtOnce() throws {
        AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
        let host = UIHostingController(rootView:
            Capsule().fill(.pagePrimary)
                .frame(width: 120, height: 60)
                .followsAppTheme()
                .environment(\.colorScheme, .dark)
        )
        host.overrideUserInterfaceStyle = .dark
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 120))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let before = try centerColor(of: host.view)
        AppThemeStore.shared.update(
            theme: PageTheme(backdrop: .custom, accent: .custom, font: .rounded, accentColor: "#5b8def", backdropColor: "#2f6f73"),
            appWide: true
        )
        let after = try centerColor(of: host.view)

        // Cream (#f4efe4) before; your blue, fitted for Night, straight after the save.
        XCTAssertGreaterThan(before.red, 0.85, "starts as the app's cream pill")
        XCTAssertLessThan(after.red, 0.6, "the pill on screen took the new accent")
        XCTAssertGreaterThan(after.blue, after.red)
    }

    /// Lets SwiftUI apply pending changes, then reads the pixel in the middle of the view.
    private func centerColor(of view: UIView) throws -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        for _ in 0..<5 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
        }
        let cg = try XCTUnwrap(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let x = CGFloat(cg.width) / 2, y = CGFloat(cg.height) / 2
        context.draw(cg, in: CGRect(x: -x, y: -y, width: CGFloat(cg.width), height: CGFloat(cg.height)))
        return (CGFloat(pixel[0]) / 255, CGFloat(pixel[1]) / 255, CGFloat(pixel[2]) / 255)
    }
}
