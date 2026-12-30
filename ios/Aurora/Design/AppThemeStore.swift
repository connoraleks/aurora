import Observation
import SwiftUI

/// Your theme across the app: the theme on your profile also colors your own Home, Library,
/// Social and You, unless you switched "Use these colors across the app" off. Only you see it there.
///
/// Theme.accent, .primary, .aurora and .display read this store, and SwiftUI's observation
/// redraws every view that read them when it changes, so a save shows everywhere at once.
/// Kept on the device per account, so the app opens in your theme before anything loads.
/// Mirrors getMyAppTheme() and .app-themed on the website.
@Observable
final class AppThemeStore {
    static let shared = AppThemeStore()

    /// Your theme, or nil for the app's own look (never set, the default, or switched off).
    private(set) var theme: PageTheme?
    /// The readable accent, its button ink, a soft tint and the hover tone; nil keeps the app's.
    private(set) var accent: Color?
    private(set) var accentInk: Color?
    private(set) var accentSoft: Color?
    private(set) var accentHover: Color?
    /// Your color behind every screen, or nil for a glow alone (Aurora's own, or Book cover's `covers`).
    private(set) var wash: PageWash?
    /// The covers every screen of yours glows with, over your theme's color: your theme book's first
    /// and then your Top 8 (AmbientBackground). Empty until they load, and in the app's own look.
    private(set) var covers: [UIImage] = []
    /// True from the moment those books are known, so the app's own red never flashes before them.
    var glowsWithCovers: Bool { !glowing.isEmpty }
    private var glowing: [GlowBook] = []
    /// Your theme's books as last known, for whichever theme is on.
    private var books: [GlowBook] = []
    @ObservationIgnored private var loadingCovers: Task<Void, Never>?
    /// A cover didn't load (offline, say), so the next update tries again.
    @ObservationIgnored private var missedCover = false
    /// What your cards are filled with, or nil when they're see-through (Theme > Cards).
    private(set) var card: Color?
    private(set) var headingDesign: Font.Design = .serif
    /// Your page's theme as last saved on this device, shown across the app or not: your
    /// profile opens in it before the network answers (PersonView).
    private(set) var savedTheme: PageTheme?

    /// The profiles on screen and what each draws with (nil: it shows your app's look).
    private var pages: [(id: UUID, tones: PageTones?)] = []
    /// Your app's own.
    private var tones = PageTones(washed: false, card: nil)
    private var shownTones: PageTones { pages.last?.tones ?? tones }

    /// True while what's on screen, or its cards, is filled with a theme's color, yours or a
    /// friend's: text, fields and chips then use the tones that read on it (Theme.Washed).
    var onWash: Bool { shownTones.washed }
    /// What cards on screen are filled with, yours or a friend's; nil when they're see-through.
    var shownCard: Color? { shownTones.card }

    /// Whether text straight on the page on screen is light or dark, when that page is a color
    /// somebody picked: the windows wear this side, and cards go back to Night or Paper
    /// (PageGround.swift). Nil otherwise.
    var shownSide: ColorScheme? { shownTones.side }
    /// Its text there; nil keeps Theme.Washed or the app's own.
    var shownText: PageText? { shownTones.text }
    /// The same for your app's own pages, whatever is on screen.
    var side: ColorScheme? { tones.side }

    /// Your own theme, whatever page is on screen: it fills the app's page or its cards with a
    /// color, and that color needs the firmer text tones.
    var fillsForms: Bool { wash != nil || card != nil }
    /// Whether a form is drawn in the app's own colors and not the system's: with your theme, and
    /// always on Paper, where the system's rows are pure white on our warm page.
    func fillsForms(in scheme: ColorScheme) -> Bool { fillsForms || scheme == .light }
    var washesApp: Bool { tones.washed }
    /// The color of glass and floating buttons (the readers' controls, the Duo's rail, a
    /// cover's buttons): your page's color, or your cards' when only those have one. Nil leaves
    /// them the system's own glass.
    var barTint: Color? { washesApp ? wash?.bar ?? card : nil }

    /// The tab on show in the Duo's rail: its symbol and name, and the round mark behind them.
    struct TabMark {
        let ink: Color
        let fill: Color
        var ring = Color.clear
    }

    /// Your accent, on a tint of it. Over the color of a friend's or a club's page, though, the
    /// rail is clear glass that takes on that color, where your accent can be as good as
    /// unreadable (2.7 to 1): there it's ink like the other tabs, on a quieter patch of glass
    /// ringed in the page's accent.
    var tabMark: TabMark {
        guard barTint == nil, let page = pages.last?.tones, page.washed else {
            return TabMark(ink: Theme.accent, fill: Theme.accent.opacity(0.18))
        }
        // The side of the glass away from the ink, so the words read at least as well as the others.
        let fill = Theme.dynamic(light: UIColor(white: 1, alpha: 0.35), dark: UIColor(white: 0, alpha: 0.3))
        return TabMark(ink: Theme.ink, fill: fill, ring: page.accent ?? Theme.accent)
    }

    /// True while a profile is on screen, so the tones above may be a friend's.
    var showsPage: Bool { !pages.isEmpty }

    func showPage(_ id: UUID, tones: PageTones?) {
        if let i = pages.firstIndex(where: { $0.id == id }) { pages[i].tones = tones } else { pages.append((id, tones)) }
    }

    func hidePage(_ id: UUID) {
        guard pages.contains(where: { $0.id == id }) else { return }
        pages.removeAll { $0.id == id }
    }

    private var userId: UUID?

    private struct Saved: Codable {
        var theme: PageTheme
        var appWide: Bool
        /// Nil when saved by a version that didn't keep them.
        var books: [GlowBook]?
    }

    private static func key(_ userId: UUID) -> String { "appTheme.\(userId.uuidString)" }

    /// The theme this device last saw for this account, before the network answers.
    func restore(userId: UUID) {
        self.userId = userId
        guard let data = UserDefaults.standard.data(forKey: Self.key(userId)),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
            savedTheme = nil
            books = []
            apply(nil)
            return
        }
        savedTheme = saved.theme
        books = saved.books ?? []
        apply(saved.appWide ? saved.theme : nil)
    }

    /// Your theme as you saved it: shown across the app when `appWide`, remembered either way.
    /// `books` is what it glows with (ProfileSpaceRules.backdropBooks); nil keeps the ones already
    /// known.
    func update(theme: PageTheme, appWide: Bool, books: [SpaceBook]? = nil) {
        if let books { self.books = GlowBook.list(books) }
        if let userId, let data = try? JSONEncoder().encode(Saved(theme: theme, appWide: appWide, books: self.books)) {
            UserDefaults.standard.set(data, forKey: Self.key(userId))
        }
        if savedTheme != theme { savedTheme = theme }
        apply(appWide ? theme : nil)
    }

    /// Signed out: back to the app's own look, and this account's copy is forgotten.
    func clear() {
        if let userId { UserDefaults.standard.removeObject(forKey: Self.key(userId)) }
        userId = nil
        savedTheme = nil
        books = []
        apply(nil)
    }

    private func apply(_ next: PageTheme?) {
        let shown = next.flatMap { AppTheme.isCustomized($0) ? $0 : nil }
        // The widgets' "My theme" background follows what the app shows (a no-op when unchanged).
        WidgetThemeSync.store(shown)
        glow(with: (shown?.backdrop ?? .glow) == .glow ? [] : books)
        guard shown != theme else { return }
        theme = shown
        let resolved = shown?.resolvedAccent
        wash = shown?.wash
        card = shown?.card
        tones = shown?.tones ?? PageTones(washed: false, card: nil)
        let washed = tones.washed
        accent = resolved.map(\.color)
        accentInk = resolved == nil ? nil : Theme.dynamic(light: .hex(0xFFFAF5), dark: .hex(0x1D1611))
        // Straight on a color you picked, soft badges are only as strong as text on them allows.
        let side = tones.side == .dark ? AppTheme.Mode.night : .paper
        let pageSoft = shown.flatMap { AppTheme.textTones($0, .page)?.soft } ?? AppTheme.soft(side)
        accentSoft = resolved.map {
            // Over a color, Night's soft tint is a deep shade of the accent, so accent text reads on it.
            let night = washed ? UIColor(hex: AppTheme.softColor($0.night, .night), alpha: AppTheme.soft(.night)) : UIColor(hex: $0.night, alpha: 0.16)
            let paper = UIColor(hex: $0.paper, alpha: AppTheme.soft(.paper))
            return $0.placed(page: { UIColor(hex: AppTheme.softColor($0, side), alpha: pageSoft) }, night: { _ in night }, paper: { _ in paper })
        }
        accentHover = resolved.map {
            let lighter: (String) -> UIColor = { UIColor(hex: AppTheme.mix($0, "#ffffff", 0.18)) }
            let darker: (String) -> UIColor = { UIColor(hex: AppTheme.mix($0, "#000000", 0.15)) }
            return $0.placed(page: side == .night ? lighter : darker, night: lighter, paper: darker)
        }
        headingDesign = shown?.font.design ?? .serif
    }

    /// Loads the covers the app glows with, keeping the last ones on screen until the new ones are in.
    private func glow(with next: [GlowBook]) {
        guard next != glowing || missedCover else { return }
        loadingCovers?.cancel()
        glowing = next
        missedCover = false
        guard !next.isEmpty else {
            covers = []
            return
        }
        loadingCovers = Task { @MainActor [weak self] in
            let art = await GlowBook.art(next)
            guard let self, !Task.isCancelled else { return }
            withAnimation { self.covers = art.images }
            self.missedCover = art.missed
        }
    }

    /// A backdrop's stops as a gradient, corner to corner like the website's.
    static func gradient(_ stops: [String]) -> LinearGradient {
        LinearGradient(colors: stops.map { Color(UIColor(hex: $0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A book a theme glows with. One with no cover, or whose cover didn't load, glows in its
/// placeholder's color and keeps its place, so your theme book always leads (CoverWash on the website).
struct GlowBook: Codable, Hashable {
    let title: String
    let cover: URL?

    /// The lead and up to six along the bottom (ShelfGlow).
    static func list(_ books: [SpaceBook]) -> [GlowBook] {
        books.prefix(7).map { GlowBook(title: $0.title, cover: $0.coverUrl.flatMap(URL.init(string:))) }
    }

    /// An image for each book, in order. `missed`: a cover that should be there didn't load.
    @MainActor static func art(_ books: [GlowBook]) async -> (images: [UIImage], missed: Bool) {
        var images: [UIImage] = []
        var missed = false
        for book in books {
            var image: UIImage?
            if let cover = book.cover {
                image = await CoverLoader.image(for: cover)
                if image == nil { missed = true }
            }
            images.append(image ?? book.placeholder)
        }
        return (images, missed)
    }

    private var placeholder: UIImage {
        let colors = CoverArt.tone(for: title).map(\.cgColor)
        let size = CGSize(width: 20, height: 30)
        return UIGraphicsImageRenderer(size: size).image { context in
            guard let tone = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) else { return }
            context.cgContext.drawLinearGradient(tone, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
}

/// Your app's accent, pill and pill text as they are now, carried down the environment so
/// pieces that SwiftUI draws outside a view's body (the shape styles in PageTheming.swift)
/// redraw the moment your theme changes. Nil outside the app's root (previews, widgets).
struct AppThemeColors: Equatable {
    var accent: Color
    var primary: Color
    var primaryInk: Color
}

private struct AppThemeColorsKey: EnvironmentKey {
    static let defaultValue: AppThemeColors? = nil
}

extension EnvironmentValues {
    var appThemeColors: AppThemeColors? {
        get { self[AppThemeColorsKey.self] }
        set { self[AppThemeColorsKey.self] = newValue }
    }
}

/// Puts your theme's colors at the top of the app. Its body reads AppThemeStore, so a save
/// re-runs it and the new colors flow to every screen and open sheet straight away.
private struct CarriesAppThemeColors: ViewModifier {
    @AppStorage(AppearancePrefs.themeKey) private var mode = "system"

    func body(content: Content) -> some View {
        let side = AppThemeStore.shared.shownSide
        let picked = AppearancePrefs.colorScheme(for: mode)
        // Theme.accent, .primary and .primaryInk read AppThemeStore; read here, in a view's
        // body, Observation re-runs this when they change.
        content
            .environment(\.appThemeColors, AppThemeColors(accent: Theme.accent, primary: Theme.primary, primaryInk: Theme.primaryInk))
            .tint(Theme.accent)
            .environment(\.pageSide, side)
            .environment(\.isOnPage, side != nil)
            .environment(\.cardScheme, picked ?? DeviceScheme.shared.current)
            // Customize your page > Theme (Night / Paper / Match device), synced with the website.
            // On a color you picked, the page's own side; its cards go back to that choice.
            .preferredColorScheme(side ?? picked)
            // Open sheets follow too (see applyToWindows).
            .onChange(of: [side, picked], initial: true) { AppearancePrefs.applyToWindows(side ?? picked, onPage: side != nil) }
            .onAppear { DeviceScheme.shared.watch() }
    }
}

extension View {
    /// Your theme across the app, live: the accent as the tint and in the environment, and the
    /// windows in Night or Paper, or in the side your page's own color needs.
    func carriesAppThemeColors() -> some View {
        modifier(CarriesAppThemeColors())
    }
}

extension AppTheme.ResolvedAccent {
    /// The fitted tones as one color that follows Night / Paper, and knows when it is straight on
    /// a page of a color you picked.
    var color: Color { placed(page: { UIColor(hex: $0) }, night: { UIColor(hex: $0) }, paper: { UIColor(hex: $0) }) }

    func placed(page onPage: (String) -> UIColor, night onNight: (String) -> UIColor, paper onPaper: (String) -> UIColor) -> Color {
        guard let page else { return Theme.dynamic(light: onPaper(paper), dark: onNight(night)) }
        return Color(Theme.placed(page: onPage(page), night: onNight(night), paper: onPaper(paper)))
    }
}

extension PageFont {
    var design: Font.Design {
        switch self {
        case .serif: .serif
        case .sans: .default
        case .rounded: .rounded
        case .mono: .monospaced
        }
    }
}

extension UIColor {
    /// From "#rrggbb" (AppTheme's colors).
    convenience init(hex: String, alpha: CGFloat = 1) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }
}
