import Foundation

/// The Bookshelf widget's spines: the Library's Spines view (`Spines`) on a shelf half as
/// tall. Shape, type style and colors come from the same rules; what differs is what a small shelf
/// needs to stay readable: lettering never goes below a readable size, and a title too long for
/// its spine is shortened at a whole word instead of cut off. Plain numbers, so the tests share it.
enum WidgetSpines {
    /// The shelf height thickness is a share of. Fixed, not the row's own height, so books on the
    /// smallest phones' widgets aren't too thin to letter.
    static let thicknessShelf = 108.0
    /// The space between two spines.
    static let gap = 2.0
    /// The smallest lettering on a spine, in points.
    static let smallest = 5.4
    /// A little smaller still, only to save a whole title from losing words.
    static let tightest = 4.8
    /// An author's surname down a spine.
    static let authorSize = 5.4
    /// With at least this much room across, a title goes on two lines before a much smaller single one.
    static let twoLineWidth = 16.0

    /// How thick a book stands, in points: the Library's rule for its page count.
    static func thickness(pages: Int?) -> Double {
        Spines.width(pages: Spines.pages(pages, nil)) * thicknessShelf
    }

    /// The spine's colors: the Library's, when they're known. Until then the cover's main color
    /// (`tint`) toned for the shelf, else the stand-in cloth the Library uses.
    static func palette(_ known: Spines.Palette?, tint: String?, title: String) -> Spines.Palette {
        if let known = known.flatMap(Spines.checked) { return known }
        guard let color = SpineColour.RGB(hex: tint) else { return Spines.fallback(title: title) }
        let base = SpineColour.shelf(color)
        let ink = SpineColour.lettering(on: base).hex
        return Spines.Palette(base: base.hex, accent: ink, ink: ink)
    }

    // MARK: Lettering

    struct Lettering: Equatable {
        let lines: [String]
        let size: Double
    }

    /// The title as it goes in a box `width` points across the spine and `room` points down it,
    /// best first: the whole title on one line, from its full size down, or on two where that's clearly
    /// bigger (sooner on a thick spine); without its "The"; on three lines; then
    /// a touch smaller than usual; then forms
    /// that lose words (`WidgetSnapshot.spineTitles`), those ending on a possessive last.
    /// - Parameter measure: how long a line runs at a size, in points.
    static func lettering(title: String, width: Double, room: Double, style: Spines.Style,
                          measure: (String, Double) -> Double) -> Lettering {
        let forms = WidgetSnapshot.spineTitles(Spines.text(title))
        let title = forms[0]
        // The whole title, and the whole title without its "The" (a suffix of it); the rest lose words.
        let whole = forms.prefix { title.hasSuffix($0) }
        let shorter = forms.dropFirst(whole.count)
        let scale = Spines.types[style]?.scale ?? 1
        let sizes = steps(from: min(min(10.5, max(7.4, width * 0.58)) * scale, max(smallest, width * 0.9)))

        func oneLine(_ list: some Sequence<String>, _ sizes: some Sequence<Double>) -> Lettering? {
            for form in list {
                for size in sizes where measure(form, size) <= room { return Lettering(lines: [form], size: size) }
            }
            return nil
        }
        func broken(into count: Int = 2, from smallest: Double = smallest) -> Lettering? {
            let across = width / (Double(count) * Spines.lineHeight)
            guard across >= smallest else { return nil }
            for form in whole {
                guard let lines = WidgetSnapshot.lines(form, count), !lines.contains(where: { ["the", "a", "an"].contains($0.lowercased()) }) else { continue }
                for size in steps(from: min(sizes[0], across), to: smallest) where lines.allSatisfy({ measure($0, size) <= room }) {
                    return Lettering(lines: lines, size: size)
                }
            }
            return nil
        }

        /// The whole title, on two lines when that sets it clearly bigger than one.
        func full() -> Lettering? {
            guard let one = oneLine(whole.prefix(1), sizes) else { return broken() }
            return broken().flatMap { $0.size > one.size * 1.1 ? $0 : nil } ?? one
        }

        let thick = width >= twoLineWidth
        let big = sizes.filter { $0 >= sizes[0] * 0.75 }
        return (thick ? oneLine(whole.prefix(1), big) ?? broken() : nil)
            ?? full()
            ?? oneLine(whole, sizes)
            ?? broken(into: 3)
            ?? oneLine(whole, [tightest])
            ?? broken(from: tightest)
            ?? oneLine(shorter.filter { !WidgetSnapshot.endsOnPossessive($0) }, sizes)
            ?? oneLine(shorter.filter(WidgetSnapshot.endsOnPossessive), sizes)
            ?? Lettering(lines: [forms.last ?? title], size: smallest)
    }

    /// From a size down to the smallest, about an eighth at a time.
    private static func steps(from size: Double, to smallest: Double = smallest) -> [Double] {
        var sizes: [Double] = []
        var next = size
        while next > smallest + 0.1 {
            sizes.append(next)
            next *= 0.88
        }
        return sizes + [smallest]
    }

    /// A book as it stands on the shelf: its binding's marks (shares of the shelf's height, as the
    /// Library's are) and its lettering, in points.
    struct Layout: Equatable {
        struct Author: Equatable {
            let name: String
            let size: Double
            let box: Spines.Rect
            /// Level between raised bands, in the title's face.
            let across: Bool
        }

        let binding: Spines.Binding
        let style: Spines.Style
        let marks: [Spines.Mark]
        let title: Lettering
        let titleBox: Spines.Rect
        let author: Author?
        /// Whether a paper label has the room for a frame around its title; if not, only a line at each end.
        let isFramed: Bool
    }

    /// The spine the Library draws for this book, on a shelf `shelf` points tall. The author goes on a
    /// thick enough book when the whole title still fits beside it, not much smaller than it would be
    /// alone. A title that would lose words, or be clearly smaller, gets a longer place
    /// (`Spines.frame(long:)`).
    /// - Parameters:
    ///   - series: the key of its series, whose books match.
    ///   - height: how tall the book stands.
    ///   - head: how much of its top to keep clear of lettering, for the ribbon in the book being read.
    static func layout(title: String, author: String?, genre: String?, series: String?, thickness: Double, height: Double, shelf: Double, head: Double = 0,
                       measure: (String, Double, Spines.Style) -> Double) -> Layout {
        let style = Spines.style(genre: genre)
        let binding = Spines.binding(genre: genre, key: series.flatMap { $0.isEmpty ? nil : $0 } ?? title)
        let full = Spines.text(title)
        let whole = WidgetSnapshot.spineTitle(full)
        let shelf = max(1, shelf)
        func measureTitle(_ text: String, _ size: Double) -> Double { measure(text, size, style) }

        func points(_ r: Spines.Rect) -> Spines.Rect { Spines.Rect(x: r.x * shelf, y: r.y * shelf, w: r.w * shelf, h: r.h * shelf) }
        func set(author length: Double, long: Bool = false) -> (frame: Spines.Frame, box: Spines.Rect, author: Spines.Rect?, title: Lettering, isWhole: Bool) {
            let frame = Spines.frame(binding, width: thickness / shelf, height: height / shelf, author: length / shelf, long: long,
                                     thin: thickness < Spines.labelThin * thicknessShelf)
            var box = points(frame.title), author = frame.author.map(points)
            // Below the ribbon; an author set above the title moves down with it.
            let top = min(box.y, author?.y ?? box.y), down = max(0, head - top)
            if let y = author?.y, y < box.y { author?.y = y + down }
            box.y += down
            box.h -= down
            let title = lettering(title: title, width: box.w, room: max(0, box.h), style: style, measure: measureTitle)
            let isWhole = title.lines.joined(separator: " ") == whole && title.lines.allSatisfy { measureTitle($0, title.size) <= box.h }
            return (frame, box, author, title, isWhole)
        }
        func made(_ set: (frame: Spines.Frame, box: Spines.Rect, author: Spines.Rect?, title: Lettering, isWhole: Bool), _ author: Layout.Author?) -> Layout {
            // A label's frame stands in from its edge by `Spines.labelFrame`.
            let label = set.frame.marks.first { $0.kind == .label }.map { points($0.box).w - Spines.labelFrame(shelf: shelf).inset * 2 } ?? .infinity
            let ink = (Double(set.title.lines.count - 1) * Spines.lineHeight + 0.95) * set.title.size
            return Layout(binding: binding, style: style, marks: set.frame.marks,
                          title: set.title, titleBox: set.box, author: author, isFramed: ink <= label)
        }

        let usual = set(author: 0), long = set(author: 0, long: true)
        let gains = long.isWhole == usual.isWhole ? long.title.size > usual.title.size * 1.1 : long.isWhole
        let alone = gains || !usual.isWhole ? long : usual
        guard alone.isWhole, thickness >= Spines.authorMinWidth * thicknessShelf, let name = Spines.surname(author) else { return made(alone, nil) }
        let across = binding == .bands
        let length = across ? 1 : Spines.textLength(name, nil) * authorSize + 2
        // More than about two fifths of the book is too much for a surname.
        guard length <= height * 0.4 else { return made(alone, nil) }
        let both = set(author: length)
        guard both.isWhole, both.title.lines.count <= alone.title.lines.count, both.title.size >= alone.title.size * 0.8, let box = both.author else { return made(alone, nil) }
        var size = authorSize
        if across {
            size = min(authorSize * 1.2, box.h * 0.8, box.w / max(0.01, Spines.textLength(name, style)))
            guard size >= tightest else { return made(alone, nil) }
        }
        return made(both, Layout.Author(name: name, size: size, box: box, across: across))
    }

    // MARK: The shelves

    enum Slot: Equatable {
        /// A book, by its place in the list.
        case book(Int)
        case reading
        /// An outline for a book still to go.
        case empty
    }

    static let emptyWidth = 13.0

    /// The space before the book being read.
    static let leanBefore = 6.0

    /// How far past its foot the leaning book reaches at the height of the outlines after it.
    static func leanAfter(thickness: Double) -> Double { lean(thickness: thickness) * 1.6 }

    /// How far the book being read leans, in degrees: less for a thick one, so its raised corner
    /// stays close to the board.
    static func lean(thickness: Double) -> Double {
        min(10, asin(min(1, 3.6 / max(thickness, 3.6))) * 180 / .pi)
    }

    /// What stands on each shelf: the books in order (some left off when there are more than fit),
    /// the book being read, then outlines for the rest of the goal while there's room. Always
    /// `rows` shelves, some perhaps bare.
    /// - Parameters:
    ///   - books: how wide each book is.
    ///   - order: the books' places in `books`, in the order they stand; nil = as they are.
    ///   - keepsLast: whether the first books are left off when they don't all fit (the oldest, on
    ///     a shelf of finished books) or the last.
    ///   - reading: how wide the book being read is, with the room it leans into.
    ///   - gap: the space between two books.
    ///   - empty: how wide an outline is.
    static func shelves(books: [Double], order: [Int]? = nil, keepsLast: Bool = true, reading: Double?, empties: Int, rows: Int, width: Double,
                        gap: Double = gap, empty: Double = emptyWidth) -> [[Slot]] {
        let order = order ?? Array(books.indices)
        var shelves: [[Slot]] = []
        for left in 0 ... books.count {
            let kept = keepsLast ? left ..< books.count : 0 ..< books.count - left
            var pieces = order.filter(kept.contains).map { (Slot.book($0), books[$0]) }
            if let reading { pieces.append((.reading, reading)) }
            shelves = pack(pieces, empties: empties, rows: rows, width: width, gap: gap, empty: empty)
            if shelves.count <= rows { break }
        }
        shelves = Array(shelves.prefix(rows))
        return shelves + Array(repeating: [], count: rows - shelves.count)
    }

    private static func pack(_ pieces: [(Slot, Double)], empties: Int, rows: Int, width: Double, gap: Double, empty: Double) -> [[Slot]] {
        var shelves: [[Slot]] = []
        var used = 0.0
        func fits(_ w: Double) -> Bool { !shelves.isEmpty && (shelves[shelves.count - 1].isEmpty || used + gap + w <= width) }
        func add(_ slot: Slot, _ w: Double) {
            if fits(w) {
                shelves[shelves.count - 1].append(slot)
                used += gap + w
            } else {
                shelves.append([slot])
                used = w
            }
        }
        for (slot, w) in pieces { add(slot, w) }
        for _ in 0 ..< max(0, empties) {
            guard fits(empty) || shelves.count < rows else { break }
            add(.empty, empty)
        }
        return shelves
    }
}
