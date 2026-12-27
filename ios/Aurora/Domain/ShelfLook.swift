import Foundation

/// A small object set out among the books of a bookcase. Each comes with a stamp, and can
/// only be set out once that stamp is earned. Mirrors KEEPSAKES in src/domain/shelf-look.ts
/// and the list in the bookend pair migration; tests on both sides compare them. The bookends
/// were one keepsake until they were split: `bookends` is the right one now, so apps that don't
/// know the left one still show what they always did.
enum Keepsake: String, CaseIterable, Identifiable {
    case bookend_left, bookends, plant, candle, mug, hourglass, globe, inkwell, trophy, cat, tome

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bookend_left: "Left bookend"
        case .bookends: "Right bookend"
        case .plant: "Plant"
        case .candle: "Candle"
        case .mug: "Mug"
        case .hourglass: "Hourglass"
        case .globe: "Globe"
        case .inkwell: "Inkwell"
        case .trophy: "Trophy"
        case .cat: "Cat"
        case .tome: "Tome"
        }
    }

    /// The stamp (public.achievements.key) it comes with.
    var stamp: String {
        switch self {
        case .bookend_left: "beginnings"
        case .bookends: "bookworm"
        case .plant: "on_a_roll"
        case .candle: "page_turner"
        case .mug: "ready_for_book_club"
        case .hourglass: "time_traveller"
        case .globe: "explorer"
        case .inkwell: "critic"
        case .trophy: "goal_getter"
        case .cat: "regular"
        case .tome: "doorstopper"
        }
    }

    /// That stamp's first goal (its first threshold).
    var first: Int {
        switch self {
        case .plant: 7
        case .candle: 1000
        case .globe: 5
        case .cat: 4
        default: 1
        }
    }

    /// What earning it takes, e.g. "Read 7 days in a row".
    var goal: String { Achievements.copy(for: stamp).goal(first) }

    /// The stamp it comes with, by name: "On a roll".
    var stampName: String { Achievements.copy(for: stamp).name }

    /// For VoiceOver, where it stands in a bookcase.
    var label: String { "\(name), a keepsake from the \(stampName) stamp" }

    /// The drawing's layers, in its 48 by 72 box.
    var art: [KeepsakeArt.Layer] { KeepsakeArt.layers[rawValue] ?? [] }

    /// How tall the drawing is, in widths of the drawing: from the highest point of its paths
    /// (control points and half a stroke included) down to the board. A tome is 0.5, a plant
    /// about 1.17. The same as keepsakeHeight in src/domain/shelf-look.ts.
    var height: Double {
        var top = KeepsakeArt.boxHeight
        for layer in art {
            let reach = layer.stroke == nil ? 0 : (layer.width ?? 0) / 2
            for step in BookplateRules.steps(layer.d) {
                let points: [CGPoint] = switch step {
                case .move(let p), .line(let p): [p]
                case .curve(let to, let c1, let c2): [to, c1, c2]
                case .close: []
                }
                for p in points { top = min(top, Double(p.y) - reach) }
            }
        }
        return (KeepsakeArt.boxHeight - top) / KeepsakeArt.boxWidth
    }
}

/// Shelf look and keepsakes: the boards your bookcase stands on (oak, walnut, white or glass;
/// plain keeps today's look) and up to seven keepsakes set out among your books. Stored in
/// user_settings.bookcase_shelf, bookcase_keepsakes and bookcase_keepsake_spots (the shelf
/// each keepsake was moved to); other people get them from profile_bookcase(), which leaves
/// out any keepsake whose stamp isn't held.
/// Mirrors src/domain/shelf-look.ts.
struct ShelfLook: Equatable {
    /// Where a keepsake was moved to.
    struct Spot: Codable, Equatable {
        /// The shelf: a bookcase section id ("reading", "finished-2025", "series-…").
        var section: String
        /// What it stands in front of: a book on that shelf (its shelf entry's id, or the
        /// book's id for an empty series slot), in lowercase. Without one, or once that book
        /// has left the shelf, it stands after the last book.
        var before: String?
        /// Its place among the keepsakes standing in the same gap, low to high.
        var order: Double?

        init(section: String, before: String? = nil, order: Double? = nil) {
            self.section = section
            self.before = before
            self.order = order
        }

        /// Anything unreadable but the section is left out.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            section = try c.decode(String.self, forKey: .section)
            before = try? c.decode(String.self, forKey: .before)
            order = try? c.decode(Double.self, forKey: .order)
        }
    }

    enum Style: String, CaseIterable, Identifiable {
        /// No boards: stored as "none".
        case plain = "none"
        case oak, walnut, white, glass

        var id: String { rawValue }

        var label: String {
            switch self {
            case .plain: "None"
            case .oak: "Oak"
            case .walnut: "Walnut"
            case .white: "White"
            case .glass: "Glass"
            }
        }

        /// The board's colors, or nil for the plain look.
        var material: Material? {
            switch self {
            case .plain: nil
            case .oak: Material(top: Tint("#d9b077"), faceFrom: Tint("#c79a5b"), faceTo: Tint("#a97c43"), edge: Tint("#8a6232"))
            case .walnut: Material(top: Tint("#8a5d3c"), faceFrom: Tint("#6f4729"), faceTo: Tint("#52331c"), edge: Tint("#3b2412"))
            case .white: Material(top: Tint("#ffffff"), faceFrom: Tint("#f2efe8"), faceTo: Tint("#d8d3c6"), edge: Tint("#b9b3a4"))
            case .glass: Material(top: Tint("#ffffff", 0.55), faceFrom: Tint("#bed7e6", 0.30), faceTo: Tint("#96b4c8", 0.16), edge: Tint("#ffffff", 0.18))
            }
        }

        /// The labels on its edge (ShelfLabel), set into the board, or nil for the plain look. A
        /// light board has a pale label with dark words.
        var labelColors: LabelColors? {
            switch self {
            case .plain: nil
            case .oak: LabelColors(fill: Tint("#5e3f1b"), ink: Tint("#fbf1de"), quiet: Tint("#e0cba6"), star: Tint("#f0c67a"))
            case .walnut: LabelColors(fill: Tint("#3c2513"), ink: Tint("#f4e9d4"), quiet: Tint("#cdb99b"), star: Tint("#e8b765"))
            case .white: LabelColors(fill: Tint("#d9d3c5"), ink: Tint("#2b2620"), quiet: Tint("#564d41"), star: Tint("#8a5510"))
            case .glass: LabelColors(fill: Tint("#1f2a31", 0.82), ink: Tint("#eef4f7"), quiet: Tint("#c6d3da"), star: Tint("#f0c67a"))
            }
        }

        /// This shelf's wooden back, top to bottom, or nil for the plain look: darker than its
        /// board, so the board and what stands on it come forward. White shelves get a
        /// gray-brown wood, as pale keepsakes fade into a white one; glass shelves hang on walnut.
        var backWood: (from: Tint, to: Tint)? {
            switch self {
            case .plain: nil
            case .oak: (Tint("#5a3c1b"), Tint("#6a4923"))
            case .walnut: (Tint("#2b190d"), Tint("#3a2414"))
            case .white: (Tint("#544d44"), Tint("#5f574d"))
            case .glass: (Tint("#2b190d"), Tint("#3a2414"))
            }
        }
    }

    /// The shelf back: what's behind the books and keepsakes of each row, so pale ones stand
    /// out from the page. Blur is a soft shade around each and Color a panel, both in a deep shade of the
    /// page's color (AppTheme.shelfBackColor); Wood is a panel in the shelf's own wood
    /// (Style.backWood). It comes with a shelf style: with none there is no back.
    enum Back: String, CaseIterable, Identifiable {
        /// Nothing behind the shelves: stored as "none".
        case plain = "none"
        case blur, wood, color

        var id: String { rawValue }

        var label: String {
            switch self {
            case .plain: "None"
            case .blur: "Blur"
            case .wood: "Wood"
            case .color: "Color"
            }
        }
    }

    /// The shelf edge, in a bookcase of covers. Labels: a board tall enough for a label under each
    /// book, with the next row right under it. The other two are thin: a slim board with room
    /// between the rows, and the same kind of thing on the page under every book, never a name
    /// beside a rating. Thin: its stars, or how far you are while you read it. Names: its name. It
    /// comes with a shelf style, like the back. Rows of spines always have a thin edge.
    enum Edge: String, CaseIterable, Identifiable {
        case labels, thin, names

        var id: String { rawValue }

        var label: String {
            switch self {
            case .labels: "Labels"
            case .thin: "Thin with ratings"
            case .names: "Thin with names"
            }
        }

        /// A slim board, with room between the rows.
        var isThin: Bool { self != .labels }
    }

    /// A color with how see-through it is.
    struct Tint: Equatable {
        let hex: String
        let opacity: Double

        init(_ hex: String, _ opacity: Double = 1) {
            self.hex = hex
            self.opacity = opacity
        }
    }

    /// A board seen slightly from above: the lit top edge, the front face (top to bottom) and
    /// the dark underside. The same on Night and Paper: a shelf is an object, like a bookplate.
    struct Material: Equatable {
        let top: Tint
        let faceFrom: Tint
        let faceTo: Tint
        let edge: Tint
    }

    /// A label's fill, its name, the quieter words, and the stars.
    struct LabelColors: Equatable {
        let fill: Tint
        let ink: Tint
        let quiet: Tint
        let star: Tint
    }

    var shelf: Style = .plain
    var back: Back = .blur
    var edge: Edge = .labels
    /// The keepsakes set out, in order.
    var keepsakes: [Keepsake] = []
    /// Where keepsakes were moved to. One without a spot finds its own (see
    /// `spots(sections:keepsakes:chosen:)`).
    var spots: [Keepsake: Spot] = [:]

    static let maxKeepsakes = 7
    /// The longest section id a spot can name (series and author ids come from names).
    static let maxSpotLength = 200
    /// The longest id of a book a keepsake can stand in front of.
    static let maxBeforeLength = 64
    /// A spot's order stays within this, either way.
    static let maxSpotOrder: Double = 1000
    /// How wide a keepsake stands in a cover's space: a little narrower than a cover.
    static let keepsakeWidth = 0.82
    /// How thick a board without labels is drawn, in points, and the lit line along its top.
    static let boardHeight: CGFloat = 11
    static let boardTop: CGFloat = 2

    /// Keepsakes as they are stored: known ones, none twice, at most seven.
    static func clean(_ raw: [String]) -> [Keepsake] {
        var seen = Set<Keepsake>()
        return Array(raw.compactMap(Keepsake.init(rawValue:)).filter { seen.insert($0).inserted }.prefix(maxKeepsakes))
    }

    /// The keepsakes that come with the stamps a reader holds, in the list's order.
    static func earned(stamps: some Sequence<String>) -> [Keepsake] {
        let held = Set(stamps)
        return Keepsake.allCases.filter { held.contains($0.stamp) }
    }

    enum ToggleError: Error, Equatable {
        case notEarned(Keepsake)
        case full

        var message: String {
            switch self {
            case .notEarned(let k):
                return "\(k.name) comes with the \(k.stampName) stamp: \(k.goal.lowercased())."
            case .full:
                return "You can set out \(ShelfLook.maxKeepsakes) keepsakes. Put one away first."
            }
        }
    }

    /// Set a keepsake out, or put it away. Only earned ones can be set out, seven at most.
    func toggling(_ keepsake: Keepsake, on: Bool, earned: [Keepsake]) -> Result<ShelfLook, ToggleError> {
        var rest = keepsakes.filter { $0 != keepsake }
        if on {
            guard earned.contains(keepsake) else { return .failure(.notEarned(keepsake)) }
            guard rest.count < Self.maxKeepsakes else { return .failure(.full) }
            rest.append(keepsake)
        }
        var copy = self
        copy.keepsakes = rest
        return .success(copy)
    }

    /// Spots as they are stored: known keepsakes, each with a readable spot.
    static func cleanSpots(_ raw: [String: Spot]) -> [Keepsake: Spot] {
        var spots: [Keepsake: Spot] = [:]
        for (key, value) in raw {
            guard let k = Keepsake(rawValue: key), !value.section.isEmpty, value.section.count <= maxSpotLength else { continue }
            spots[k] = Spot(section: value.section,
                            before: value.before.flatMap { $0.isEmpty || $0.count > maxBeforeLength ? nil : $0.lowercased() },
                            order: value.order.flatMap { abs($0) <= maxSpotOrder ? $0 : nil })
        }
        return spots
    }

    /// Spots by keepsake name, one unreadable spot not costing the others.
    static func cleanSpots(_ raw: [String: Lenient]) -> [Keepsake: Spot] { cleanSpots(raw.compactMapValues(\.spot)) }

    /// A spot, or nil when it can't be read.
    struct Lenient: Decodable {
        let spot: Spot?
        init(from decoder: Decoder) throws { spot = try? Spot(from: decoder) }
    }

    /// A keepsake's place in the order they were set out in. The two bookends share the earlier
    /// of their places, so a pair nobody has moved is dealt to one section (`gaps` stands it
    /// around the books there).
    private static func turn(_ k: Keepsake, keepsakes: [Keepsake]) -> Int {
        guard k == .bookend_left || k == .bookends else { return keepsakes.firstIndex(of: k) ?? -1 }
        return [Keepsake.bookend_left, .bookends].compactMap(keepsakes.firstIndex(of:)).min() ?? -1
    }

    /// A keepsake's place among the others in a gap: its own order there, or the order it was set out in.
    private static func rank(_ k: Keepsake, in section: String, keepsakes: [Keepsake], spots: [Keepsake: Spot]) -> Double {
        if let spot = spots[k], spot.section == section, let order = spot.order { return order }
        return Double(turn(k, keepsakes: keepsakes)) - (k == .bookend_left ? 0.25 : 0)
    }

    /// Which section each keepsake stands in, given the ids of the sections that have books
    /// (in order). A keepsake moved to one of them stands there. The rest are dealt out by the
    /// order they were set out in, the first in the first section and so on, coming back
    /// around, so moving one keepsake never moves another; two bookends that weren't moved share
    /// a section. A spot whose section isn't shown counts as no spot. One list per section, in
    /// the order they stand.
    static func spots(sections: [String], keepsakes: [Keepsake], chosen: [Keepsake: Spot] = [:]) -> [[Keepsake]] {
        guard !sections.isEmpty else { return [] }
        var spots = Array(repeating: [Keepsake](), count: sections.count)
        for keepsake in keepsakes {
            let i = chosen[keepsake].flatMap { sections.firstIndex(of: $0.section) }
            spots[i ?? turn(keepsake, keepsakes: keepsakes) % sections.count].append(keepsake)
        }
        return zip(sections, spots).map { section, list in
            // Ties keep the order they were set out in.
            list.enumerated().sorted {
                let a = rank($0.element, in: section, keepsakes: keepsakes, spots: chosen)
                let b = rank($1.element, in: section, keepsakes: keepsakes, spots: chosen)
                return a == b ? $0.offset < $1.offset : a < b
            }.map(\.element)
        }
    }

    /// Where a section's keepsakes stand among its tiles. `tiles` holds each tile's ids (a
    /// book's one, every book's of a stack), in lowercase. The keepsakes in front of each
    /// tile, and after the last one those that stand at the end. A left bookend nobody moved
    /// stands in front of the first book, so a pair has the section's books between it.
    static func gaps(section: String, tiles: [[String]], standing: [Keepsake], spots: [Keepsake: Spot] = [:]) -> [[Keepsake]] {
        var gaps = Array(repeating: [Keepsake](), count: tiles.count + 1)
        for keepsake in standing {
            let spot = spots[keepsake].flatMap { $0.section == section ? $0 : nil }
            let at = spot?.before.flatMap { before in tiles.firstIndex { $0.contains(before) } }
            let end = keepsake == .bookend_left && spot == nil ? 0 : tiles.count
            gaps[at ?? end].append(keepsake)
        }
        return gaps
    }

    /// One tile of a section as it is drawn: a book, stack or empty series slot (by its first
    /// id, in lowercase), or a keepsake.
    enum Tile: Hashable {
        case book(String)
        case keepsake(Keepsake)
    }

    /// The spot of a keepsake let go in a section, in front of the tile at `at` (tiles.count:
    /// after the last one). `tiles` is the section as it is drawn, the keepsake itself included
    /// when it stands there. Nil when that is where it already stands.
    func placing(_ keepsake: Keepsake, in section: String, tiles: [Tile], at: Int) -> Spot? {
        let own = tiles.firstIndex(of: .keepsake(keepsake))
        if let own, at == own || at == own + 1 { return nil }
        let rest = tiles.filter { $0 != .keepsake(keepsake) }
        let i = own.map { at > $0 ? at - 1 : at } ?? at
        func neighbor(_ n: Int) -> Double? {
            guard rest.indices.contains(n), case .keepsake(let k) = rest[n] else { return nil }
            return Self.rank(k, in: section, keepsakes: keepsakes, spots: spots)
        }
        let book = rest.dropFirst(i).lazy.compactMap { tile -> String? in
            if case .book(let id) = tile { id } else { nil }
        }.first
        let order: Double? = switch (neighbor(i - 1), neighbor(i)) {
        case (let left?, let right?): (left + right) / 2
        case (let left?, nil): left + 1
        case (nil, let right?): right - 1
        case (nil, nil): nil
        }
        return Spot(section: String(section.prefix(Self.maxSpotLength)), before: book,
                    order: order.map { min(Self.maxSpotOrder, max(-Self.maxSpotOrder, $0)) })
    }

    /// Where something let go at `point` goes: beside the nearest tile of the nearest row,
    /// before it on its left half and after it on its right. Between tiles and in the empty
    /// end of a row the nearest one still counts, so there is no dead space. Nil with no tiles.
    static func nearestTile(_ tiles: [CGRect], to point: CGPoint) -> (index: Int, after: Bool)? {
        var best: (index: Int, after: Bool)?
        var near = (dx: CGFloat.infinity, dy: CGFloat.infinity)
        for (index, tile) in tiles.enumerated() {
            let dx = max(tile.minX - point.x, 0, point.x - tile.maxX)
            let dy = max(tile.minY - point.y, 0, point.y - tile.maxY)
            if dy > near.dy || (dy == near.dy && dx >= near.dx) { continue }
            near = (dx, dy)
            best = (index, point.x >= tile.midX)
        }
        return best
    }

    /// This look with a keepsake moved to a spot, or back to finding its own (nil).
    func moving(_ keepsake: Keepsake, to spot: Spot?) -> ShelfLook {
        var copy = self
        if var spot, !spot.section.isEmpty {
            spot.section = String(spot.section.prefix(Self.maxSpotLength))
            copy.spots[keepsake] = spot
        } else {
            copy.spots[keepsake] = nil
        }
        return copy
    }

    /// Why this look can't be saved, or nil. Keepsakes must be earned.
    func problem(earned: [Keepsake]) -> String? {
        if Set(keepsakes).count > Self.maxKeepsakes { return "You can set out \(Self.maxKeepsakes) keepsakes." }
        if let locked = keepsakes.first(where: { !earned.contains($0) }) {
            return "\(locked.name) comes with the \(locked.stampName) stamp. Earn it first."
        }
        return nil
    }

    /// How tall a row that holds only keepsakes is, in tile widths: as tall as the tallest of
    /// them with a little room above, never less than half a tile nor more than a cover (1.5).
    static func rowStand(_ keepsakes: [Keepsake]) -> Double {
        let tallest = keepsakes.map(\.height).max() ?? 0
        return (min(1.5, max(0.5, tallest * keepsakeWidth + 0.06)) * 100).rounded() / 100
    }

    /// How tall the space of a keepsake's tile is, in tile widths. `index` counts every tile of
    /// the section, `firstKeepsake` is the index of its first keepsake tile and `keepsakes` are
    /// the section's. In a row with covers it is a cover's 1.5; in a row of keepsakes alone it
    /// is that row's `rowStand`, the same for every tile of the row.
    static func stand(index: Int, firstKeepsake: Int, keepsakes: [Keepsake], columns: Int) -> Double {
        guard standsAlone(index: index, firstKeepsake: firstKeepsake, columns: columns) else { return 1.5 }
        let row = index / columns
        return rowStand(keepsakes.enumerated().filter { (firstKeepsake + $0.offset) / columns == row }.map(\.element))
    }

    /// In a cover grid `columns` wide, whether the tile at `index` (counting every tile of the
    /// section) stands in a row of keepsakes alone, which is drawn shorter than a row with
    /// covers. `firstKeepsake` is the index of the section's first keepsake tile.
    static func standsAlone(index: Int, firstKeepsake: Int, columns: Int) -> Bool {
        guard columns > 0, index >= firstKeepsake else { return false }
        // The first row that starts at or after the first keepsake.
        let rowStart = ((firstKeepsake + columns - 1) / columns) * columns
        return index >= rowStart
    }
}

extension Keepsake {
    /// The keepsake a stamp comes with (by the stamp's key), if any.
    static func comingWith(stamp: String) -> Keepsake? { allCases.first { $0.stamp == stamp } }
}

/// The profile_bookcase() row (shelf, back, edge, keepsakes, keepsake_spots), or the user_settings
/// columns (bookcase_shelf, bookcase_back, bookcase_edge, bookcase_keepsakes, bookcase_keepsake_spots).
/// Anything unreadable is the plain look.
extension ShelfLook: Decodable {
    private enum CodingKeys: String, CodingKey {
        case shelf, back, edge, keepsakes
        case keepsakeSpots = "keepsake_spots"
        case bookcaseShelf = "bookcase_shelf"
        case bookcaseBack = "bookcase_back"
        case bookcaseEdge = "bookcase_edge"
        case bookcaseKeepsakes = "bookcase_keepsakes"
        case bookcaseKeepsakeSpots = "bookcase_keepsake_spots"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let style = (try? c.decode(String.self, forKey: .shelf)) ?? (try? c.decode(String.self, forKey: .bookcaseShelf))
        let back = (try? c.decode(String.self, forKey: .back)) ?? (try? c.decode(String.self, forKey: .bookcaseBack))
        let edge = (try? c.decode(String.self, forKey: .edge)) ?? (try? c.decode(String.self, forKey: .bookcaseEdge))
        let list = (try? c.decode([String].self, forKey: .keepsakes)) ?? (try? c.decode([String].self, forKey: .bookcaseKeepsakes))
        let spots = (try? c.decode([String: Lenient].self, forKey: .keepsakeSpots)) ?? (try? c.decode([String: Lenient].self, forKey: .bookcaseKeepsakeSpots))
        self.init(shelf: style.flatMap(Style.init(rawValue:)) ?? .plain, back: back.flatMap(Back.init(rawValue:)) ?? .blur,
                  edge: edge.flatMap(Edge.init(rawValue:)) ?? .labels, keepsakes: Self.clean(list ?? []), spots: spots.map(Self.cleanSpots) ?? [:])
    }
}

extension ShelfLook {
    /// Where the Library keeps your own look on this phone (UserDefaults).
    static let storageKey = "shelf.look"

    /// "oak|plant,cat": the look as one line, for remembering it on this phone between launches.
    /// Spots follow as JSON after a second bar: "oak|plant,cat|{"cat":{"section":"reading"}}".
    /// A back other than Blur, the one everyone starts with, follows the shelf: "oak:wood|plant".
    /// So does a thin edge, always after the back: "oak:wood:thin|plant".
    var stored: String {
        let extras = edge.isThin ? ":\(back.rawValue):\(edge.rawValue)" : back == .blur ? "" : ":\(back.rawValue)"
        let line = "\(shelf.rawValue)\(extras)|\(keepsakes.map(\.rawValue).joined(separator: ","))"
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard !spots.isEmpty,
              let data = try? encoder.encode(Dictionary(uniqueKeysWithValues: spots.map { ($0.key.rawValue, $0.value) })),
              let json = String(data: data, encoding: .utf8) else { return line }
        return "\(line)|\(json)"
    }

    init(stored: String) {
        let parts = stored.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        let first = (parts.first ?? "").split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        let style = first.first.flatMap(Style.init(rawValue:)) ?? .plain
        let back = first.count > 1 ? Back(rawValue: first[1]) ?? .blur : .blur
        let edge = first.count > 2 ? Edge(rawValue: first[2]) ?? .labels : .labels
        let list = parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : []
        let spots = parts.count > 2 ? (try? JSONDecoder().decode([String: Lenient].self, from: Data(parts[2].utf8))) : nil
        self.init(shelf: style, back: back, edge: edge, keepsakes: Self.clean(list), spots: spots.map(Self.cleanSpots) ?? [:])
    }
}
