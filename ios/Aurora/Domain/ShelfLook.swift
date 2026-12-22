import Foundation

/// A small object set out among the books of a bookcase. Each comes with a stamp, and can
/// only be set out once that stamp is earned. Mirrors KEEPSAKES in src/domain/shelf-look.ts
/// and the list in the shelf look migration; tests on both sides compare them.
enum Keepsake: String, CaseIterable, Identifiable {
    case bookends, plant, candle, mug, hourglass, globe, inkwell, trophy, cat, tome

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bookends: "Bookends"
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
/// plain keeps today's look) and up to six keepsakes set out among your books. Stored in
/// user_settings.bookcase_shelf, bookcase_keepsakes and bookcase_keepsake_spots (the shelf
/// each keepsake was moved to); other people get them from profile_bookcase(), which leaves
/// out any keepsake whose stamp isn't held.
/// Mirrors src/domain/shelf-look.ts.
struct ShelfLook: Equatable {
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

    var shelf: Style = .plain
    /// The keepsakes set out, in order.
    var keepsakes: [Keepsake] = []
    /// The shelf (a bookcase section id: "reading", "finished-2025", "series-…") a keepsake
    /// was moved to. One without a spot finds its own (see `spots(sections:keepsakes:chosen:)`).
    var spots: [Keepsake: String] = [:]

    static let maxKeepsakes = 6
    /// The longest section id a spot can name (series and author ids come from names).
    static let maxSpotLength = 200
    /// How wide a keepsake stands in a cover's space: a little narrower than a cover.
    static let keepsakeWidth = 0.82
    /// How thick a board is drawn, in points, and the lit line along its top.
    static let boardHeight: CGFloat = 11
    static let boardTop: CGFloat = 2

    /// Keepsakes as they are stored: known ones, none twice, at most six.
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

    /// Set a keepsake out, or put it away. Only earned ones can be set out, six at most.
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

    /// Spots as they are stored: known keepsakes, each to a section id of 1 to 200 characters.
    static func cleanSpots(_ raw: [String: String]) -> [Keepsake: String] {
        var spots: [Keepsake: String] = [:]
        for (key, value) in raw {
            if let k = Keepsake(rawValue: key), !value.isEmpty, value.count <= maxSpotLength { spots[k] = value }
        }
        return spots
    }

    /// Where the keepsakes stand, at the end of a section's books, given the ids of the
    /// sections that have books (in order). A keepsake moved to one of them stands there. The
    /// rest are dealt out over the sections nobody chose, the first in the first and so on,
    /// coming back around when there are more keepsakes than sections (over every section when
    /// each has a chosen one). A spot whose section isn't shown counts as no spot. One list per
    /// section, in the order the keepsakes were set out.
    static func spots(sections: [String], keepsakes: [Keepsake], chosen: [Keepsake: String] = [:]) -> [[Keepsake]] {
        guard !sections.isEmpty else { return [] }
        var spots = Array(repeating: [Keepsake](), count: sections.count)
        let at: (Keepsake) -> Int? = { k in chosen[k].flatMap { sections.firstIndex(of: $0) } }
        let taken = Set(keepsakes.compactMap(at))
        let free = sections.indices.filter { !taken.contains($0) }
        let deal = free.isEmpty ? Array(sections.indices) : free
        var next = 0
        for keepsake in keepsakes {
            if let i = at(keepsake) {
                spots[i].append(keepsake)
            } else {
                spots[deal[next % deal.count]].append(keepsake)
                next += 1
            }
        }
        return spots
    }

    /// This look with a keepsake moved to a section (by id), or back to finding its own (nil).
    func moving(_ keepsake: Keepsake, to section: String?) -> ShelfLook {
        var copy = self
        if let section, !section.isEmpty {
            copy.spots[keepsake] = String(section.prefix(Self.maxSpotLength))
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

/// The profile_bookcase() row (shelf, keepsakes, keepsake_spots), or the user_settings
/// columns (bookcase_shelf, bookcase_keepsakes, bookcase_keepsake_spots). Anything unreadable
/// is the plain look.
extension ShelfLook: Decodable {
    private enum CodingKeys: String, CodingKey {
        case shelf, keepsakes
        case keepsakeSpots = "keepsake_spots"
        case bookcaseShelf = "bookcase_shelf"
        case bookcaseKeepsakes = "bookcase_keepsakes"
        case bookcaseKeepsakeSpots = "bookcase_keepsake_spots"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let style = (try? c.decode(String.self, forKey: .shelf)) ?? (try? c.decode(String.self, forKey: .bookcaseShelf))
        let list = (try? c.decode([String].self, forKey: .keepsakes)) ?? (try? c.decode([String].self, forKey: .bookcaseKeepsakes))
        let spots = (try? c.decode([String: String].self, forKey: .keepsakeSpots)) ?? (try? c.decode([String: String].self, forKey: .bookcaseKeepsakeSpots))
        self.init(shelf: style.flatMap(Style.init(rawValue:)) ?? .plain, keepsakes: Self.clean(list ?? []), spots: Self.cleanSpots(spots ?? [:]))
    }
}

extension ShelfLook {
    /// Where the Library keeps your own look on this phone (UserDefaults).
    static let storageKey = "shelf.look"

    /// "oak|plant,cat": the look as one line, for remembering it on this phone between launches.
    /// Spots follow as JSON after a second bar: "oak|plant,cat|{"cat":"reading"}".
    var stored: String {
        let line = "\(shelf.rawValue)|\(keepsakes.map(\.rawValue).joined(separator: ","))"
        guard !spots.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: Dictionary(uniqueKeysWithValues: spots.map { ($0.key.rawValue, $0.value) }), options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return line }
        return "\(line)|\(json)"
    }

    init(stored: String) {
        let parts = stored.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        let style = parts.first.flatMap { Style(rawValue: String($0)) } ?? .plain
        let list = parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : []
        let spots = parts.count > 2 ? (try? JSONSerialization.jsonObject(with: Data(parts[2].utf8))) as? [String: String] : nil
        self.init(shelf: style, keepsakes: Self.clean(list), spots: Self.cleanSpots(spots ?? [:]))
    }
}
