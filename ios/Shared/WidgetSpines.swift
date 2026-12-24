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
    static let authorSize = Spines.authorMax * thicknessShelf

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

    /// The title as it goes on a spine `thickness` points thick with `room` points down its length,
    /// best first: the whole title on one line, from its full size down; the whole title on two
    /// lines (sooner on a thick spine, which has the room to set it bigger that way), then a touch
    /// smaller than usual; then forms
    /// that lose words (`WidgetSnapshot.spineTitles`), those ending on a possessive last.
    /// - Parameter measure: how long a line runs at a size, in points.
    static func lettering(title: String, thickness: Double, room: Double, style: Spines.Style,
                          measure: (String, Double) -> Double) -> Lettering {
        let forms = WidgetSnapshot.spineTitles(Spines.text(title))
        let full = forms[0]
        // The whole title, and the whole title without its "The" (a suffix of it); the rest lose words.
        let whole = forms.prefix { full.hasSuffix($0) }
        let shorter = forms.dropFirst(whole.count)
        let scale = Spines.types[style]?.scale ?? 1
        let sizes = steps(from: min(10.5, max(7.4, thickness * 0.5)) * scale)

        func oneLine(_ list: some Sequence<String>, _ sizes: some Sequence<Double>) -> Lettering? {
            for form in list {
                for size in sizes where measure(form, size) <= room { return Lettering(lines: [form], size: size) }
            }
            return nil
        }
        func twoLines() -> Lettering? {
            let across = (thickness - 3) / (2 * Spines.lineHeight)
            guard across >= smallest else { return nil }
            for form in whole {
                guard let lines = WidgetSnapshot.twoLines(form)?.split(separator: "\n").map(String.init) else { continue }
                for size in steps(from: min(sizes[0], across)) where lines.allSatisfy({ measure($0, size) <= room }) {
                    return Lettering(lines: lines, size: size)
                }
            }
            return nil
        }

        let thick = thickness >= Spines.twoLineMinWidth * thicknessShelf
        let big = sizes.filter { $0 >= sizes[0] * 0.75 }
        return (thick ? oneLine(whole.prefix(1), big) ?? twoLines() : nil)
            ?? oneLine(whole, sizes)
            ?? twoLines()
            ?? oneLine(whole, [tightest])
            ?? oneLine(shorter.filter { !WidgetSnapshot.endsOnPossessive($0) }, sizes)
            ?? oneLine(shorter.filter(WidgetSnapshot.endsOnPossessive), sizes)
            ?? Lettering(lines: [forms.last ?? full], size: smallest)
    }

    /// From a size down to the smallest, about an eighth at a time.
    private static func steps(from size: Double) -> [Double] {
        var sizes: [Double] = []
        var next = size
        while next > smallest + 0.1 {
            sizes.append(next)
            next *= 0.88
        }
        return sizes + [smallest]
    }

    /// The author's surname for the foot of a spine and how long it runs, when the spine is thick
    /// enough for one (as in the Library) and the whole title still fits above it, not much smaller
    /// than it would be alone.
    /// - Parameter room: the length the title would have without an author.
    static func author(_ author: String?, title: String, thickness: Double, room: Double, style: Spines.Style,
                       measure: (String, Double) -> Double) -> (name: String, length: Double)? {
        guard thickness >= Spines.authorMinWidth * thicknessShelf, let name = Spines.surname(author) else { return nil }
        let length = Double(name.utf16.count) * Spines.authorAdvance * authorSize + 4
        guard length + authorGap <= room * 0.5 else { return nil }
        let left = lettering(title: title, thickness: thickness, room: room - length - authorGap, style: style, measure: measure)
        let alone = lettering(title: title, thickness: thickness, room: room, style: style, measure: measure)
        guard left.size >= alone.size * 0.7 else { return nil }
        let whole = WidgetSnapshot.spineTitle(Spines.text(title))
        guard left.lines.joined(separator: " ") == whole, left.lines.allSatisfy({ measure($0, left.size) <= room - length - authorGap }) else { return nil }
        return (name, length)
    }

    /// The accent line above the author and the space around it.
    static let authorGap = 8.0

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
