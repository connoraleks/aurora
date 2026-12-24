import AppIntents
import SwiftUI
import WidgetKit

// What Edit Widget offers on the Bookshelf widget: which books, their order, spines or covers,
// the look, and the heading. A widget added before a setting existed gets that setting's default,
// which is always how the widget looked before.

/// How the bookshelf looks. Cozy, the wooden shelf, is what every bookshelf widget had before
/// there was a choice, so widgets already on a Home Screen keep it. The glass shelves differ only
/// in what's behind them (see `WidgetBackdrop`); `glass` (cover color) keeps its old raw value so
/// a shelf already set to Glass stays as it was.
enum ShelfStyle: String, AppEnum, CaseIterable {
    case cozy, oak, white, sage, blue, plain, glassClear, glassNight, glassSoft, glass, glassTheme

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Look"
    static var caseDisplayRepresentations: [ShelfStyle: DisplayRepresentation] = [
        .cozy: "Cozy: a dark wooden shelf",
        .oak: "Oak: light wood on a cream wall",
        .white: "White: a painted shelf on a pale wall",
        .sage: "Sage: painted green",
        .blue: "Midnight blue: painted",
        .plain: "No shelf: just the books",
        .glassClear: "Glass, clear: neutral smoked glass",
        .glassNight: "Glass, night: dark with an aurora glow",
        .glassSoft: "Glass, soft cover: your book's art, muted",
        .glass: "Glass, cover color: your book's art",
        .glassTheme: "Glass, my theme: your app's colors",
    ]

    /// Glass spines on a frosted ledge.
    var isGlass: Bool {
        switch self {
        case .cozy, .oak, .white, .sage, .blue, .plain: false
        case .glassClear, .glassNight, .glassSoft, .glass, .glassTheme: true
        }
    }

    /// The painted and light wood looks' colors.
    var room: ShelfRoom? {
        switch self {
        case .oak: .oak
        case .white: .white
        case .sage: .sage
        case .blue: .blue
        default: nil
        }
    }

    var ink: Color { room.flatMap { Color(hex: $0.ink) } ?? WidgetTheme.ink }
    var inkMuted: Color { room.flatMap { Color(hex: $0.inkMuted) } ?? WidgetTheme.inkMuted }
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
    static var description = IntentDescription("Choose which books stand on the shelf, their order, spines or covers, and how the shelf looks.")

    @Parameter(title: "Books")
    var shelf: ShelfChoice?

    @Parameter(title: "Order", default: .usual)
    var order: WidgetShelfOrder

    @Parameter(title: "Show", default: .spines)
    var faces: ShelfFaces

    @Parameter(title: "Look", default: .cozy)
    var style: ShelfStyle

    @Parameter(title: "Custom title")
    var heading: String?

    @Parameter(title: "Show title", default: true)
    var showsTitle: Bool

    @Parameter(title: "Show book count", default: true)
    var showsCount: Bool
}

/// The chosen settings, as the views use them.
struct ShelfSetup {
    var shelf = WidgetSnapshot.ShelfID.year
    var order = WidgetShelfOrder.usual
    var faces = ShelfFaces.spines
    var style = ShelfStyle.cozy
    /// Your own heading; nil = the shelf's name.
    var title: String?
    var showsTitle = true
    var showsCount = true
}

extension ShelfSetup {
    init(_ intent: ShelfStyleIntent) {
        let heading = intent.heading?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.init(shelf: intent.shelf?.id ?? WidgetSnapshot.ShelfID.year, order: intent.order, faces: intent.faces, style: intent.style,
                  title: heading.isEmpty ? nil : heading, showsTitle: intent.showsTitle, showsCount: intent.showsCount)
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
        let themed = configuration.style == .glassTheme
        return ShelfEntry(entry: SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, backdrop: themed ? .theme : .cover,
                                               theme: themed ? WidgetStore.readTheme() : nil),
                          setup: ShelfSetup(configuration))
    }

    func timeline(for configuration: ShelfStyleIntent, in context: Context) async -> Timeline<ShelfEntry> {
        // "My theme" reads your app theme with the snapshot (the shelf draws no other background).
        let timeline = WidgetTimes.timeline(backdrop: configuration.style == .glassTheme ? .theme : .cover)
        let setup = ShelfSetup(configuration)
        return Timeline(entries: timeline.entries.map { ShelfEntry(entry: $0, setup: setup) }, policy: timeline.policy)
    }
}
