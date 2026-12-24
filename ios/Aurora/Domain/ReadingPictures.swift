import Foundation

/// Three share pictures drawn as things a reader owns: a bookmark with what you read today,
/// your latest finishes as a stack of spines, and your best-rated books on a shelf. The website
/// draws them; this holds their words and when to offer them. Mirrors READING_PICTURES and
/// readingPicturesFor in src/domain/reading-pictures.ts, whose test checks the words match.
enum ReadingPicture: String, CaseIterable, Identifiable {
    case bookmark
    case stack
    case topShelf = "top_shelf"

    var id: String { rawValue }

    /// On its button.
    var label: String {
        switch self {
        case .bookmark: "Today's bookmark"
        case .stack: "My latest finishes, stacked"
        case .topShelf: "My top shelf"
        }
    }

    var symbol: String {
        switch self {
        case .bookmark: "bookmark"
        case .stack: "square.stack.3d.up"
        case .topShelf: "star"
        }
    }

    /// Under the picture.
    var note: String {
        switch self {
        case .bookmark: "It has no background. Copy it, then paste it over a photo in your story."
        case .stack: "Each spine is as thick as its page count makes the book. Private books stay off."
        case .topShelf: "Your best-rated books. When two have the same stars, the one you finished last goes first. Private books stay off."
        }
    }

    /// Read out for the picture.
    var alt: String {
        switch self {
        case .bookmark: "A bookmark with what you read today, to put over your own photo"
        case .stack: "Your latest finished books as a stack of spines beside a ruler"
        case .topShelf: "Your best-rated books on a bookcase"
        }
    }

    var fileName: String {
        switch self {
        case .bookmark: "bookmark.png"
        case .stack: "book-stack.png"
        case .topShelf: "top-shelf.png"
        }
    }

    /// A shelf of favorites needs a few to choose from.
    static let topShelfMin = 3

    /// The ones worth offering: a bookmark once something is read today, a stack once a book is
    /// finished, a top shelf once there are enough finished to rank (the picture asks for the
    /// ratings when they're missing).
    static func offered(today: ReadingStats.DayActivity?, finished: Int) -> [ReadingPicture] {
        var pictures: [ReadingPicture] = []
        if let today, readSomething(today) { pictures.append(.bookmark) }
        if finished > 0 { pictures.append(.stack) }
        if finished >= topShelfMin { pictures.append(.topShelf) }
        return pictures
    }

    /// Whether a day has anything to print on a bookmark (`dayHeadline` on the website).
    private static func readSomething(_ day: ReadingStats.DayActivity) -> Bool {
        day.pages + (day.listenedPages ?? 0) > 0 || day.seconds >= 60 || day.percent >= 1 || (day.minutes ?? 0) > 0
    }
}
