import AppIntents
import WidgetKit

/// One moment of widget content: the snapshot as of `date`.
struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// The book picked in the widget's settings (Continue reading only). Nil means "current book".
    var selectedBookId: UUID?
    /// How much one tap of + adds (Continue reading's settings).
    var pagesPerTap = 10
    var minutesPerTap = 15
    /// The background picked in Edit Widget (Continue reading, Book and stats).
    var backdrop: WidgetBackdrop = .cover
    /// Your app theme, read only when the background is "My theme".
    var theme: WidgetAppTheme?

    /// The accent colors to draw with: your theme's on "My theme", else the app's own.
    var palette: WidgetPalette { backdrop == .theme ? WidgetPalette(theme: theme) : .standard }

    /// The last widget log, while its Undo is still offered.
    var undo: WidgetSnapshot.LastLog? {
        guard let last = snapshot?.lastLog, date < last.at.addingTimeInterval(WidgetActions.undoWindow) else { return nil }
        return last
    }

    var book: WidgetSnapshot.Book? { snapshot?.book(id: selectedBookId) }
    var otherBooks: [WidgetSnapshot.Book] { (snapshot?.reading ?? []).filter { $0.id != book?.id } }
    var streak: (current: Int, atRisk: Bool)? { snapshot?.streak?.value(on: date) }
    /// False when the build has no App Group, so there is nothing to show yet.
    var isSetUp: Bool { snapshot != nil }
}

enum WidgetTimes {
    /// Now, then the next two midnights: the streak and "Done by …" copy change at midnight,
    /// everything else changes only when the app writes a new snapshot (and reloads us).
    static func dates(from now: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let next = [1, 2].compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        return [now] + next
    }

    static func timeline(selectedBookId: UUID? = nil, pagesPerTap: Int = 10, minutesPerTap: Int = 15,
                         backdrop: WidgetBackdrop = .cover) -> Timeline<SnapshotEntry> {
        let snapshot = WidgetStore.read()
        var times = dates()
        // Take "Logged 10 pages · Undo" down when its time is up.
        if let last = snapshot?.lastLog {
            let end = last.at.addingTimeInterval(WidgetActions.undoWindow)
            if end > times[0] { times.append(end) }
        }
        let theme = backdrop == .theme ? WidgetStore.readTheme() : nil
        let entries = times.sorted().map {
            SnapshotEntry(date: $0, snapshot: snapshot, selectedBookId: selectedBookId, pagesPerTap: pagesPerTap, minutesPerTap: minutesPerTap,
                          backdrop: backdrop, theme: theme)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

/// For the goal and streak widgets, which have no settings.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot = WidgetStore.read()
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview && (snapshot?.reading.isEmpty ?? true) ? .sample : snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        completion(WidgetTimes.timeline())
    }
}

/// For the Cover widget, which can be pinned to one book.
struct ReadingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: SelectBookIntent, in context: Context) async -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        return SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, selectedBookId: configuration.book?.id,
                             pagesPerTap: configuration.pages.rawValue, minutesPerTap: configuration.minutes.rawValue)
    }

    func timeline(for configuration: SelectBookIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        WidgetTimes.timeline(selectedBookId: configuration.book?.id, pagesPerTap: configuration.pages.rawValue, minutesPerTap: configuration.minutes.rawValue)
    }
}

/// For Continue reading: a book, step sizes and a background.
struct ContinueReadingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: ContinueReadingIntent, in context: Context) async -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        return SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, selectedBookId: configuration.book?.id,
                             pagesPerTap: configuration.pages.rawValue, minutesPerTap: configuration.minutes.rawValue,
                             backdrop: configuration.background, theme: configuration.background == .theme ? WidgetStore.readTheme() : nil)
    }

    func timeline(for configuration: ContinueReadingIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        WidgetTimes.timeline(selectedBookId: configuration.book?.id, pagesPerTap: configuration.pages.rawValue,
                             minutesPerTap: configuration.minutes.rawValue, backdrop: configuration.background)
    }
}

/// For the Cover widget: a book, step sizes, and whether the panel takes your theme's colors.
struct CoverProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: CoverIntent, in context: Context) async -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        let backdrop = configuration.colors.backdrop
        return SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, selectedBookId: configuration.book?.id,
                             pagesPerTap: configuration.pages.rawValue, minutesPerTap: configuration.minutes.rawValue,
                             backdrop: backdrop, theme: backdrop == .theme ? WidgetStore.readTheme() : nil)
    }

    func timeline(for configuration: CoverIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        WidgetTimes.timeline(selectedBookId: configuration.book?.id, pagesPerTap: configuration.pages.rawValue,
                             minutesPerTap: configuration.minutes.rawValue, backdrop: configuration.colors.backdrop)
    }
}

// MARK: - Picking a book

struct SelectBookIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose a book"
    static var description = IntentDescription("Show one book, or whatever you're reading now.")

    @Parameter(title: "Book")
    var book: BookEntity?

    @Parameter(title: "Pages per tap", default: .ten)
    var pages: PagesPerTap

    @Parameter(title: "Minutes per tap (audiobooks)", default: .fifteen)
    var minutes: MinutesPerTap
}

/// Continue reading's settings: Choose a book's, plus the background. (The Cover widget has its
/// own CoverIntent: its background is always the cover's art.)
struct ContinueReadingIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Continue reading"
    static var description = IntentDescription("Show one book, or whatever you're reading now.")

    @Parameter(title: "Book")
    var book: BookEntity?

    @Parameter(title: "Pages per tap", default: .ten)
    var pages: PagesPerTap

    @Parameter(title: "Minutes per tap (audiobooks)", default: .fifteen)
    var minutes: MinutesPerTap

    @Parameter(title: "Background", default: .cover)
    var background: WidgetBackdrop
}

/// The Cover widget's settings: Choose a book's, plus Colors. The art always fills the tile;
/// Colors picks what the glass panel under the words is tinted with. My theme is the default, so
/// a Cover widget follows your app theme as soon as you have one (without one it looks exactly
/// like Cover).
struct CoverIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Cover"
    static var description = IntentDescription("Show one book, or whatever you're reading now.")

    @Parameter(title: "Book")
    var book: BookEntity?

    @Parameter(title: "Pages per tap", default: .ten)
    var pages: PagesPerTap

    @Parameter(title: "Minutes per tap (audiobooks)", default: .fifteen)
    var minutes: MinutesPerTap

    @Parameter(title: "Colors", default: .theme)
    var colors: CoverColors
}

enum CoverColors: String, AppEnum {
    case theme, cover

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Colors"
    static var caseDisplayRepresentations: [CoverColors: DisplayRepresentation] = [
        .theme: "My theme: your app's colors",
        .cover: "Cover: your book's own colors",
    ]

    /// The entry's background setting: the Cover widget always draws the art, so `.theme` only
    /// tints the panel and the accent (see CoverWidgetView).
    var backdrop: WidgetBackdrop { self == .theme ? .theme : .cover }
}

enum PagesPerTap: Int, AppEnum {
    case ten = 10, twentyFive = 25, fifty = 50

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Pages per tap"
    static var caseDisplayRepresentations: [PagesPerTap: DisplayRepresentation] = [
        .ten: "10 pages", .twentyFive: "25 pages", .fifty: "50 pages",
    ]
}

enum MinutesPerTap: Int, AppEnum {
    case fifteen = 15, thirty = 30

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Minutes per tap"
    static var caseDisplayRepresentations: [MinutesPerTap: DisplayRepresentation] = [
        .fifteen: "15 minutes", .thirty: "30 minutes",
    ]
}

struct BookEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Book"
    static var defaultQuery = BookQuery()

    let id: UUID
    let title: String
    let author: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: author.isEmpty ? nil : "\(author)")
    }

    init(_ book: WidgetSnapshot.Book) {
        id = book.id
        title = book.title
        author = book.authorLine
    }
}

/// Offers the books on the reader's Currently reading shelf, from the snapshot.
struct BookQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [BookEntity] {
        books().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [BookEntity] {
        books()
    }

    private func books() -> [BookEntity] {
        (WidgetStore.read()?.reading ?? []).map(BookEntity.init)
    }
}

// MARK: - Sample data for previews and the widget gallery

extension WidgetSnapshot {
    /// Title, author, pages and genre.
    private static let sampleSpines: [(String, String, Int, String?)] = [
        ("Night Orchard", "Ines Calder", 412, "fantasy"), ("Iron Gardens", "Theo Marsh", 688, "science-fiction"),
        ("Salt and Silver", "Ada Okafor", 304, "historical-fiction"), ("The Lantern Year", "M. Hale", 356, "literary-fiction"),
        ("Paper Moons", "J. Ruiz", 248, "poetry"), ("Low Tide", "Priya Nair", 322, "mystery"),
        ("A House of Rooks", "Owen Vale", 540, "horror"), ("Glasswork", "Lena Fox", 276, nil),
        ("Field Notes", "Sam Birch", 198, "memoir"), ("The Quiet Engine", "Theo Marsh", 460, "science-fiction"),
        ("Ember Street", "Cole Dane", 384, "thriller"), ("North of Here", "Ada Okafor", 330, "literary-fiction"),
        ("Small Hours", "Rosa Lind", 290, "humor"), ("Brightwater", "Ines Calder", 726, "fantasy"),
        ("The Cartographer", "Hugh Penn", 368, "history"), ("Wild Thyme", "Nell Ash", 220, "cooking"),
        ("Second Winter", "Cole Dane", 610, "dystopian"), ("Ashes & Ink", "Priya Nair", 344, "mystery"),
    ]

    static let sample = WidgetSnapshot(
        reading: [
            Book(id: UUID(), bookId: UUID(), title: "Saltwater Hymns", authors: ["Ada Okafor"], percent: 41,
                 remaining: "200 pages left", finishText: "Done by Saturday at your pace", coverFile: nil,
                 format: "physical", totalPages: 340),
            Book(id: UUID(), bookId: UUID(), title: "The Long Quiet", authors: ["M. Hale"], percent: 64,
                 remaining: "2h 10m left", finishText: nil, coverFile: nil),
            Book(id: UUID(), bookId: UUID(), title: "Fern Country", authors: ["J. Ruiz"], percent: 12,
                 remaining: nil, finishText: nil, coverFile: nil),
        ],
        goal: Goal(year: 2026, target: 24, finished: 18, paceText: "Right on track"),
        streak: Streak(current: 12, atRisk: false, day: Streak.dayFormatter.string(from: Date()), longest: 30),
        updatedAt: Date(),
        rings: [
            Ring(key: "today", label: "Today", value: 14, target: 20, caption: "14 of 20 pages"),
            Ring(key: "week", label: "This week", value: 4, target: 5, caption: "4 of 5 days"),
            Ring(key: "streak", label: "Streak", value: 12, target: 14, caption: "12 of 14 days"),
        ],
        finished: sampleSpines.map { Spine(title: $0.0, tint: nil, author: $0.1, pages: $0.2, genre: $0.3) },
        days: zip([22, 0, 35, 18, 41, 9, 14], [0, 1500, 0, 0, 1200, 0, 0]).enumerated().map { i, amount in
            let day = Calendar.current.date(byAdding: .day, value: i - 6, to: Calendar.current.startOfDay(for: Date())) ?? Date()
            // About half a page per listened minute, as a typical audiobook works out.
            return Day(date: Streak.dayFormatter.string(from: day), pages: amount.0, seconds: amount.1, percent: 0, listenedPages: amount.1 / 120)
        }
    )
}
