import SwiftUI

// A profile's theme reaches the whole screen, not only its header: the backdrop sits behind
// everything, the accent colors buttons, links, rings and progress bars, and the heading
// font is used on every heading. The profile sets `pageTheme` in the environment; shared
// pieces (pill buttons, card links, the trophy case, quotes) read it and fall back to the
// app's own look anywhere else. Mirrors "Profile themes" in src/app/globals.css.
// Your own theme can also reach the whole app (AppThemeStore); a friend's page still shows
// theirs over it, and a friend whose page keeps the app's look gets the app's own colors.

private struct PageThemeKey: EnvironmentKey {
    static let defaultValue: PageTheme? = nil
}

extension EnvironmentValues {
    /// The theme of the profile this view is on; nil everywhere else in the app.
    var pageTheme: PageTheme? {
        get { self[PageThemeKey.self] }
        set { self[PageThemeKey.self] = newValue }
    }
}

extension PageTheme {
    /// The accent fitted to read at 4.5:1 on Night and Paper and over the backdrop's wash;
    /// nil when the page keeps the app's own colors (Cream on the app's own backdrop).
    var resolvedAccent: AppTheme.ResolvedAccent? { AppTheme.resolveAccent(self) }

    /// False keeps the app's own colors, so an unthemed profile looks like the rest of the app.
    var recolors: Bool { resolvedAccent != nil }

    /// The color for buttons, links and little touches: the fitted accent, or the app's own.
    var tint: Color { resolvedAccent?.color ?? Theme.baseAccent }

    /// The fill and text of a primary button on this page.
    var primaryFill: Color { resolvedAccent?.color ?? Theme.basePrimary }
    var primaryInk: Color { recolors ? Theme.dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611)) : Theme.basePrimaryInk }

    /// The backdrop's colors (a custom color as a tint, the color and a deeper shade).
    var backdropGradient: LinearGradient {
        if backdrop == .custom, let stops = AppTheme.washStops(self) { return AppThemeStore.gradient(stops) }
        return backdrop.gradient
    }
}

/// The page's accent on a themed profile, your app's accent anywhere else.
///
/// A shape style is resolved outside any view's body, so reading AppThemeStore here would not
/// be noticed when your theme changes: buttons kept the old color until their screen was
/// rebuilt. Your app's colors come in through the environment instead (`appThemeColors`, set
/// at the app's root by `carriesAppThemeColors()`), and a change there redraws every style at once.
struct PageAccentStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.pageTheme?.tint ?? environment.appThemeColors?.accent ?? Theme.accent
    }
}

/// The fill of a primary button: the page's accent on a themed profile, else your app's pill.
struct PagePrimaryStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.pageTheme?.primaryFill ?? environment.appThemeColors?.primary ?? Theme.primary
    }
}

/// Text on a primary button.
struct PagePrimaryInkStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.pageTheme?.primaryInk ?? environment.appThemeColors?.primaryInk ?? Theme.primaryInk
    }
}

extension ShapeStyle where Self == PageAccentStyle {
    static var pageAccent: PageAccentStyle { PageAccentStyle() }
}

extension ShapeStyle where Self == PagePrimaryStyle {
    static var pagePrimary: PagePrimaryStyle { PagePrimaryStyle() }
}

extension ShapeStyle where Self == PagePrimaryInkStyle {
    static var pagePrimaryInk: PagePrimaryInkStyle { PagePrimaryInkStyle() }
}

private struct PageHeadingFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.pageTheme) private var theme

    func body(content: Content) -> some View {
        content.font(theme?.font.font(size, weight: weight) ?? Theme.display(size, weight: weight))
    }
}

extension View {
    /// A heading: the page's heading font on a themed profile, the app's display font elsewhere.
    func pageHeading(_ size: CGFloat, weight: Font.Weight = .semibold) -> some View {
        modifier(PageHeadingFont(size: size, weight: weight))
    }
}

/// A theme's backdrop behind a whole screen: its colors washing down from the top and faintly
/// up from the bottom, fading into the page so text stays readable all the way down. Used
/// behind a themed profile and, with your theme across the app, behind every screen
/// (AmbientBackground). Strength is AppTheme's wash (the website's --theme-wash).
///
/// With a `cover` (a screen that glows with a book's art), the two share the screen: the cover
/// glows from the top over a fainter wash, and the color rises from the bottom at full
/// strength. Same split as the website's CoverBackdrop.
struct ThemeWashView: View {
    let gradient: LinearGradient
    var cover: UIImage?
    /// "Cover glow": the shelf glowing along the bottom, over the rising color (AmbientBackground).
    var shelf: [UIImage] = []
    /// Customize your page > Theme > Cover glow: "cover", "calm" or "plain", and a 0–150 strength (as AmbientBackground).
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let setting = style == "plain" ? 0 : Double(intensity) / 100
        // Your theme's color at its own strength whatever the style or glow strength, so "Off"
        // or a glow of 0 still shows it (the accent is fitted to read over exactly this much wash).
        let strength = AppTheme.washOpacity(scheme == .dark ? .night : .paper)
        // How present the cover glow is, 0 to 1: the color makes room for it. With no glow the
        // screen looks the same as one without a cover (the website's COVER in cover-backdrop.tsx).
        let shared = cover != nil ? min(1, setting) : 0
        // How far up the color rises from the bottom, and how strong it is there.
        let rise = 0.5 + 0.2 * shared
        ZStack {
            Theme.bg
            GeometryReader { geo in
                gradient
                    .frame(height: geo.size.height * 0.85)
                    .opacity(strength * (1 - 0.5 * shared))
                    .mask(LinearGradient(colors: [.black, .black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                if let cover { CoverGlow(cover: cover, size: geo.size, scale: setting) }
                gradient
                    .frame(height: geo.size.height * rise)
                    .opacity(strength * (0.45 + 0.55 * shared))
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                    .offset(y: geo.size.height * (1 - rise))
                // Only on screens with a cover: a profile's own backdrop has no books to glow.
                if style == "cover", cover != nil {
                    ShelfGlow(covers: ShelfGlow.covers(cover: cover, shelf: shelf), size: geo.size, scale: setting)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The backdrop behind a whole profile (presets and custom colors).
struct PageBackdropView: View {
    let theme: PageTheme

    var body: some View {
        ThemeWashView(gradient: theme.backdropGradient)
    }
}

private struct PageThemed: ViewModifier {
    let space: ProfileSpace
    /// False keeps your app's own look (backdrop, accent) instead of drawing the page's theme
    /// over it: while the page's theme hasn't loaded (it would draw the default theme), and on
    /// your own page when your theme already colors the app (it would draw the same one twice).
    var shown = true

    func body(content: Content) -> some View {
        if !shown {
            content.ambientBackground()
        } else {
            themedBody(content)
        }
    }

    @ViewBuilder private func themedBody(_ content: Content) -> some View {
        let themed = content
            .environment(\.pageTheme, space.theme)
            .tint(space.theme.tint)
        let books = ProfileSpaceRules.backdropBooks(space)
        if let cover = books.first {
            // "Book cover": the app's cover glow, from the theme book (or the first Top 8 book),
            // with the rest of the Top 8 as the shelf glow.
            themed.coverBackdrop(
                cover.coverUrl.flatMap(URL.init(string:)),
                shelf: books.dropFirst().compactMap { $0.coverUrl.flatMap(URL.init(string:)) },
                ignoresAppTheme: true
            )
        } else {
            themed
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PageBackdropView(theme: space.theme))
        }
    }
}

extension View {
    /// Themes a whole profile screen: backdrop behind it, accent and heading font through it.
    func pageThemed(_ space: ProfileSpace, shown: Bool = true) -> some View {
        modifier(PageThemed(space: space, shown: shown))
    }
}
