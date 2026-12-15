import SwiftUI

// A profile's theme reaches the whole screen, not only its header: the backdrop sits behind
// everything, the accent colors buttons, links, rings and progress bars, and the heading
// font is used on every heading. The profile sets `pageTheme` in the environment; shared
// pieces (pill buttons, card links, the trophy case, quotes) read it and fall back to the
// app's own look anywhere else. Mirrors "Profile themes" in src/app/globals.css.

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
    /// Cream keeps the app's own colors, so an unthemed profile looks like the rest of the app.
    var recolors: Bool { accent != .cream }
}

/// The page's accent on a themed profile, the app's accent anywhere else.
struct PageAccentStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.pageTheme?.accent.color ?? Theme.accent
    }
}

/// The fill of a primary button: the page's accent on a themed profile, else the cream pill.
struct PagePrimaryStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        guard let theme = environment.pageTheme, theme.recolors else { return Theme.primary }
        return theme.accent.color
    }
}

/// Text on a primary button.
struct PagePrimaryInkStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        guard let theme = environment.pageTheme, theme.recolors else { return Theme.primaryInk }
        return theme.accent.ink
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

/// The preset backdrop behind a whole profile: the theme's colors washing down from the top
/// and faintly up from the bottom, fading into the page so text stays readable all the way down.
struct PageBackdropView: View {
    let backdrop: PageBackdrop
    /// Settings → Appearance: "cover", "calm" or "plain", and a 0–150 strength (as AmbientBackground).
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let scale = style == "plain" ? 0 : Double(intensity) / 100
        let strength = min(1, (scheme == .dark ? 0.5 : 0.22) * scale)
        ZStack {
            Theme.bg
            GeometryReader { geo in
                backdrop.gradient
                    .frame(height: geo.size.height * 0.85)
                    .opacity(strength)
                    .mask(LinearGradient(colors: [.black, .black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                backdrop.gradient
                    .frame(height: geo.size.height * 0.5)
                    .opacity(strength * 0.45)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                    .offset(y: geo.size.height * 0.5)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct PageThemed: ViewModifier {
    let space: ProfileSpace

    func body(content: Content) -> some View {
        let themed = content
            .environment(\.pageTheme, space.theme)
            .tint(space.theme.accent.color)
        if let cover = ProfileSpaceRules.backdropBooks(space).first {
            // "Book cover": the app's cover glow, from the theme book (or the first Top 8 book).
            themed.coverBackdrop(cover.coverUrl.flatMap(URL.init(string:)))
        } else {
            themed
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PageBackdropView(backdrop: space.theme.backdrop))
        }
    }
}

extension View {
    /// Themes a whole profile screen: backdrop behind it, accent and heading font through it.
    func pageThemed(_ space: ProfileSpace) -> some View {
        modifier(PageThemed(space: space))
    }
}
