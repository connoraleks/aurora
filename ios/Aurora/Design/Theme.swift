import SwiftUI
import UIKit

/// Aurora's design tokens, mirrored from the web app (`src/design/tokens.ts`):
/// "Night" (the default) is near-black with glass panels and cream pill buttons;
/// "Paper" is the same layout in warm editorial light. Views use these names, never raw colours.
enum Theme {
    /// With your theme's color across the app (AppThemeStore.wash) the page and its raised panels
    /// take that color, and text, fields and chips the tones in `Washed`. The `base` values are
    /// the app's own.
    static var bg: Color { AppThemeStore.shared.wash?.bg ?? baseBg }
    static let baseBg = Color(UI.bg)
    /// Glass panel fill (translucent, sits over the glow), or what the cards of the page on screen
    /// are filled with (Customize your page > Theme > Cards).
    static var surface: Color { AppThemeStore.shared.shownCard ?? AppThemeStore.shared.wash?.surface ?? baseSurface }
    static let baseSurface = Color(UI.surface)
    static var surfaceRaised: Color { AppThemeStore.shared.wash?.raised ?? baseSurfaceRaised }
    static let baseSurfaceRaised = dynamic(light: .hex(0xEFE7D8), dark: .hex(0x1B1816))
    static var surfaceSunken: Color { AppThemeStore.shared.shownText?.surfaceSunken ?? (AppThemeStore.shared.onWash ? Washed.surfaceSunken : baseSurfaceSunken) }
    static let baseSurfaceSunken = dynamic(light: .hex(0x211D18, 0.06), dark: .hex(0xFFFFFF, 0.07))
    // The `highContrast` values are used with Increase Contrast on (Settings > Accessibility >
    // Display & Text Size): firmer hairlines and darker secondary text. The website does the
    // same for `prefers-contrast: more` in globals.css; keep the two in step.
    static let line = dynamic(light: .hex(0x211D18, 0.10), dark: .hex(0xFFFFFF, 0.10), highContrastLight: .hex(0x211D18, 0.50), highContrastDark: .hex(0xFFFFFF, 0.36))
    static let lineStrong = dynamic(light: .hex(0x211D18, 0.20), dark: .hex(0xFFFFFF, 0.20), highContrastLight: .hex(0x211D18, 0.70), highContrastDark: .hex(0xFFFFFF, 0.56))
    /// The edge of a text field. 3:1 against the page, a card and the field's own fill in both
    /// themes, so the box can be found by its outline (WCAG 1.4.11). `--field-edge` on the website.
    static var fieldEdge: Color { AppThemeStore.shared.shownText?.fieldEdge ?? (AppThemeStore.shared.onWash ? Washed.fieldEdge : baseFieldEdge) }
    static let baseFieldEdge = dynamic(light: .hex(0x211D18, 0.52), dark: .hex(0xFFFFFF, 0.34), highContrastLight: .hex(0x211D18, 0.70), highContrastDark: .hex(0xFFFFFF, 0.56))
    /// Over a color you picked, text on the page and text on a card differ: `shownText`
    /// (PageGround.swift) says which is which, here and in the tones below.
    static var ink: Color { AppThemeStore.shared.shownText?.ink ?? baseInk }
    static let baseInk = dynamic(light: .hex(0x211D18), dark: .hex(0xF4EFE4))
    static var inkMuted: Color { AppThemeStore.shared.shownText?.inkMuted ?? (AppThemeStore.shared.onWash ? Washed.inkMuted : baseInkMuted) }
    static let baseInkMuted = Color(UI.inkMuted)
    /// Kept at 4.5:1 or better against the page in both themes: it carries dates and help text.
    static var inkFaint: Color { AppThemeStore.shared.shownText?.inkFaint ?? (AppThemeStore.shared.onWash ? Washed.inkFaint : baseInkFaint) }
    static let baseInkFaint = Color(UI.inkFaint)
    /// Stands in for `.secondary` on forms and empty screens: the muted tone, which reads on your
    /// theme's color and on Paper's warm page and cards, or the system's gray at Night without
    /// a theme (ThemedForm.swift).
    static var secondaryText: Color {
        let store = AppThemeStore.shared
        guard store.fillsForms else { return plainSecondary }
        return store.shownText?.inkMuted ?? (store.washesApp ? Washed.inkMuted : baseInkMuted)
    }
    private static let plainSecondary = Color(UIColor { traits in
        (traits.userInterfaceStyle == .dark ? UIColor.secondaryLabel : UI.inkMuted).resolvedColor(with: traits)
    })
    /// The same where the system's gray has to stay exactly as it is at Night without a theme, as
    /// on the reader's glass. Name it on every Text: `themedInk()` can't reach a Text's `.secondary`,
    /// which SwiftUI draws as the first tone at half strength.
    static var quietInk: AnyShapeStyle {
        AppThemeStore.shared.fillsForms ? AnyShapeStyle(secondaryText) : AnyShapeStyle(PlainQuietInk())
    }
    private struct PlainQuietInk: ShapeStyle {
        func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
            environment.colorScheme == .light ? AnyShapeStyle(Theme.plainSecondary) : AnyShapeStyle(.secondary)
        }
    }
    /// Behind a small button on a cover, or a bar the page scrolls under: frosted glass, or your
    /// theme's color, which the gray frosting would hide.
    static var frost: AnyShapeStyle {
        AppThemeStore.shared.barTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial)
    }
    /// The hint in a text or password field (ThemedForm.swift). A step stronger at Night without a
    /// theme, where the frosted glass behind a field is lighter than the page.
    static var hint: Color {
        let store = AppThemeStore.shared
        return store.fillsForms || store.onWash ? inkFaint : plainHint
    }
    private static let plainHint = Color(UIColor { traits in
        (traits.userInterfaceStyle == .dark ? UI.inkMuted : UI.inkFaint).resolvedColor(with: traits)
    })
    /// The hint in the system's search box, which UIKit draws (searchHint, in ThemedForm.swift), on
    /// Paper, your theme's color or a friend's; nil keeps the system's own.
    static var searchHint: UIColor? {
        let store = AppThemeStore.shared
        return store.shownText?.searchHint ?? (store.fillsForms || store.onWash ? Washed.searchHint : nil)
    }
    /// Primary actions: cream pills with dark text at night, ink pills on paper.
    /// With your theme across the app (AppThemeStore) the pills, the accent and its soft tint
    /// take your theme's color instead; the `base` values are the app's own look.
    static var primary: Color { AppThemeStore.shared.accent ?? basePrimary }
    static var primaryInk: Color { AppThemeStore.shared.accentInk ?? basePrimaryInk }
    static var accent: Color { AppThemeStore.shared.accent ?? baseAccent }
    static var accentInk: Color { AppThemeStore.shared.accentInk ?? baseAccentInk }
    static var accentSoft: Color { AppThemeStore.shared.accentSoft ?? baseAccentSoft }
    static let basePrimary = dynamic(light: .hex(0x211D18), dark: .hex(0xF4EFE4))
    static let basePrimaryInk = dynamic(light: .hex(0xF7F3EC), dark: .hex(0x1D1611))
    static let baseAccent = Color(UI.accent)
    static let baseAccentInk = dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611))
    static let baseAccentSoft = dynamic(light: .hex(0xE6D0BC), dark: .hex(0xF0B768, 0.14))
    static var success: Color { AppThemeStore.shared.shownText?.success ?? (AppThemeStore.shared.onWash ? Washed.success : baseSuccess) }
    static var successSoft: Color { AppThemeStore.shared.shownText?.successSoft ?? (AppThemeStore.shared.onWash ? Washed.successSoft : baseSuccess.opacity(0.14)) }
    static var danger: Color { AppThemeStore.shared.shownText?.danger ?? (AppThemeStore.shared.onWash ? Washed.danger : baseDanger) }
    /// Red buttons on Paper, your theme's color or a friend's (DestructiveButton); nil keeps the
    /// system's red.
    static func dangerText(in scheme: ColorScheme) -> Color? {
        let store = AppThemeStore.shared
        return store.fillsForms(in: scheme) || store.onWash ? danger : nil
    }
    /// Words on a fill of `danger`, which is pale at night on a theme's color.
    static var dangerInk: Color { AppThemeStore.shared.onWash ? Washed.dangerInk : .white }
    static let baseSuccess = Color(UI.success)
    static let baseDanger = dynamic(light: .hex(0xAB2117), dark: .hex(0xF28B7D))

    /// On a page filled with a theme's color: the --washed-* tokens in globals.css (contrast.test.ts
    /// keeps the two in step, app-theme.test.ts checks they read on every backdrop).
    enum Washed {
        static let surfaceSunken = dynamic(light: .hex(0x211D18, 0.06), dark: .hex(0x000000, 0.18))
        static let fieldEdge = dynamic(light: .hex(0x211D18, 0.70), dark: .hex(0xFFFFFF, 0.56))
        static let inkMuted = dynamic(light: .hex(0x453D35), dark: .hex(0xF4EFE4, 0.84))
        static let inkFaint = dynamic(light: .hex(0x514940), dark: .hex(0xF4EFE4, 0.76))
        /// `inkFaint` for UIKit: a SwiftUI Color made into a UIColor loses its Night and Paper.
        static let searchHint = dynamicColor(light: .hex(0x514940), dark: .hex(0xF4EFE4, 0.76))
        static let success = dynamic(light: .hex(0x205336), dark: .hex(0x99DAB3))
        static let successSoft = dynamic(light: .hex(0x205336, 0.10), dark: .hex(0x263E30, 0.5))
        static let danger = dynamic(light: .hex(0x901C13), dark: .hex(0xF8C1B9))
        static let dangerInk = dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611))
    }

    /// How much of a button that can't be used yet still shows. Paper fades toward white, so half
    /// left a colored button's words at about 2:1; at 0.7 they're over 3:1 (`--faded` on the website).
    static func fadedOpacity(_ scheme: ColorScheme) -> Double { scheme == .dark ? 0.5 : 0.7 }

    /// Ambient glow colours behind every screen.
    static let glow = [
        dynamic(light: .hex(0xF2B48F), dark: .hex(0x7A3B2A)),
        dynamic(light: .hex(0xC9B8E8), dark: .hex(0x3B3A6B)),
        dynamic(light: .hex(0xF3D08F), dark: .hex(0x6B4A1F)),
    ]

    /// Paper starts in a deeper gold (3:1 on the page, so the first sliver of a progress bar
    /// shows); `--aurora` on the website.
    static let brandAuroraColors = [dynamic(light: .hex(0xA86D1C), dark: .hex(0xE8A44A)), Color(UIColor.hex(0xD9645A)), Color(UIColor.hex(0x7B5EA7))]
    /// The brand gradient, never themed: the "Book Worms" mark before you sign in. Inside the
    /// app the mark is `aurora`, which takes your theme's accent (`--mark-*` on the website).
    static let brandAurora = LinearGradient(colors: brandAuroraColors, startPoint: .leading, endPoint: .trailing)

    /// Progress and rings: the brand gradient, or one accent when your theme reaches the app
    /// (the website's --aurora-* inside .app-themed).
    static var auroraColors: [Color] {
        let store = AppThemeStore.shared
        guard let accent = store.accent, let hover = store.accentHover else { return brandAuroraColors }
        return [accent, accent, hover]
    }
    static var aurora: LinearGradient { LinearGradient(colors: auroraColors, startPoint: .leading, endPoint: .trailing) }
    static var auroraVertical: LinearGradient { LinearGradient(colors: auroraColors, startPoint: .top, endPoint: .bottom) }

    /// Display type: the system serif (New York) stands in for the web's Fraunces.
    /// Follows the reader's text size like the body text around it. It grows up to
    /// `displayMaxScale` times; past that (accessibility sizes) it tracks the body text,
    /// staying `displayOverBody` times bigger, so a title is never smaller than the line under it.
    /// With your theme across the app, headings use its heading font (the wordmark and
    /// cover art keep the serif).
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        display(size, weight: weight, design: AppThemeStore.shared.headingDesign)
    }

    static func display(_ size: CGFloat, weight: Font.Weight = .semibold, design: Font.Design) -> Font {
        .system(size: scaledDisplaySize(size), weight: weight, design: design)
    }

    /// Display type that stops growing at `limit`: for chrome like the "Book Worms" wordmark,
    /// which scales with standard sizes but would only crowd the bar at accessibility sizes.
    /// Pass `design` for a heading that follows the reader's theme and still has to stop early.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold, design: Font.Design = .serif, upTo limit: UIContentSizeCategory) -> Font {
        let current = UITraitCollection.current.preferredContentSizeCategory
        return .system(size: scaledDisplaySize(size, category: min(current, limit)), weight: weight, design: design)
    }

    /// Display type at exactly `size`, for text drawn inside a fixed shape (cover art,
    /// avatar initials) that must not grow with the text size.
    static func displayFixed(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static let displayMaxScale: CGFloat = 1.5
    static let displayOverBody: CGFloat = 1.15

    static func scaledDisplaySize(_ size: CGFloat, category: UIContentSizeCategory? = nil) -> CGFloat {
        let traits = category.map { UITraitCollection(preferredContentSizeCategory: $0) }
        let scaled = UIFontMetrics(forTextStyle: .title3).scaledValue(for: size, compatibleWith: traits)
        let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        let capped = min(scaled, max(size * displayMaxScale, body * displayOverBody))
        // The heading scale grows slower than body text at the top accessibility sizes, so a
        // small heading (20 pt) would end up under the body size there. Keep it a touch above.
        let current = category ?? UITraitCollection.current.preferredContentSizeCategory
        return current.isAccessibilityCategory ? max(capped, body * 1.05) : capped
    }

    static func dynamic(light: UIColor, dark: UIColor, highContrastLight: UIColor? = nil, highContrastDark: UIColor? = nil) -> Color {
        Color(dynamicColor(light: light, dark: dark, highContrastLight: highContrastLight, highContrastDark: highContrastDark))
    }

    /// The UIKit colours behind the text and page colours above, so tests can check their
    /// contrast directly. (Turning a SwiftUI Color back into a UIColor loses the light, dark and
    /// Increase Contrast variants on iOS 17.)
    enum UI {
        static let bg = dynamicColor(light: .hex(0xE6DBC9), dark: .hex(0x0E0C0B))
        static let surface = dynamicColor(light: .hex(0xEFE7D8, 0.72), dark: .hex(0xFFFFFF, 0.05))
        static let inkMuted = dynamicColor(light: .hex(0x514941), dark: .hex(0xF4EFE4, 0.66), highContrastLight: .hex(0x453D35), highContrastDark: .hex(0xF4EFE4, 0.84))
        static let inkFaint = dynamicColor(light: .hex(0x5E564D), dark: .hex(0xF4EFE4, 0.56), highContrastLight: .hex(0x4A423A), highContrastDark: .hex(0xF4EFE4, 0.76))
        static let accent = dynamicColor(light: .hex(0x8D4121), dark: .hex(0xF0B768))
        static let success = dynamicColor(light: .hex(0x25623F), dark: .hex(0x7FD0A0))
    }

    /// Night or Paper, and the firmer value for each when Increase Contrast is on (if given).
    static func dynamicColor(light: UIColor, dark: UIColor, highContrastLight: UIColor? = nil, highContrastDark: UIColor? = nil) -> UIColor {
        UIColor { traits in
            let high = traits.accessibilityContrast == .high
            if traits.userInterfaceStyle == .dark { return (high ? highContrastDark : nil) ?? dark }
            return (high ? highContrastLight : nil) ?? light
        }
    }
}

extension UIColor {
    static func hex(_ hex: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - Surfaces

/// What a glass card is filled with: frosted glass, or on a page filled with a theme's color a
/// clear pane that lets the color through (the frosting is gray, which hid it). Cards with a
/// look of their own are that solid color, with no frosting.
struct GlassFill<S: Shape>: View {
    let shape: S
    @Environment(\.pageTheme) private var pageTheme

    var body: some View {
        let store = AppThemeStore.shared
        if let card = pageTheme.map(\.card) ?? store.card {
            shape.fill(card)
        } else if let wash = pageTheme.map(\.wash) ?? store.wash {
            shape.fill(wash.surface)
        } else {
            shape.fill(.ultraThinMaterial).overlay(shape.fill(Theme.baseSurface))
        }
    }
}

/// A frosted glass panel, the basic container of the Sleek Night look.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background { GlassFill(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)) }
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onCard()
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 24, padding: CGFloat = 20) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, padding: padding))
    }
}

/// The screen background: near-black (or paper) lit by a soft glow, optionally tinted
/// by a blurred book cover, like the website's Home.
struct AmbientBackground: View {
    var cover: UIImage?
    /// The rest of your books, glowing along the bottom in "Cover glow" (the website's shelf glow).
    /// Empty: the cover glows there itself.
    var shelf: [UIImage] = []
    /// A profile that glows with its own theme's books: its color and its cover, even when your theme
    /// reaches the app. Without the app's own red and amber, which read as another book's colors;
    /// the violet at the side stays, as on the website (CoverBackdrop).
    var page: PageTheme?
    /// `cover` is only what you're reading or your clubs' books (Home, Library, Social, Messages), so
    /// it's for the app's own look: a theme across your app is one background on every screen, its
    /// color and your theme book's glow. A book's, a club's or a player's own cover stays.
    /// (YourBooksBackdrop on the website.)
    var yours = false
    /// Customize your page > Theme > Cover glow: "cover", "calm" (no colour blobs) or "plain", and a 0–150 strength.
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100

    var body: some View {
        let store = AppThemeStore.shared
        // Your theme across the app: your theme book glows behind every screen that has no cover of
        // its own, over your theme's color when it has one.
        let themed = page == nil && (cover == nil || yours) && (store.wash != nil || store.glowsWithCovers)
        let lead = themed ? store.covers.first : cover
        let rest = themed ? Array(store.covers.dropFirst()) : shelf
        if let wash = page == nil ? store.wash : page?.wash {
            ThemeWashView(wash: wash, cover: lead, shelf: rest)
        } else {
            glow(cover: lead, shelf: rest, brand: page == nil && !themed)
        }
    }

    private func glow(cover: UIImage?, shelf: [UIImage], brand: Bool) -> some View {
        let scale = style == "plain" ? 0 : Double(intensity) / 100
        return ZStack {
            Theme.baseBg
            GeometryReader { geo in
                let w = geo.size.width
                ZStack {
                    if brand { Circle().fill(Theme.glow[0]).frame(width: w * 1.1).offset(x: -w * 0.45, y: -w * 0.55) }
                    Circle().fill(Theme.glow[1]).frame(width: w * 1.0).offset(x: w * 0.55, y: w * 0.2)
                    if brand { Circle().fill(Theme.glow[2]).frame(width: w * 0.9).offset(x: -w * 0.2, y: geo.size.height * 0.75) }
                }
                .blur(radius: 90)
                .opacity(style == "cover" ? min(1, 0.45 * scale) : 0)

                if let cover { CoverGlow(cover: cover, size: geo.size, scale: scale) }
                if style == "cover" { ShelfGlow(covers: ShelfGlow.covers(cover: cover, shelf: shelf), size: geo.size, scale: scale) }
            }
        }
        .ignoresSafeArea()
    }
}

/// "Cover glow" only: your books glowing up from the bottom edge, as on the website (CoverBackdrop's
/// shelf glow). This is what sets "Cover glow" apart from "Calm", whose cover only washes the top,
/// so it stays on over your theme's color too. Phones show three, wider screens up to six.
struct ShelfGlow: View {
    let covers: [UIImage]
    /// The screen's size.
    let size: CGSize
    /// Glow strength, 0–1.5.
    let scale: Double
    @Environment(\.colorScheme) private var scheme

    /// The shelf, or the screen's own cover when there's no shelf (a book or club page).
    static func covers(cover: UIImage?, shelf: [UIImage]) -> [UIImage] {
        shelf.isEmpty ? (cover.map { [$0] } ?? []) : shelf
    }

    var body: some View {
        let shown = Array(covers.prefix(size.width < 640 ? 3 : 6))
        // Website: max(28rem, 30vw) circles spread across the width. They sit a little higher
        // here (8% of the screen below the bottom, not 18%), because Home's cards and the tab bar
        // cover the bottom edge and frost what's behind them.
        let side = max(448, size.width * 0.3)
        // Website --shelf-glow-opacity is 0.4 on Night, 0.14 on Paper; a bit more here for the frost.
        let strength = min(1, (scheme == .dark ? 0.55 : 0.2) * scale)
        ZStack(alignment: .topLeading) {
            ForEach(shown.indices, id: \.self) { i in
                Image(uiImage: shown[i])
                    .resizable()
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .clipShape(Circle())
                    .saturation(1.5)
                    .blur(radius: 70)
                    .offset(
                        x: size.width * (-0.06 + Double(i) / Double(shown.count)),
                        y: size.height * 1.08 - side
                    )
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .opacity(strength)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// A cover blurred to color, fading down the top of the screen (AmbientBackground, ThemeWashView).
struct CoverGlow: View {
    let cover: UIImage
    /// The screen's size.
    let size: CGSize
    /// Glow strength, 0–1.5.
    let scale: Double
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"

    /// "Calm" washes the cover in softer than "Cover glow" (--calm-cover in globals.css).
    static let calmCover = 0.4
    /// How strong "Calm" is here: more over a theme's color (ThemeWashView), which hides 0.4.
    var calm = Self.calmCover

    var body: some View {
        let strength = style == "calm" ? scale * calm : scale
        return Image(uiImage: cover)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height * 0.6)
            .clipped()
            .blur(radius: 60)
            .opacity(min(1, 0.5 * strength))
            .mask(LinearGradient(colors: [.black, .black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
            .transition(.opacity)
    }
}

extension View {
    /// Puts the app backdrop behind a whole screen. It stretches the screen to every edge first:
    /// a `.background` only covers its view's own frame, and a ScrollView showing just a spinner
    /// is only as wide as the spinner, which left a thin strip of backdrop while pages loaded.
    func ambientBackground(cover: UIImage? = nil, shelf: [UIImage] = [], page: PageTheme? = nil, yours: Bool = false) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AmbientBackground(cover: cover, shelf: shelf, page: page, yours: yours))
            .onPage(side: page == nil ? AppThemeStore.shared.side : page?.side)
            .columnBackButton()
    }
}

extension View {
    /// A navigation bar whose back and menu buttons float over the backdrop. On iOS 26 and
    /// later the system's soft scroll edge fades content out under the bar, so scrolled text
    /// never collides with the buttons; earlier systems keep the bar's background hidden.
    @ViewBuilder func floatingNavigationBar() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

extension View {
    /// A floating action pinned above the bottom edge (the box in a chat, Make it yours's steps). The
    /// content scrolling under it fades out on iOS 26 and later, and sits behind a soft
    /// material before that, so the button never lands on top of readable text. On a Duo
    /// half open like a book the button centres in one pane instead of on the crease.
    @ViewBuilder func bottomActionBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom) { bar().readableColumn() }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom) {
                bar()
                    .readableColumn()
                    .padding(.top, 10)
                    .background(Theme.frost)
                    .onCard()
            }
        }
    }
}

extension View {
    /// A side-scrolling row that runs to the edge of the page instead of stopping at its
    /// margin: the first item still lines up with the page's text, and the rest slide off the
    /// edge rather than being cut square at the margin. `inset` is the page's side padding.
    @ViewBuilder func bleedsToPageEdge(_ inset: CGFloat = 20) -> some View {
        if inset > 0 {
            contentMargins(.horizontal, inset, for: .scrollContent)
                .padding(.horizontal, -inset)
        } else {
            self
        }
    }
}

/// A side-scrolling row of cards or pills that bleeds to the page edge (see `bleedsToPageEdge`).
struct PageRow<Content: View>: View {
    var inset: CGFloat = 20
    @ViewBuilder let content: Content
    /// Sides where the iPhone Duo's status column (clock, toolbar buttons, tab bar) sits.
    @State private var columnSides = SideStatusColumn.Sides()
    /// Sides where the pane meets the crease of a half-open iPhone Duo.
    @Environment(\.creaseSides) private var creaseSides

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { content }
            // Cover and card shadows spill past the row instead of being cut into a box.
            .scrollClipDisabled()
            .bleedsToPageEdge(inset)
            // Shadows may spill above and below, but nothing past the page's side edges: on
            // the iPhone Duo that's where the tab bar sits in the status column. Beside that
            // column the last few points fade, so the cut-off item reads as "more this way".
            .mask {
                HStack(spacing: 0) {
                    if columnSides.leading || creaseSides.leading { edgeFade(.trailing) }
                    Rectangle()
                    if columnSides.trailing || creaseSides.trailing { edgeFade(.leading) }
                }
                .padding(.vertical, -40)
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _ in
                // Read after the fold/rotation settles; the window's insets lag the size change.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    columnSides = SideStatusColumn.sides()
                }
            }
    }

    /// The last few points before the column, faded so the cut-off item reads as "more this way".
    @ViewBuilder private func edgeFade(_ opaqueSide: UnitPoint) -> some View {
        #if DEBUG
        let hard = UserDefaults.standard.string(forKey: "rowEdge") == "hard" // -rowEdge hard, for comparing
        #else
        let hard = false
        #endif
        if !hard {
            LinearGradient(colors: [.black, .clear], startPoint: opaqueSide,
                           endPoint: opaqueSide == .leading ? .trailing : .leading)
                .frame(width: 28)
        }
    }
}

// MARK: - Controls

/// Pill buttons: `.primary` is the cream pill, `.secondary` a glass pill.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .primary
    var fullWidth = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeBody(configuration: Configuration) -> some View {
        text(configuration.label)
            .font(.body.weight(.semibold))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 13)
            .padding(.horizontal, 22)
            // On a themed profile the primary pill takes the page's accent (PageTheming.swift).
            .foregroundStyle(kind == .primary ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.ink))
            .background {
                Capsule().fill(kind == .primary ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.surface))
            }
            .overlay { if kind == .secondary { Capsule().stroke(Theme.line) } }
            .modifier(OnCardWhen(filled: kind == .secondary))
            .opacity(configuration.isPressed ? 0.85 : (isEnabled ? 1 : Theme.fadedOpacity(scheme)))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }

    @ViewBuilder
    private func text(_ label: Configuration.Label) -> some View {
        if typeSize.isAccessibilitySize {
            // One line if it fits; then one line at the second accessibility size; only then
            // wrapped, so a long label is never cut ("Add the fr…") and a short one stays whole.
            ViewThatFits(in: .horizontal) {
                label.lineLimit(1)
                label.lineLimit(1).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                label.lineLimit(3).multilineTextAlignment(.center)
            }
        } else {
            label
                .lineLimit(1)
                .minimumScaleFactor(0.75) // shrink a little before truncating ("Log progr…") at large sizes
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static var pillSecondary: PillButtonStyle { PillButtonStyle(kind: .secondary) }
    static var pillWide: PillButtonStyle { PillButtonStyle(fullWidth: true) }
    static var pillSecondaryWide: PillButtonStyle { PillButtonStyle(kind: .secondary, fullWidth: true) }
}

/// A small glass chip, e.g. "🔥 5-day streak".
struct Chip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().stroke(Theme.line))
            .onCard()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// "See all stats ›": the quiet link words on a card that lead to a fuller page.
struct MoreLabel<Style: ShapeStyle>: View {
    let title: String
    let color: Style

    init(_ title: String, color: Style) {
        self.title = title
        self.color = color
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(color)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension MoreLabel where Style == Color {
    init(_ title: String) { self.init(title, color: Theme.accent) }
}

/// A section heading with small labels or links after it ("3 new", "See all"). The labels
/// go under the heading at accessibility sizes, and whenever they would push the heading onto
/// a second line, so the heading keeps the full width instead of breaking a word per line.
struct SectionHeaderRow<Title: View, Trailing: View>: View {
    var spacing: CGFloat = 8
    /// How the title and trailing items line up when side by side.
    var alignment: VerticalAlignment = .firstTextBaseline
    @ViewBuilder var title: Title
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            stacked
        } else {
            // Side by side while the title fits on one line; otherwise stacked, so a long
            // trailing ("3 new  Clear all") never squeezes the title onto two lines.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: alignment, spacing: spacing) {
                    title.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 8)
                    trailing
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 4) {
            title
            HStack(alignment: .firstTextBaseline, spacing: spacing) { trailing }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small spaced capitals above a heading: "TUESDAY EVENING", "CONTINUE READING".
struct Overline: View {
    let text: String
    var color: Color = Theme.inkFaint
    /// 1 where labels sit side by side over numbers (stat tiles), so the numbers share a line.
    /// A `.lineLimit` on the outside can't do it: the one in here is closer to the text and wins.
    var lines = 2

    init(_ text: String, color: Color = Theme.inkFaint, lines: Int = 2) {
        self.text = text
        self.color = color
        self.lines = lines
    }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(2.4)
            .lineLimit(lines)
            .minimumScaleFactor(0.5)
            // Shrink only for width. Without this, a two-column layout measuring a tight height
            // shrank "CONTINUE READING" to half size on the unfolded Duo and iPad.
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(color)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A thin progress bar in the aurora gradient.
struct AuroraProgressBar: View {
    var fraction: Double
    var height: CGFloat = 4
    var fill = AnyShapeStyle(Theme.aurora)
    var track: Color = Theme.surfaceSunken

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(fill)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
                    .fills(fraction)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        // Rounded down, like the number beside it: 99.6% is not "100 percent".
        .accessibilityValue("\(Percent.whole(fraction * 100)) percent")
    }
}

/// A text field in a glass well.
struct GlassFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .foregroundStyle(Theme.ink)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.fieldEdge))
            .onCard()
    }
}

extension View {
    func glassField() -> some View { modifier(GlassFieldStyle()) }
}

/// In place of what couldn't be loaded: why, and a button to try once more.
struct TryAgainView: View {
    let message: String
    let load: @MainActor () async -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(message).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            Button("Try again") { Task { await load() } }.buttonStyle(.pill)
        }
        .padding(24)
    }
}

/// The ✕ at the end of a search field, there once something is typed.
struct ClearSearchButton: View {
    @Binding var text: String

    var body: some View {
        if !text.isEmpty {
            Button {
                // Clearing is a step in typing a new search: the keyboard stays.
                KeyboardDismissal.keepOpen()
                text = ""
            } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkFaint) }
                .accessibilityLabel("Clear search")
        }
    }
}
