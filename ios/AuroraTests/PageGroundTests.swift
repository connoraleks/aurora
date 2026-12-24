import SwiftUI
import UIKit
import XCTest
@testable import Aurora

/// On a page of a color you picked, text on the page follows that color and cards stay Night or
/// Paper (PageGround.swift).
@MainActor
final class PageGroundTests: XCTestCase {
    override func tearDown() {
        AppThemeStore.shared.update(theme: PageTheme(), appWide: false)
        super.tearDown()
    }

    /// A dark teal page with Paper cards, and a pale one with Night cards.
    func testCardsKeepNightOrPaperOverYourColor() throws {
        for (color, side, mode) in [("#005871", ColorScheme.dark, ColorScheme.light), ("#f5e6c8", .light, .dark)] {
            let seen = draw(color: color, mode: mode)
            XCTAssertEqual(seen.page?.scheme, side, "\(color) page")
            XCTAssertEqual(seen.page?.onPage, true)
            XCTAssertEqual(seen.card?.scheme, mode, "\(color) card")
            XCTAssertEqual(seen.card?.onPage, false)
            XCTAssertEqual(seen.row?.scheme, mode, "\(color) form row")
            XCTAssertEqual(seen.header?.scheme, side, "\(color) section title")
            XCTAssertEqual(seen.header?.onPage, true)
        }
    }

    /// Without a color of your own everything stays in Night or Paper.
    func testOtherPagesAreLeftAlone() {
        for mode in [ColorScheme.dark, .light] {
            let seen = draw(color: nil, mode: mode)
            for place in [seen.page, seen.card, seen.row, seen.header] {
                XCTAssertEqual(place?.scheme, mode)
                XCTAssertEqual(place?.onPage, false)
            }
        }
    }

    /// The same color comes out differently on the page and on a card with the same light text.
    func testOneToneKnowsWhereItIsDrawn() throws {
        let theme = PageTheme(backdrop: .custom, accent: .custom, accentColor: "#c06030", backdropColor: "#4f787c")
        let accent = try XCTUnwrap(AppTheme.resolveAccent(theme))
        XCTAssertNotEqual(accent.night, accent.page)
        var here = EnvironmentValues()
        here.colorScheme = .dark
        XCTAssertEqual(hex(theme.tint, here), accent.night)
        here.isOnPage = true
        XCTAssertEqual(hex(theme.tint, here), accent.page)
    }

    /// A reader's controls follow the book's page, and a sheet over it goes back to your page.
    func testReadersFollowTheirOwnPage() {
        AppThemeStore.shared.update(theme: PageTheme(backdrop: .custom, backdropColor: "#005871"), appWide: true)
        let seen = Seen()
        show(VStack {
            Probe { seen.card = $0 }.readerGlass(in: Capsule())
            Probe { seen.page = $0 }.themedSheet()
        }.onReaderPage(isDark: false), mode: .dark)
        XCTAssertEqual(seen.card?.scheme, .light)
        XCTAssertEqual(seen.card?.onPage, false)
        XCTAssertEqual(seen.page?.scheme, .dark)
        XCTAssertEqual(seen.page?.onPage, true)
    }

    // MARK: -

    private struct Place: Equatable { var scheme: ColorScheme; var onPage: Bool }

    private final class Seen {
        var page: Place?
        var card: Place?
        var row: Place?
        var header: Place?
    }

    private struct Probe: View {
        let tell: (Place) -> Void
        @Environment(\.colorScheme) private var scheme
        @Environment(\.isOnPage) private var onPage
        var body: some View {
            tell(Place(scheme: scheme, onPage: onPage))
            return Color.clear.frame(width: 40, height: 40)
        }
    }

    private func draw(color: String?, mode: ColorScheme) -> Seen {
        AppThemeStore.shared.update(theme: PageTheme(backdrop: color == nil ? .glow : .custom, backdropColor: color), appWide: true)
        let seen = Seen()
        show(VStack {
            Probe { seen.page = $0 }
            Probe { seen.card = $0 }.glassPanel()
            Form {
                Section { Probe { seen.row = $0 } } header: { Probe { seen.header = $0 } }
            }
            .themedForm()
        }.ambientBackground(), mode: mode)
        return seen
    }

    private func show(_ view: some View, mode: ColorScheme) {
        let saved = UserDefaults.standard.string(forKey: AppearancePrefs.themeKey)
        UserDefaults.standard.set(mode == .dark ? "night" : "paper", forKey: AppearancePrefs.themeKey)
        defer { UserDefaults.standard.set(saved, forKey: AppearancePrefs.themeKey) }
        let host = UIHostingController(rootView: view.carriesAppThemeColors())
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        for _ in 0 ..< 6 {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        window.isHidden = true
    }

    private func hex(_ color: Color, _ environment: EnvironmentValues) -> String {
        let c = color.resolve(in: environment)
        return AppTheme.toHex([c.red, c.green, c.blue].map { Double($0) * 255 })
    }
}
