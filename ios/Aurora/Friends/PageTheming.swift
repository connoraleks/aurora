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
    /// The accent fitted to read at 4.5:1 on Night and Paper and over the backdrop's color;
    /// nil when the page keeps the app's own colors (Cream on the app's own backdrop).
    var resolvedAccent: AppTheme.ResolvedAccent? { look.accent }

    /// The page's color under this theme, or nil when its backdrop is the app's own glow or a cover.
    var wash: PageWash? { look.wash }

    /// What cards are filled with, or nil when they're see-through.
    var card: Color? { look.card }

    /// What the Blur shelf back is drawn in on this page, in Night and in Paper.
    var shelfBack: (night: String, paper: String) { look.shelfBack }

    /// The Blur shelf back over this page's color, or nil on the app's own page (AppTheme.shelfHaze).
    var shelfHaze: Color? { look.shelfHaze }

    /// What the Color shelf back is drawn in: it follows the cards (AppTheme.shelfColorBack).
    var shelfColor: (night: String, paper: String) { look.shelfColor }

    /// True when the page or its cards are filled with a color, so text needs the firmer tones.
    var isWashed: Bool { AppTheme.isWashed(self) }

    /// The page's text, wherever it's drawn (the preview in Customize).
    var ink: Color { look.text?.ink ?? Theme.baseInk }
    /// Small text on this page.
    var inkMuted: Color { look.text?.inkMuted ?? (isWashed ? Theme.Washed.inkMuted : Theme.baseInkMuted) }

    /// Whether text straight on the page is light or dark, when its backdrop is a color of
    /// somebody's own; nil when that follows Night or Paper.
    var side: ColorScheme? { AppTheme.trueColor(self).map { AppTheme.textMode($0).scheme } }

    /// What text and cards on this page draw with, for AppThemeStore.
    var tones: PageTones { PageTones(washed: isWashed, card: card, side: side, text: look.text, accent: resolvedAccent?.color) }

    private var look: PageLook { PageLook.of(self) }

    /// False keeps the app's own colors, so an unthemed profile looks like the rest of the app.
    var recolors: Bool { resolvedAccent != nil }

    /// The color for buttons, links and little touches: the fitted accent, or the app's own.
    var tint: Color { resolvedAccent?.color ?? Theme.baseAccent }
    /// Small text on the tint.
    var tintInk: Color { Theme.baseAccentInk }

    /// The fill and text of a primary button on this page.
    var primaryFill: Color { resolvedAccent?.color ?? Theme.basePrimary }
    var primaryInk: Color { recolors ? Theme.dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611)) : Theme.basePrimaryInk }

    /// The backdrop's colors (a custom color as a tint, the color and a deeper shade).
    var backdropGradient: LinearGradient {
        if backdrop == .custom, let stops = AppTheme.washStops(self) { return AppThemeStore.gradient(stops) }
        return backdrop.gradient
    }
}

/// What a page asks of the pieces on it: the firmer text tones (its page or its cards are filled
/// with a color), and what its cards are filled with (nil: see-through).
struct PageTones {
    let washed: Bool
    let card: Color?
    /// Light or dark text straight on the page, and its tones, when the page is a color somebody
    /// picked (PageGround.swift).
    var side: ColorScheme?
    var text: PageText?
    /// The page's accent; nil when it's the app's own.
    var accent: Color?
}

/// A theme's color as the page itself: a color you picked just as it is, a ready-made theme's as
/// strong as text allows on Night and Paper (AppTheme.pageColors). The website's --page-wash, --bg
/// and --surface-raised inside `.washed`.
struct PageWash {
    let gradient: LinearGradient
    let bg: Color
    let raised: Color
    /// Bars floating over the page: a ready-made theme's color in Paper too, where raised panels
    /// are plain; your own color's cards.
    let bar: Color
    /// See-through cards on the page: the app's own, or white glass over a book's light page, where
    /// their cream would hide the theme's hue (AppTheme.readerPaper).
    let surface = Theme.inReader(Theme.UI.surface, reader: UIColor(white: 1, alpha: 0.5))

    init?(_ theme: PageTheme) {
        guard let night = AppTheme.pageColors(theme, .night), let paper = AppTheme.pageColors(theme, .paper) else { return nil }
        // A color you picked is the page exactly, in a reader's sheets too; only its bars are fitted.
        let own = AppTheme.trueColor(theme)
        let tones = own.map { [$0, $0] } ?? AppTheme.washStops(theme) ?? paper
        gradient = LinearGradient(colors: zip(zip(night, paper), tones).map { Self.color($0.0, $0.1, tone: own == nil ? $1 : nil) }, startPoint: .topLeading, endPoint: .bottomTrailing)
        let plainNight = AppTheme.pagePlain(theme, .night)
        let plainPaper = AppTheme.pagePlain(theme, .paper)
        // Over your own color, menus and bars are your cards: in their color, when they have one.
        let cards = own == nil ? nil : AppTheme.cardTone(theme, .paper)
        bg = Self.color(plainNight.bg, plainPaper.bg, tone: own == nil ? tones[1] : nil)
        raised = Self.color(plainNight.raised, plainPaper.raised, tone: cards ?? tones[1])
        bar = Self.color(plainNight.raised, own == nil ? plainPaper.bg : plainPaper.raised, tone: cards ?? tones[1])
    }

    /// `tone`: whose hue it wears over a book's light page; nil keeps `paper` there.
    fileprivate static func color(_ night: String, _ paper: String, tone: String?) -> Color {
        let reader = tone.map { UIColor(hex: AppTheme.readerPaper(paper, tone: $0)) }
        return Theme.inReader(Theme.dynamicColor(light: UIColor(hex: paper), dark: UIColor(hex: night)), reader: reader)
    }
}

/// What a theme works out to. Kept once computed: finding how strong each color can be takes
/// hundreds of contrast checks, and views ask for a page's tint on every redraw.
private struct PageLook {
    let accent: AppTheme.ResolvedAccent?
    let wash: PageWash?
    let card: Color?
    let shelfBack: (night: String, paper: String)
    let shelfHaze: Color?
    let shelfColor: (night: String, paper: String)
    let text: PageText?

    @MainActor private static var kept: [String: PageLook] = [:]

    static func of(_ theme: PageTheme) -> PageLook {
        let make = {
            PageLook(
                accent: AppTheme.resolveAccent(theme), wash: PageWash(theme),
                card: card(theme),
                shelfBack: (AppTheme.shelfBackColor(theme, .night), AppTheme.shelfBackColor(theme, .paper)),
                shelfHaze: haze(theme),
                shelfColor: (AppTheme.shelfColorBack(theme, .night), AppTheme.shelfColorBack(theme, .paper)),
                text: PageText(theme)
            )
        }
        guard Thread.isMainThread else { return make() }
        return MainActor.assumeIsolated {
            let key = "\(theme.backdrop) \(theme.accent) \(theme.accentColor ?? "") \(theme.backdropColor ?? "") \(theme.cards) \(theme.cardColor ?? "")"
            if let look = kept[key] { return look }
            if kept.count > 60 { kept.removeAll() } // dragging a color picker
            let look = make()
            kept[key] = look
            return look
        }
    }

    private static func haze(_ theme: PageTheme) -> Color? {
        guard let night = AppTheme.shelfHaze(theme, .night), let paper = AppTheme.shelfHaze(theme, .paper) else { return nil }
        return Theme.dynamic(light: UIColor(hex: paper.color, alpha: paper.alpha), dark: UIColor(hex: night.color, alpha: night.alpha))
    }

    private static func card(_ theme: PageTheme) -> Color? {
        // See-through over your own color: a pane of Night or Paper that lets some of the color,
        // and the cover glow on it, show (it comes out as AppTheme.cardFill).
        if theme.cards == .match, let own = AppTheme.trueColor(theme) {
            func pane(_ mode: AppTheme.Mode) -> UIColor { UIColor(hex: AppTheme.cardBase(mode), alpha: 1 - AppTheme.cardTint(own, mode)) }
            return Theme.dynamic(light: pane(.paper), dark: pane(.night))
        }
        guard let night = AppTheme.cardFill(theme, .night), let paper = AppTheme.cardFill(theme, .paper) else { return nil }
        return PageWash.color(night, paper, tone: AppTheme.cardTone(theme, .paper))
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

/// A theme's color behind a whole screen, filling it: a themed profile and, with your theme
/// across the app, every screen (AmbientBackground). It keeps its strength whatever the cover
/// glow is set to, so "Off" or a glow of 0 still shows it.
///
/// With a `cover` (a screen that glows with a book's art), the cover tints the color from the
/// top: it lends its hue and keeps the color's own brightness, so text reads on any cover.
/// Same as the website's CoverBackdrop.
struct ThemeWashView: View {
    let wash: PageWash
    var cover: UIImage?
    /// "Cover glow": the shelf glowing along the bottom, over the color (AmbientBackground).
    var shelf: [UIImage] = []
    /// A cover is a little softer over your color than over the app's own look (--cover-strength).
    static let coverStrength = 0.75
    /// "Calm" over your color: with only the cover's hue showing, the app's own 0.4 looked the
    /// same as Off (--calm-cover-on-color).
    static let calmCover = 0.55
    /// Customize your page > Theme > Cover glow: "cover", "calm" or "plain", and a 0–150 strength (as AmbientBackground).
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100

    var body: some View {
        let setting = style == "plain" ? 0 : Double(intensity) / 100
        ZStack {
            wash.gradient
            if let cover, setting > 0 {
                GeometryReader { geo in
                    CoverGlow(cover: cover, size: geo.size, scale: setting * Self.coverStrength, calm: Self.calmCover)
                        .blendMode(.color)
                    if style == "cover" {
                        ShelfGlow(covers: ShelfGlow.covers(cover: cover, shelf: shelf), size: geo.size, scale: setting)
                            .blendMode(.color)
                    }
                }
            }
        }
        .compositingGroup() // the covers mix with the color only, not what's behind the screen
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The backdrop behind a whole profile: its color, or a soft wash of the brand's glow for a page
/// in the app's own look (the website's GlowLayers).
struct PageBackdropView: View {
    let theme: PageTheme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let wash = theme.wash {
            ThemeWashView(wash: wash)
        } else {
            let strength = AppTheme.glowOpacity(scheme == .dark ? .night : .paper)
            ZStack {
                Theme.baseBg
                GeometryReader { geo in
                    theme.backdropGradient
                        .frame(height: geo.size.height * 0.85)
                        .opacity(strength)
                        .mask(LinearGradient(colors: [.black, .black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom))
                    theme.backdropGradient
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
}

private struct PageThemed: ViewModifier {
    let space: ProfileSpace
    /// False keeps your app's own look (backdrop, accent) instead of drawing the page's theme
    /// over it: while the page's theme hasn't loaded (it would draw the default theme), and on
    /// your own page when your theme already colors the app (it would draw the same one twice).
    var shown = true
    @State private var id = UUID()
    /// The covers this page glows with, once loaded.
    @State private var art: [UIImage] = []

    func body(content: Content) -> some View {
        Group {
            if !shown {
                content.ambientBackground()
            } else {
                themedBody(content)
            }
        }
        // Text, cards, fields and chips follow the page on screen, not only your app's theme.
        .onAppear { AppThemeStore.shared.showPage(id, tones: shown ? space.theme.tones : nil) }
        .onChange(of: shown ? space.theme : nil) { _, theme in AppThemeStore.shared.showPage(id, tones: theme?.tones) }
        .onDisappear { AppThemeStore.shared.hidePage(id) }
    }

    @ViewBuilder private func themedBody(_ content: Content) -> some View {
        let themed = content
            .environment(\.pageTheme, space.theme)
            .tint(space.theme.tint)
        let books = GlowBook.list(ProfileSpaceRules.backdropBooks(space))
        // A club's books arrive after its color does, and starting over then would move the page: a
        // colored page is the same one with books and without.
        if !books.isEmpty || space.theme.wash != nil {
            // The cover glow from the theme book (or the first Top 8 book) over the page's color,
            // with the rest of the Top 8 as the shelf glow.
            themed
                .ambientBackground(cover: art.first, shelf: Array(art.dropFirst()), page: space.theme)
                .task(id: books) {
                    let loaded = await GlowBook.art(books).images
                    if !Task.isCancelled { Motion.run { art = loaded } }
                }
        } else {
            themed
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PageBackdropView(theme: space.theme))
                .onPage(side: space.theme.side)
                .columnBackButton()
        }
    }
}

extension View {
    /// Themes a whole profile screen: backdrop behind it, accent and heading font through it.
    func pageThemed(_ space: ProfileSpace, shown: Bool = true) -> some View {
        modifier(PageThemed(space: space, shown: shown))
    }
}
