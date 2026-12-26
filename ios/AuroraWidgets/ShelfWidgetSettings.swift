import AppIntents
import SwiftUI
import WidgetKit

// What Edit Widget offers on the Bookshelf widget: which books, their order, spines or covers,
// the shelf, the background and the heading. A widget added before a setting existed gets that setting's default,
// which is always how the widget looked before.

/// What the books stand on. Walnut (`cozy`) is what every bookshelf widget had before there was a
/// choice. This setting used to pick the background too, so four more glass shelves are still here,
/// last in the list, for the widgets set to them: with Background left on Match the shelf they look
/// as they did. Never rename a case: its raw value is what a Home Screen remembers.
enum ShelfStyle: String, AppEnum, CaseIterable {
    case cozy, oak, white, black, themeMain, themeAccent, blush, mustard, terracotta, sage, blue, burgundy, plum, glassClear, plain
    case glassNight, glassSoft, glass, glassTheme

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Shelf"
    static var caseDisplayRepresentations: [ShelfStyle: DisplayRepresentation] = [
        .cozy: "Walnut",
        .oak: "Oak",
        .white: "White",
        .black: "Black",
        .themeMain: "My app theme's main color",
        .themeAccent: "My app theme's accent",
        .blush: "Blush",
        .mustard: "Mustard yellow",
        .terracotta: "Terracotta",
        .sage: "Sage green",
        .blue: "Midnight blue",
        .burgundy: "Burgundy",
        .plum: "Plum",
        .glassClear: "Glass",
        .plain: "No shelf",
        .glassNight: "Glass, night glow",
        .glassSoft: "Glass, your book's cover, muted",
        .glass: "Glass, your book's cover",
        .glassTheme: "Glass, my app theme",
    ]

    /// Glass spines on a frosted ledge.
    var isGlass: Bool {
        switch self {
        case .glassClear, .glassNight, .glassSoft, .glass, .glassTheme: true
        default: false
        }
    }

    /// The board's colors; nil for walnut, glass and no shelf, which are drawn their own way, and
    /// for a theme with no main color, which gets walnut.
    func board(_ theme: WidgetAppTheme?) -> ShelfBoardColors? {
        switch self {
        case .oak: .oak
        case .white: .white
        case .black: .black
        case .themeMain: ShelfBoardColors.painted(theme?.mainColor)
        case .themeAccent: ShelfBoardColors.painted(theme?.accentColor ?? WidgetAppTheme.amber)
        case .blush: .blush
        case .mustard: .mustard
        case .terracotta: .terracotta
        case .sage: .sage
        case .blue: .blue
        case .burgundy: .burgundy
        case .plum: .plum
        case .cozy, .plain, .glassClear, .glassNight, .glassSoft, .glass, .glassTheme: nil
        }
    }

    /// The background that goes with it: Match the shelf. A shelf in your theme's main color goes on
    /// its accent, and one in the accent on My app theme (see `ShelfSetup.backdrop(on:)`). Mustard and
    /// terracotta go on cream, as they'd vanish on themselves.
    var background: ShelfBackground {
        switch self {
        case .cozy: .brown
        case .oak, .mustard, .terracotta: .cream
        case .white: .gray
        case .black: .black
        case .themeMain: .themeAccent
        case .themeAccent: .theme
        case .blush: .blush
        case .sage: .sage
        case .blue: .blue
        case .burgundy: .burgundy
        case .plum: .plum
        case .plain, .glassNight: .night
        case .glassClear: .smoked
        case .glassSoft: .softCover
        case .glass: .cover
        case .glassTheme: .theme
        }
    }
}

/// What's behind the books. My app theme's main color was here too until it became the same wall as My
/// app theme (Connor, 2026-12-26). A Bookshelf set to it has "themeMain" saved. iOS 27 still hands that over,
/// so it's drawn as My app theme until the widget is next edited; iOS 17 drops it for Match the shelf.
enum ShelfBackground: String, AppEnum, CaseIterable {
    case match, brown, black, cream, gray, themeAccent, blush, mustard, terracotta, sage, blue, burgundy, plum
    case smoked, night, cover, softCover, theme

    init?(rawValue: String) {
        guard let known = Self.allCases.first(where: { $0.rawValue == rawValue }) ?? (rawValue == "themeMain" ? .theme : nil) else { return nil }
        self = known
    }

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static var caseDisplayRepresentations: [ShelfBackground: DisplayRepresentation] = [
        .match: "Match the shelf",
        .brown: "Dark brown",
        .black: "Black",
        .cream: "Cream",
        .gray: "Pale gray",
        .themeAccent: "My app theme's accent",
        .blush: "Blush",
        .mustard: "Mustard yellow",
        .terracotta: "Terracotta",
        .sage: "Sage green",
        .blue: "Midnight blue",
        .burgundy: "Burgundy",
        .plum: "Plum",
        .smoked: "Smoked glass",
        .night: "Night glow",
        .cover: "Your book's cover",
        .softCover: "Your book's cover, muted",
        .theme: "My app theme",
    ]

    /// The plain colors, and your app theme's own; nil for the ones drawn their own way, which are all
    /// dark, and for a theme with no color of its own.
    func wall(_ theme: WidgetAppTheme?) -> ShelfWall? {
        switch self {
        case .black: .black
        case .cream: .cream
        case .gray: .gray
        case .themeAccent: ShelfWall.painted(theme?.accentColor ?? WidgetAppTheme.amber)
        case .blush: .blush
        case .mustard: .mustard
        case .terracotta: .terracotta
        case .sage: .sage
        case .blue: .blue
        case .burgundy: .burgundy
        case .plum: .plum
        case .theme: theme?.wall
        case .match, .brown, .smoked, .night, .cover, .softCover: nil
        }
    }

    /// A book's art can be behind it (My app theme may be Book cover), so the count needs the full ink.
    var showsArt: Bool { self == .cover || self == .softCover || self == .theme }
}

enum ShelfFaces: String, AppEnum {
    case spines, covers

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static var caseDisplayRepresentations: [ShelfFaces: DisplayRepresentation] = [
        .spines: "Spines",
        .covers: "Covers",
    ]
}

extension WidgetShelfOrder: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Order"
    static var caseDisplayRepresentations: [WidgetShelfOrder: DisplayRepresentation] = [
        .usual: "Shelf order",
        .newest: "Newest finished first",
        .author: "Author",
        .series: "Series",
        .title: "Title",
        .color: "Color",
    ]
}

/// A shelf to pick in Edit Widget: this year's, one of the Library's, or one of your own.
struct ShelfChoice: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Shelf"
    static var defaultQuery = ShelfChoiceQuery()

    /// See `WidgetSnapshot.ShelfID`; a custom shelf's id in lowercase.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static let year = ShelfChoice(id: WidgetSnapshot.ShelfID.year, name: WidgetSnapshot.ShelfID.name(WidgetSnapshot.ShelfID.year) ?? "")
}

struct ShelfChoiceQuery: EntityQuery {
    /// A shelf that's gone keeps its place, so the widget can say so instead of quietly showing another.
    func entities(for identifiers: [String]) async throws -> [ShelfChoice] {
        let known = choices()
        return identifiers.map { id in known.first { $0.id == id } ?? ShelfChoice(id: id, name: "A shelf you removed") }
    }

    func suggestedEntities() async throws -> [ShelfChoice] { choices() }

    func defaultResult() async -> ShelfChoice? { .year }

    private func choices() -> [ShelfChoice] {
        let own = (WidgetStore.read()?.shelves ?? []).filter { WidgetSnapshot.ShelfID.name($0.id) == nil }
        return WidgetSnapshot.ShelfID.all.map { ShelfChoice(id: $0, name: WidgetSnapshot.ShelfID.name($0) ?? $0) }
            + own.map { ShelfChoice(id: $0.id, name: $0.name) }
    }
}

/// The settings. Keeps the name it had when Style was the only one: a new name would reset every
/// bookshelf already on a Home Screen.
struct ShelfStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Bookshelf"
    static var description = IntentDescription("Choose which books stand on the shelf, their order, spines or covers, the shelf and the background.")

    @Parameter(title: "Books")
    var shelf: ShelfChoice?

    @Parameter(title: "Order", default: .usual)
    var order: WidgetShelfOrder

    @Parameter(title: "Show", default: .spines)
    var faces: ShelfFaces

    /// No options provider, even to hide the older glass shelves: iOS then stores the setting another
    /// way, and widgets set before it lose their look on the update (tried on iOS 17.0).
    @Parameter(title: "Shelf", default: .cozy)
    var style: ShelfStyle

    @Parameter(title: "Background", default: .match)
    var background: ShelfBackground

    @Parameter(title: "Custom title")
    var heading: String?

    @Parameter(title: "Show title", default: true)
    var showsTitle: Bool

    @Parameter(title: "Show book count", default: true)
    var showsCount: Bool

    @Parameter(title: "Outline books left in your goal", default: true)
    var showsOutlines: Bool
}

/// The chosen settings, as the views use them.
struct ShelfSetup {
    var shelf = WidgetSnapshot.ShelfID.year
    var order = WidgetShelfOrder.usual
    var faces = ShelfFaces.spines
    var style = ShelfStyle.cozy
    var background = ShelfBackground.match
    /// Your own heading; nil = the shelf's name.
    var title: String?
    var showsTitle = true
    var showsCount = true
    /// The dashed outlines for the rest of the yearly goal.
    var showsOutlines = true

    /// What's drawn behind the books: the chosen background, or the shelf's own. A shelf in your
    /// theme's accent keeps walnut's brown behind it while your theme has no color of its own.
    func backdrop(on theme: WidgetAppTheme?) -> ShelfBackground {
        guard background == .match else { return background }
        return style == .themeAccent && theme?.wall == nil ? .brown : style.background
    }
    /// Darker behind the heading, so it reads over a white cover (4.5:1). The older glass shelves,
    /// which are on Match the shelf, keep the shade they had.
    var deepens: Bool { background != .match }
    /// Drawn with your app theme, which is then read with the snapshot.
    var usesTheme: Bool {
        style == .themeMain || style == .themeAccent || [.theme, .themeAccent].contains(background == .match ? style.background : background)
    }
}

extension ShelfSetup {
    init(_ intent: ShelfStyleIntent) {
        let heading = intent.heading?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.init(shelf: intent.shelf?.id ?? WidgetSnapshot.ShelfID.year, order: intent.order, faces: intent.faces, style: intent.style,
                  background: intent.background, title: heading.isEmpty ? nil : heading, showsTitle: intent.showsTitle,
                  showsCount: intent.showsCount, showsOutlines: intent.showsOutlines)
    }
}

struct ShelfEntry: TimelineEntry {
    let entry: SnapshotEntry
    let setup: ShelfSetup
    var date: Date { entry.date }
}

/// The same timeline as the other snapshot widgets, with the chosen settings.
struct ShelfProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShelfEntry {
        ShelfEntry(entry: SnapshotEntry(date: Date(), snapshot: .sample), setup: ShelfSetup())
    }

    func snapshot(for configuration: ShelfStyleIntent, in context: Context) async -> ShelfEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        let setup = ShelfSetup(configuration)
        let themed = setup.usesTheme
        return ShelfEntry(entry: SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, backdrop: themed ? .theme : .cover,
                                               theme: themed ? WidgetStore.readTheme() : nil),
                          setup: setup)
    }

    func timeline(for configuration: ShelfStyleIntent, in context: Context) async -> Timeline<ShelfEntry> {
        let setup = ShelfSetup(configuration)
        // `backdrop` only says whether to read your theme: the shelf draws its own background.
        let timeline = WidgetTimes.timeline(backdrop: setup.usesTheme ? .theme : .cover)
        return Timeline(entries: timeline.entries.map { ShelfEntry(entry: $0, setup: setup) }, policy: timeline.policy)
    }
}
