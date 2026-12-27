import SwiftUI

/// Your profile as your own space: a status line, a theme, a theme book, Top 8 Books and a
/// guestbook. The database decides who sees what (profile_space(), guestbook_entries RLS);
/// this holds the presets, limits and wording. Mirrors src/domain/profile-space.ts and the
/// page-* classes in src/app/globals.css.
enum ProfileSpaceRules {
    static let statusMax = 80
    static let themeNoteMax = 140
    static let guestbookMax = 280
    static let topBooksMax = 8
    /// A status line that isn't pinned stops showing after this many days.
    static let statusDays = 7

    /// Spaces folded, trimmed, cut to the limit; empty means "no status".
    static func cleanLine(_ text: String, max: Int) -> String {
        let folded = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(folded.prefix(max))
    }

    /// "Set today", "Set 3 days ago", "Pinned".
    static func statusAge(setAt: String, pinned: Bool, now: Date = Date()) -> String {
        if pinned { return "Pinned" }
        guard let set = Timestamp.date(setAt) else { return "" }
        let days = Int(floor(now.timeIntervalSince(set) / 86_400))
        if days <= 0 { return "Set today" }
        if days == 1 { return "Set yesterday" }
        return "Set \(days) days ago"
    }

    /// When an unpinned status disappears, for the editor: "Shows until Dec 22".
    static func statusUntil(setAt: String?, now: Date = Date()) -> String {
        let start = setAt.flatMap(Timestamp.date) ?? now
        let end = start.addingTimeInterval(Double(statusDays) * 86_400)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d"
        return "Shows until \(f.string(from: end))"
    }

    /// A guestbook note's time: "Just now", "5 min ago", "3 h ago", "Dec 12".
    static func noteTime(_ createdAt: String, now: Date = Date()) -> String {
        guard let at = Timestamp.date(createdAt) else { return "" }
        let minutes = Int(floor(now.timeIntervalSince(at) / 60))
        if minutes < 1 { return "Just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        if minutes < 24 * 60 { return "\(minutes / 60) h ago" }
        let calendar = Calendar(identifier: .gregorian)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = calendar.component(.year, from: at) == calendar.component(.year, from: now) ? "MMM d" : "MMM d, yyyy"
        return f.string(from: at)
    }

    static func guestbookTitle(firstName: String, isMe: Bool) -> String {
        isMe ? "Your guestbook" : "\(firstName)'s guestbook"
    }

    /// The books a theme glows with, behind the page and, across the app, behind every screen: the
    /// theme book first (or the first Top 8 book), then the rest of the Top 8. A theme with a color
    /// is tinted by them; "Book cover" is nothing but them. Empty for the app's own look, or when
    /// the viewer can't see this reader's books: then only the theme's color is left, or the
    /// Aurora glow.
    static func backdropBooks(_ space: ProfileSpace) -> [SpaceBook] {
        backdropBooks(space.theme, themeBook: space.themeBook?.book, topBooks: space.topBooks)
    }

    /// The same, from what's picked in Customize your page and "Make it yours".
    static func backdropBooks(_ settings: MyPageSettings) -> [SpaceBook] {
        backdropBooks(settings.theme, themeBook: settings.themeBook, topBooks: settings.topBooks)
    }

    private static func backdropBooks(_ theme: PageTheme, themeBook: SpaceBook?, topBooks: [SpaceBook]) -> [SpaceBook] {
        guard theme.backdrop != .glow, let lead = themeBook ?? topBooks.first else { return [] }
        return [lead] + topBooks.filter { $0.id != lead.id }
    }

    /// Under the backdrop in the editor, with any theme but the app's own: whose cover glows, and where.
    static func coverGlowLine(title: String?, appWide: Bool) -> String {
        guard let title else {
            return "Pick a theme book or a Top 8 book and your page \(appWide ? "and app glow" : "glows") with its cover."
        }
        return "Your page \(appWide ? "and app glow" : "glows") with the colors of \(title)."
    }

    static let themeBookHint = "One book that sums you up, shown big near the top of your page, with a line about it. Its cover glows behind your page and app with any theme but Book Worms."

    /// What the database's rate limit and policies mean, in words.
    static func guestbookError(_ message: String) -> String {
        if message.contains("guestbook_rate_limit") { return "You've left a lot of notes today. Try again tomorrow." }
        if message.contains("row-level security") { return "Only friends can sign this guestbook." }
        return "Couldn't post that note. Try again."
    }
}

enum PageBackdrop: String, CaseIterable, Identifiable, Codable {
    case glow, cover, library, rain, night, meadow, sunset
    /// Any color you pick (PageTheme.backdropColor).
    case custom
    var id: String { rawValue }

    /// The ready-made backdrops, in the editor's order (Custom comes after them).
    static let presets: [PageBackdrop] = [.glow, .cover, .library, .rain, .night, .meadow, .sunset]

    var label: String {
        switch self {
        case .glow: "Book Worms"
        case .cover: "Book cover"
        case .library: "Old library"
        case .rain: "Rainy window"
        case .night: "Night sky"
        case .meadow: "Meadow"
        case .sunset: "Sunset"
        case .custom: "Custom"
        }
    }

    /// Same stops as the web's .page-backdrop-* classes (Custom: PageTheme.backdropGradient).
    var gradient: LinearGradient {
        let c = { (hex: UInt32) in Color(UIColor.hex(hex)) }
        switch self {
        case .glow, .cover, .custom: return Theme.brandAurora
        case .library: return LinearGradient(colors: [c(0x7A4B26), c(0x3B2414), c(0xA0692F)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .rain: return LinearGradient(colors: [c(0x5F7D95), c(0x2C3E50), c(0x8AA3B5)], startPoint: .top, endPoint: .bottomTrailing)
        case .night: return LinearGradient(colors: [c(0x1B1F4A), c(0x0F1230), c(0x3A2F6B)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .meadow: return LinearGradient(colors: [c(0x6F9A5E), c(0x3E6B4A), c(0xC4B85E)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .sunset: return LinearGradient(colors: [c(0xF2A65A), c(0xD9645A), c(0x8A4A7A)], startPoint: .leading, endPoint: .trailing)
        }
    }
}

enum PageAccent: String, CaseIterable, Identifiable, Codable {
    case cream, rose, amber, sage, sky, lilac
    /// Any color you pick (PageTheme.accentColor), made readable in AppTheme.swift.
    case custom
    var id: String { rawValue }

    /// The ready-made accents, in the editor's order (Custom comes after them).
    static let presets: [PageAccent] = [.cream, .rose, .amber, .sage, .sky, .lilac]

    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The swatch in the editor: a tone for Night and a deeper one for Paper. Same values as
    /// .page-accent-* on the web. What a theme draws with is PageTheme.tint, which also keeps
    /// the color readable over the backdrop.
    var color: Color {
        switch self {
        case .cream, .custom: Theme.baseAccent
        case .rose: Theme.dynamic(light: .hex(0xA63F37), dark: .hex(0xEC8D82))
        case .amber: Theme.dynamic(light: .hex(0x8A5510), dark: .hex(0xEDB055))
        case .sage: Theme.dynamic(light: .hex(0x3B6849), dark: .hex(0x93C4A0))
        case .sky: Theme.dynamic(light: .hex(0x2C5C85), dark: .hex(0x86B8E2))
        case .lilac: Theme.dynamic(light: .hex(0x5C4791), dark: .hex(0xB7A2E3))
        }
    }
}

enum PageFont: String, CaseIterable, Identifiable, Codable {
    case serif, sans, rounded, mono
    var id: String { rawValue }

    var label: String {
        switch self {
        case .serif: "Classic"
        case .sans: "Clean"
        case .rounded: "Rounded"
        case .mono: "Typewriter"
        }
    }

    /// A heading in this font. Like the app's own headings, it grows with the text size.
    func font(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        Theme.display(size, weight: weight, design: design)
    }
}

/// What cards are made of: see-through (your backdrop shows), the app's own solid card, your
/// accent, or any color (PageTheme.cardColor). CARD_STYLES on the website.
enum PageCards: String, CaseIterable, Identifiable, Codable {
    case match, plain, accent, custom
    var id: String { rawValue }

    var label: String {
        switch self {
        case .match: "See-through"
        case .plain: "Solid"
        case .accent: "Accent"
        case .custom: "Custom"
        }
    }

    /// Same words as the website's CARD_HINTS.
    var hint: String {
        switch self {
        case .match: "Your backdrop shows through your cards."
        case .plain: "Dark cards on Night, light ones on Paper, whatever your backdrop is."
        case .accent: "Your cards take your accent color, deep on Night and pale on Paper so text stays easy to read."
        case .custom: "Any color you like, deep on Night and pale on Paper so text stays easy to read."
        }
    }
}

struct PageTheme: Equatable, Codable {
    var backdrop: PageBackdrop = .glow
    var accent: PageAccent = .cream
    var font: PageFont = .serif
    /// "#rrggbb" when accent is .custom, else nil.
    var accentColor: String?
    /// "#rrggbb" when backdrop is .custom, else nil.
    var backdropColor: String?
    var cards: PageCards = .match
    /// "#rrggbb" when cards is .custom, else nil.
    var cardColor: String?

    init(
        backdrop: PageBackdrop = .glow, accent: PageAccent = .cream, font: PageFont = .serif,
        accentColor: String? = nil, backdropColor: String? = nil,
        cards: PageCards = .match, cardColor: String? = nil
    ) {
        self.backdrop = backdrop
        self.accent = accent
        self.font = font
        self.accentColor = accentColor
        self.backdropColor = backdropColor
        self.cards = cards
        self.cardColor = cardColor
    }

    enum CodingKeys: String, CodingKey {
        case backdrop, accent, font
        case accentColor = "accent_color"
        case backdropColor = "backdrop_color"
        case cards = "card_style"
        case cardColor = "card_color"
    }

    /// Unknown values fall back to the defaults, as on the web; Custom needs a valid color.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        self.init(
            rawBackdrop: string(.backdrop),
            rawAccent: string(.accent),
            rawFont: string(.font),
            accentColor: string(.accentColor),
            backdropColor: string(.backdropColor),
            rawCards: string(.cards),
            cardColor: string(.cardColor)
        )
    }

    /// From a profile_pages row or profile_space() theme, with the same fallbacks as the web's parseTheme.
    init(
        rawBackdrop: String?, rawAccent: String?, rawFont: String?, accentColor: String?, backdropColor: String?,
        rawCards: String? = nil, cardColor: String? = nil
    ) {
        let accentHex = AppTheme.normalizeHex(accentColor)
        let backdropHex = AppTheme.normalizeHex(backdropColor)
        let cardHex = AppTheme.normalizeHex(cardColor)
        var b = rawBackdrop.flatMap(PageBackdrop.init(rawValue:)) ?? .glow
        var a = rawAccent.flatMap(PageAccent.init(rawValue:)) ?? .cream
        if b == .custom, backdropHex == nil { b = .glow }
        if a == .custom, accentHex == nil { a = .cream }
        var c = rawCards.flatMap(PageCards.init(rawValue:)) ?? .match
        if c == .custom, cardHex == nil { c = .match }
        self.init(
            backdrop: b,
            accent: a,
            font: rawFont.flatMap(PageFont.init(rawValue:)) ?? .serif,
            accentColor: a == .custom ? accentHex : nil,
            backdropColor: b == .custom ? backdropHex : nil,
            cards: c,
            cardColor: c == .custom ? cardHex : nil
        )
    }
}

/// A book as a profile shows it (the owner's cover art for their copy when they chose one).
struct SpaceBook: Codable, Hashable, Identifiable {
    let id: UUID
    let title: String
    let authors: [String]
    let coverUrl: String?
    var coverURL: URL? { coverUrl.flatMap(URL.init(string:)) }

    enum CodingKeys: String, CodingKey {
        case id, title, authors
        case coverUrl = "cover_url"
    }

    init(id: UUID, title: String, authors: [String], coverUrl: String?) {
        self.id = id
        self.title = title
        self.authors = authors
        self.coverUrl = coverUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        authors = (try? c.decodeIfPresent([String].self, forKey: .authors)) ?? []
        coverUrl = try? c.decodeIfPresent(String.self, forKey: .coverUrl)
    }

    /// Your own copy of a book, with the cover it shows everywhere else (ShelfEntry.coverUrl:
    /// the cover you chose, else the book's). Build your own books this way, never from the
    /// shared book alone, whose cover is the standard one.
    init(_ entry: ShelfEntry) {
        self.init(id: entry.book.id, title: entry.book.title, authors: entry.book.authors, coverUrl: entry.coverUrl)
    }
}

/// What profile_space() returns for someone's page.
struct ProfileSpace: Decodable, Equatable {
    struct Status: Decodable, Equatable {
        let text: String
        let setAt: String
        let pinned: Bool
        enum CodingKeys: String, CodingKey { case text, pinned, setAt = "set_at" }
    }

    struct ThemeBook: Decodable, Equatable {
        let book: SpaceBook
        let note: String?

        init(book: SpaceBook, note: String?) {
            self.book = book
            self.note = note
        }

        init(from decoder: Decoder) throws {
            book = try SpaceBook(from: decoder)
            let c = try decoder.container(keyedBy: Key.self)
            let note = try? c.decodeIfPresent(String.self, forKey: .note)
            self.note = (note ?? "").isEmpty ? nil : note
        }
        private enum Key: String, CodingKey { case note }
    }

    var status: Status?
    var theme = PageTheme()
    /// False when the viewer can't see this reader's library: no Top 8, no theme book.
    var showsBooks = false
    var topBooks: [SpaceBook] = []
    var themeBook: ThemeBook?
    /// How the owner arranged the page (ProfileShowcase.swift).
    var panels = PagePanels()
    var favorites = Favorites()
    var prompts: [PromptAnswer] = []
    /// Nil when there's none, or the viewer can't see this reader's library.
    var featuredReview: FeaturedReview?
    var featuredShelf: FeaturedShelf?

    static let empty = ProfileSpace()

    init(
        status: Status? = nil, theme: PageTheme = PageTheme(), showsBooks: Bool = false, topBooks: [SpaceBook] = [], themeBook: ThemeBook? = nil,
        panels: PagePanels = PagePanels(), favorites: Favorites = Favorites(), prompts: [PromptAnswer] = [],
        featuredReview: FeaturedReview? = nil, featuredShelf: FeaturedShelf? = nil
    ) {
        self.status = status
        self.theme = theme
        self.showsBooks = showsBooks
        self.topBooks = topBooks
        self.themeBook = themeBook
        self.panels = panels
        self.favorites = favorites
        self.prompts = prompts
        self.featuredReview = featuredReview
        self.featuredShelf = featuredShelf
    }

    enum CodingKeys: String, CodingKey {
        case status, theme, panels, favorites, prompts
        case showsBooks = "shows_books"
        case topBooks = "top_books"
        case themeBook = "theme_book"
        case featuredReview = "featured_review"
        case featuredShelf = "featured_shelf"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try? c.decodeIfPresent(Status.self, forKey: .status)
        theme = (try? c.decodeIfPresent(PageTheme.self, forKey: .theme)) ?? PageTheme()
        showsBooks = (try? c.decodeIfPresent(Bool.self, forKey: .showsBooks)) ?? false
        // One odd row never hides the rest.
        let rows = (try? c.decodeIfPresent([Lossy<SpaceBook>].self, forKey: .topBooks)) ?? []
        topBooks = rows.compactMap(\.value)
        themeBook = try? c.decodeIfPresent(ThemeBook.self, forKey: .themeBook)
        // A page from before the showcase migration has none of these: the usual order, nothing extra.
        panels = (try? c.decodeIfPresent(PagePanels.self, forKey: .panels)) ?? PagePanels()
        favorites = (try? c.decodeIfPresent(Favorites.self, forKey: .favorites)) ?? Favorites()
        let answers = (try? c.decodeIfPresent([Lossy<PromptAnswer>].self, forKey: .prompts)) ?? []
        prompts = ProfileShowcaseRules.cleanPrompts(answers.compactMap(\.value))
        featuredReview = try? c.decodeIfPresent(FeaturedReview.self, forKey: .featuredReview)
        featuredShelf = try? c.decodeIfPresent(FeaturedShelf.self, forKey: .featuredShelf)
    }
}

/// Decodes what it can, nil for anything else.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// A note on someone's page.
struct GuestbookNote: Decodable, Identifiable, Hashable {
    let id: UUID
    let body: String
    let createdAt: String
    let author: Person?
    /// The author's bookplate, when they made one (it signs their notes).
    var authorBookplate: Bookplate?

    enum CodingKeys: String, CodingKey {
        case id, body, author
        case createdAt = "created_at"
    }

    private enum AuthorKeys: String, CodingKey { case bookplate }

    init(id: UUID, body: String, createdAt: String, author: Person?, authorBookplate: Bookplate? = nil) {
        self.id = id
        self.body = body
        self.createdAt = createdAt
        self.author = author
        self.authorBookplate = authorBookplate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        body = try c.decode(String.self, forKey: .body)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        author = try c.decodeIfPresent(Person.self, forKey: .author)
        // Rides on the author's row; absent before the bookplate migration, or one this app can't draw.
        let nested = try? c.nestedContainer(keyedBy: AuthorKeys.self, forKey: .author)
        let plate = try? nested?.decodeIfPresent(Lossy<Bookplate>.self, forKey: .bookplate)
        authorBookplate = plate?.value
    }
}

/// How your own app looks, whoever's page you're on: picked with your page's theme (Customize
/// your page > Theme) so there's one place for it, saved with your account's settings, seen
/// only by you. The same as AppLook in src/domain/settings.ts, with the same words
/// (settings.test.ts checks them).
struct AppLook: Equatable {
    /// "night", "paper" or "system".
    var theme = "night"
    /// "cover", "calm" or "plain".
    var backdropStyle = "cover"
    /// 0 to 150 percent.
    var backdropIntensity = 100

    struct Choice: Identifiable, Equatable {
        let id: String
        let label: String
    }

    static let modes = [Choice(id: "night", label: "Night"), Choice(id: "paper", label: "Paper"), Choice(id: "system", label: "Match device")]
    static let glows = [Choice(id: "cover", label: "Full"), Choice(id: "calm", label: "Calm"), Choice(id: "plain", label: "Off")]

    static let modeHint = "For your whole app, on the website and the iPhone app. Friends see your page in the one they use."
    static let glowHint = "Only you see it."

    var mode: Choice { Self.modes.first { $0.id == theme } ?? Self.modes[0] }
    var glow: Choice { Self.glows.first { $0.id == backdropStyle } ?? Self.glows[0] }

    var glowDescription: String {
        switch backdropStyle {
        case "calm": "Only the soft wash of that cover at the top. Nothing along the bottom, nothing moving."
        case "plain": "No covers behind the page, only your backdrop."
        default: "A cover glows behind the page, with more books along the bottom: your theme book, or with the Book Worms theme the book you're reading."
        }
    }

    /// "Night, Old library": what your app is wearing, for the row in Settings (themeName on the
    /// website). `pageTheme` is nil for the app's own look.
    func name(with pageTheme: PageTheme?) -> String {
        guard let pageTheme else { return mode.label }
        return "\(mode.label), \(AppTheme.preset(for: pageTheme)?.label ?? "Your own")"
    }
}

/// Your page's settings, for the editor.
struct MyPageSettings: Equatable {
    var statusText = ""
    var statusSetAt: String?
    var statusPinned = false
    var theme = PageTheme()
    /// "Use these colors across the app": your theme also colors your own Home, Library, Social and You.
    var appWide = true
    /// False until the cards migration is live: the editor leaves that choice out.
    var cardsReady = false
    /// Night or Paper and the cover glow: your account's settings, picked here with the rest of
    /// your theme. Nil when they couldn't be loaded: the editor leaves them out.
    var look: AppLook?
    var themeBook: SpaceBook?
    var themeNote = ""
    var topBooks: [SpaceBook] = []
    /// False until the showcase migration is live: the editor leaves those sections out.
    var showcaseReady = false
    var panels = PagePanels()
    var favoriteAuthors: [String] = []
    var favoriteSeries: [String] = []
    /// Lives on your profile (Settings edits the same list); saved with the page.
    var favoriteGenres: [String] = []
    var prompts: [PromptAnswer] = []
    /// The shelf entry (your copy of the book) whose review is featured.
    var featuredReviewId: UUID?
    var featuredShelfId: UUID?
    /// False until the bookplate migration is live: the editor leaves that section out.
    var bookplateReady = false
    /// Lives on your profile; saved with the page. Nil while you have none.
    var bookplate: Bookplate?
    /// Your name, for the initials a new bookplate starts with.
    var displayName = ""
    /// False until the shelf look migration is live: the editor leaves that section out.
    var shelfLookReady = false
    /// False until the shelf back migration is live: the editor leaves that choice out, and a
    /// save doesn't write it.
    var shelfBackReady = false
    /// False until the shelf edge migration is live: the editor leaves that choice out.
    var shelfEdgeReady = false
    /// Your shelf style, its back and the keepsakes set out; saved with the page.
    var shelfLook = ShelfLook()
    /// The keepsakes your stamps have earned.
    var keepsakesEarned: [Keepsake] = []
}

extension Array {
    /// The list after moving the item at `from` to `to` (both 0-based); out of range does nothing.
    func moving(from: Int, to: Int) -> [Element] {
        guard from != to, indices.contains(from), indices.contains(to) else { return self }
        var next = self
        let item = next.remove(at: from)
        next.insert(item, at: to)
        return next
    }
}
