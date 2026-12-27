import SwiftUI
import XCTest
@testable import Aurora

/// Mirrors src/domain/shelf-look.test.ts: the same row in, the same shelf look out.
final class ShelfLookTests: XCTestCase {
    private func decode(_ json: String) throws -> ShelfLook {
        try JSONDecoder().decode(ShelfLook.self, from: Data(json.utf8))
    }

    func testReadsTheProfileRowAndTheSettingsColumns() throws {
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":["plant","cat"]}"#), ShelfLook(shelf: .oak, keepsakes: [.plant, .cat]))
        XCTAssertEqual(try decode(#"{"bookcase_shelf":"glass","bookcase_keepsakes":["tome"]}"#), ShelfLook(shelf: .glass, keepsakes: [.tome]))
    }

    func testIsThePlainLookForAnythingItCantRead() throws {
        for raw in ["{}", #"{"shelf":"marble"}"#, #"{"shelf":3,"keepsakes":"plant"}"#, #"{"shelf":null,"keepsakes":null}"#] {
            XCTAssertEqual(try decode(raw), ShelfLook(), raw)
        }
        XCTAssertEqual(try decode(#"{"shelf":"walnut","keepsakes":["plant","sword","plant"]}"#), ShelfLook(shelf: .walnut, keepsakes: [.plant]))
    }

    func testTheBookcaseRowCarriesTheLook() throws {
        let row = #"{"arrange":"series","stack_series":true,"show_dates":true,"pinned":[],"shelf":"walnut","keepsakes":["mug","globe"]}"#
        let bookcase = try JSONDecoder().decode(ProfileBookcase.self, from: Data(row.utf8))
        XCTAssertEqual(bookcase.look, ShelfLook(shelf: .walnut, keepsakes: [.mug, .globe]))
        XCTAssertEqual(bookcase.arrange, .series)
        // A row from before the shelf look: the plain look.
        XCTAssertEqual(try JSONDecoder().decode(ProfileBookcase.self, from: Data(#"{"arrange":"status"}"#.utf8)).look, ShelfLook())
    }

    func testKeepsKnownKeepsakesNoneTwiceSevenAtMost() {
        XCTAssertEqual(ShelfLook.clean(["cat", "cat", "plant", "dragon"]), [.cat, .plant])
        XCTAssertEqual(ShelfLook.clean(Keepsake.allCases.map(\.rawValue)).count, ShelfLook.maxKeepsakes)
    }

    func testEveryKeepsakeComesWithAStampThatHasWords() {
        for keepsake in Keepsake.allCases {
            XCTAssertFalse(keepsake.goal.isEmpty, keepsake.rawValue)
            XCTAssertFalse(keepsake.stampName.isEmpty, keepsake.rawValue)
            XCTAssertNotEqual(keepsake.stampName, keepsake.stamp, "\(keepsake.rawValue): no such stamp")
        }
        XCTAssertEqual(Keepsake.plant.goal, "Read 7 days in a row")
        XCTAssertEqual(Keepsake.bookend_left.goal, "Start your first book")
        XCTAssertEqual(Keepsake.bookends.goal, "Finish your first book")
        XCTAssertEqual(Keepsake.candle.goal, "Read 1,000 pages, in any format")
        XCTAssertEqual(Keepsake.plant.label, "Plant, a keepsake from the On a roll stamp")
    }

    func testStampsEarnTheirKeepsakesInTheListsOrder() {
        XCTAssertEqual(ShelfLook.earned(stamps: [String]()), [])
        XCTAssertEqual(ShelfLook.earned(stamps: ["beginnings"]), [.bookend_left])
        XCTAssertEqual(ShelfLook.earned(stamps: ["regular", "bookworm", "night_owl"]), [.bookends, .cat])
    }

    func testSetsOutOnlyEarnedKeepsakesSevenAtMost() {
        let all = Keepsake.allCases
        XCTAssertEqual(ShelfLook().toggling(.plant, on: true, earned: all), .success(ShelfLook(keepsakes: [.plant])))
        XCTAssertEqual(ShelfLook(keepsakes: [.plant, .cat]).toggling(.plant, on: true, earned: all), .success(ShelfLook(keepsakes: [.cat, .plant])))
        XCTAssertEqual(ShelfLook(shelf: .oak, keepsakes: [.plant, .cat]).toggling(.plant, on: false, earned: all), .success(ShelfLook(shelf: .oak, keepsakes: [.cat])))

        let locked = ShelfLook().toggling(.plant, on: true, earned: [.cat])
        XCTAssertEqual(locked, .failure(.notEarned(.plant)))
        XCTAssertEqual(ShelfLook.ToggleError.notEarned(.plant).message, "Plant comes with the On a roll stamp: read 7 days in a row.")

        let seven = ShelfLook(keepsakes: Array(all.prefix(7)))
        XCTAssertEqual(seven.toggling(.tome, on: true, earned: all), .failure(.full))
        XCTAssertEqual(ShelfLook.ToggleError.full.message, "You can set out 7 keepsakes. Put one away first.")
    }

    func testBookendsStandAroundTheBooksUntilOneIsMoved() {
        // The left one came later in the list (it was added to shelves that had the pair): nobody else's turn changes.
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b", "c"], keepsakes: [.plant, .bookends, .cat, .bookend_left]), [[.plant], [.bookend_left, .bookends], [.cat]])
        // Whichever was set out first says where.
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.bookend_left, .plant, .bookends]), [[.bookend_left, .bookends], [.plant]])
        // Either one alone finds its own shelf like the rest.
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .bookend_left]), [[.plant], [.bookend_left]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .bookends]), [[.plant], [.bookends]])
        // Moving one leaves the other where it stood.
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.bookends, .bookend_left], chosen: [.bookends: .init(section: "b")]), [[.bookend_left], [.bookends]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.bookends, .bookend_left], chosen: [.bookend_left: .init(section: "b")]), [[.bookends], [.bookend_left]])
        // A moved pair, as the migration leaves it: side by side in front of the same book.
        let spots: [Keepsake: ShelfLook.Spot] = [.bookends: .init(section: "a", before: "2", order: 1.5), .bookend_left: .init(section: "a", before: "2", order: 1.499), .cat: .init(section: "a", before: "2", order: 1)]
        let standing = ShelfLook.spots(sections: ["a"], keepsakes: [.cat, .bookends, .bookend_left], chosen: spots)[0]
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: [["1"], ["2"]], standing: standing, spots: spots), [[], [.cat, .bookend_left, .bookends], []])
        // A pair nobody moved has the section's books between it, and the others stay at the end.
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: [["1"], ["2"]], standing: [.bookend_left, .bookends, .cat]), [[.bookend_left], [], [.bookends, .cat]])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: [["1"], ["2"]], standing: [.bookend_left], spots: [.bookend_left: .init(section: "elsewhere", before: "2")]), [[.bookend_left], [], []])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: [], standing: [.bookend_left, .bookends]), [[.bookend_left, .bookends]])
        // Let go at the end, the left one stays there.
        let end = ShelfLook(keepsakes: [.bookends, .bookend_left]).placing(.bookend_left, in: "a", tiles: [.keepsake(.bookend_left), .book("1"), .keepsake(.bookends)], at: 3)
        XCTAssertEqual(end, .init(section: "a", order: 1))
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: [["1"]], standing: [.bookends, .bookend_left], spots: end.map { [.bookend_left: $0] } ?? [:]), [[], [.bookends, .bookend_left]])
    }

    func testStandsOneKeepsakeAtTheEndOfEachSectionComingBackAround() {
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b", "c"], keepsakes: [.plant, .cat]), [[.plant], [.cat], []])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat, .mug]), [[.plant, .mug], [.cat]])
        XCTAssertEqual(ShelfLook.spots(sections: [], keepsakes: [.plant]), [])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: []), [[], []])
    }

    /// The same cases as src/domain/shelf-look.test.ts.
    func testStandsOnTheShelfItWasMovedToAndNeverMovesAnother() {
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b", "c"], keepsakes: [.plant, .cat, .mug], chosen: [.cat: .init(section: "a")]), [[.plant, .cat], [], [.mug]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat], chosen: [.plant: .init(section: "b"), .cat: .init(section: "b")]), [[], [.plant, .cat]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat], chosen: [.plant: .init(section: "b", order: 2), .cat: .init(section: "b")]), [[], [.cat, .plant]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat], chosen: [.plant: .init(section: "finished-2019", order: 9)]), [[.plant], [.cat]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant], chosen: [.cat: .init(section: "a")]), [[.plant], []])
    }

    func testStandsInFrontOfTheBookItWasPutBefore() {
        let tiles = [["1"], ["2", "3"], ["4"]]
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: tiles, standing: [.plant, .cat]), [[], [], [], [.plant, .cat]])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: tiles, standing: [.plant, .cat], spots: [.plant: .init(section: "a", before: "1")]), [[.plant], [], [], [.cat]])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: tiles, standing: [.plant], spots: [.plant: .init(section: "a", before: "3")]), [[], [.plant], [], []])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: tiles, standing: [.plant], spots: [.plant: .init(section: "a", before: "9")]), [[], [], [], [.plant]])
        XCTAssertEqual(ShelfLook.gaps(section: "a", tiles: tiles, standing: [.plant], spots: [.plant: .init(section: "b", before: "1")]), [[], [], [], [.plant]])
    }

    func testGoesWhereItIsLetGo() {
        let look = ShelfLook(keepsakes: [.plant, .cat, .mug])
        let books: [ShelfLook.Tile] = [.book("a1"), .book("b2")]
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: books, at: 0), .init(section: "a", before: "a1"))
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: books, at: 1), .init(section: "a", before: "b2"))
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: books, at: 2), .init(section: "a"))
        let withCat: [ShelfLook.Tile] = [.book("a1"), .keepsake(.cat), .book("b2")]
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: withCat, at: 1), .init(section: "a", before: "b2", order: 0))
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: withCat, at: 2), .init(section: "a", before: "b2", order: 2))
        XCTAssertEqual(look.placing(.plant, in: "a", tiles: [.book("a1"), .keepsake(.cat), .keepsake(.mug)], at: 2), .init(section: "a", order: 1.5))
        XCTAssertNil(look.placing(.cat, in: "a", tiles: withCat, at: 1))
        XCTAssertNil(look.placing(.cat, in: "a", tiles: withCat, at: 2))
        XCTAssertEqual(look.placing(.cat, in: "a", tiles: withCat, at: 3), .init(section: "a"))
        XCTAssertEqual(look.placing(.cat, in: "a", tiles: withCat, at: 0), .init(section: "a", before: "a1"))
    }

    func testStandsExactlyThereAfterwards() {
        let books = ["1", "2", "3"]
        var look = ShelfLook(keepsakes: [.plant, .cat, .mug, .globe])
        func draw() -> [ShelfLook.Tile] {
            let standing = ShelfLook.spots(sections: ["a"], keepsakes: look.keepsakes, chosen: look.spots)[0]
            return ShelfLook.gaps(section: "a", tiles: books.map { [$0] }, standing: standing, spots: look.spots).enumerated().flatMap { i, gap in
                gap.map(ShelfLook.Tile.keepsake) + (i < books.count ? [.book(books[i])] : [])
            }
        }
        for step in 0 ..< 200 {
            let keepsake = look.keepsakes[(step * 7) % 4]
            let before = draw()
            let at = (step * 5) % (before.count + 1)
            let me = ShelfLook.Tile.keepsake(keepsake)
            let expected = before.prefix(at).filter { $0 != me } + [me] + before.dropFirst(at).filter { $0 != me }
            if let spot = look.placing(keepsake, in: "a", tiles: before, at: at) { look = look.moving(keepsake, to: spot) }
            XCTAssertEqual(draw(), expected, "step \(step)")
        }
    }

    func testFindsTheNearestTileWithNoDeadSpace() {
        // Two rows of three, 100 by 150, 20 apart; the second row has one tile.
        let boxes = [0, 120, 240].map { CGRect(x: $0, y: 0, width: 100, height: 150) } + [CGRect(x: 0, y: 180, width: 100, height: 150)]
        func near(_ x: CGFloat, _ y: CGFloat) -> [Int]? { ShelfLook.nearestTile(boxes, to: CGPoint(x: x, y: y)).map { [$0.index, $0.after ? 1 : 0] } }
        XCTAssertEqual(near(130, 70), [1, 0])
        XCTAssertEqual(near(200, 70), [1, 1])
        XCTAssertEqual(near(236, 70), [2, 0])
        XCTAssertEqual(near(330, 290), [3, 1])
        XCTAssertNil(ShelfLook.nearestTile([], to: .zero))
    }

    func testMovesToASpotAndBack() {
        let look = ShelfLook(keepsakes: [.plant]).moving(.plant, to: .init(section: "reading"))
        XCTAssertEqual(look.spots, [.plant: .init(section: "reading")])
        XCTAssertEqual(look.moving(.plant, to: nil).spots, [:])
        XCTAssertEqual(ShelfLook().moving(.plant, to: .init(section: String(repeating: "x", count: 300))).spots[.plant]?.section.count, 200)
        XCTAssertEqual(Keepsake.comingWith(stamp: "goal_getter"), .trophy)
        XCTAssertNil(Keepsake.comingWith(stamp: "nothing"))
    }

    func testReadsSpotsFromTheProfileRowAndTheSettingsColumns() throws {
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":["plant"],"keepsake_spots":{"plant":{"section":"finished-2025","before":"ABC","order":1.5}}}"#).spots,
                       [.plant: .init(section: "finished-2025", before: "abc", order: 1.5)])
        XCTAssertEqual(try decode(#"{"bookcase_shelf":"oak","bookcase_keepsakes":[],"bookcase_keepsake_spots":{"cat":{"section":"reading"}}}"#).spots, [.cat: .init(section: "reading")])
        // One spot that can't be read doesn't cost the others.
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":[],"keepsake_spots":{"plant":"reading","sword":{"section":"a"},"mug":{"section":""},"cat":{"section":"a","before":3,"order":"x"}}}"#).spots,
                       [.cat: .init(section: "a")])
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":[],"keepsake_spots":[1]}"#).spots, [:])
    }

    func testSavesOnlyEarnedKeepsakes() {
        XCTAssertNil(ShelfLook(shelf: .oak, keepsakes: [.plant, .cat]).problem(earned: [.plant, .cat]))
        XCTAssertNil(ShelfLook().problem(earned: []))
        XCTAssertEqual(ShelfLook(shelf: .oak, keepsakes: [.plant]).problem(earned: []), "Plant comes with the On a roll stamp. Earn it first.")
        XCTAssertEqual(ShelfLook(keepsakes: Keepsake.allCases).problem(earned: Keepsake.allCases), "You can set out 7 keepsakes.")
    }

    func testAKeepsakeThatStartsARowStandsInAShortOne() {
        // Three columns, five books: the first keepsake (tile 5) shares the second row with covers.
        XCTAssertFalse(ShelfLook.standsAlone(index: 5, firstKeepsake: 5, columns: 3))
        // A second keepsake starts the third row, which holds keepsakes alone.
        XCTAssertTrue(ShelfLook.standsAlone(index: 6, firstKeepsake: 5, columns: 3))
        // Six books fill two rows: the keepsake starts its own.
        XCTAssertTrue(ShelfLook.standsAlone(index: 6, firstKeepsake: 6, columns: 3))
        // Books never do, and nothing does before the grid is measured.
        XCTAssertFalse(ShelfLook.standsAlone(index: 2, firstKeepsake: 6, columns: 3))
        XCTAssertFalse(ShelfLook.standsAlone(index: 6, firstKeepsake: 6, columns: 0))
        // No books at all: every keepsake stands alone.
        XCTAssertTrue(ShelfLook.standsAlone(index: 0, firstKeepsake: 0, columns: 4))
    }

    func testARowOfKeepsakesAloneIsAsTallAsItsTallest() {
        XCTAssertEqual(Keepsake.tome.height, 0.5, accuracy: 0.0001)
        XCTAssertEqual(Keepsake.plant.height, 56.0 / 48.0, accuracy: 0.0001)
        for keepsake in Keepsake.allCases {
            XCTAssertGreaterThanOrEqual(keepsake.height, 0.5, keepsake.rawValue)
            XCTAssertLessThanOrEqual(keepsake.height, 1.5, keepsake.rawValue)
        }
        // The same numbers as src/domain/shelf-look.test.ts.
        XCTAssertEqual(ShelfLook.rowStand([.tome]), 0.5)
        XCTAssertEqual(ShelfLook.rowStand([.cat]), 0.5)
        XCTAssertEqual(ShelfLook.rowStand([.mug]), 0.67)
        XCTAssertEqual(ShelfLook.rowStand([.plant]), 1.02)
        XCTAssertEqual(ShelfLook.rowStand([.cat, .plant, .mug]), 1.02)
        XCTAssertEqual(ShelfLook.rowStand([]), 0.5)

        // Three columns, five books, then a plant and a cat: the plant shares the covers' row
        // (a cover's height), the cat starts a row of its own, as tall as a cat.
        XCTAssertEqual(ShelfLook.stand(index: 5, firstKeepsake: 5, keepsakes: [.plant, .cat], columns: 3), 1.5)
        XCTAssertEqual(ShelfLook.stand(index: 6, firstKeepsake: 5, keepsakes: [.plant, .cat], columns: 3), 0.5)
        // Six books, then a cat and a plant in one row of their own: both as tall as the plant.
        XCTAssertEqual(ShelfLook.stand(index: 6, firstKeepsake: 6, keepsakes: [.cat, .plant], columns: 3), 1.02)
        XCTAssertEqual(ShelfLook.stand(index: 7, firstKeepsake: 6, keepsakes: [.cat, .plant], columns: 3), 1.02)
        // Before the grid is measured: a cover's height.
        XCTAssertEqual(ShelfLook.stand(index: 6, firstKeepsake: 6, keepsakes: [.cat], columns: 0), 1.5)
    }

    func testRemembersTheLookAsOneLine() {
        let look = ShelfLook(shelf: .oak, keepsakes: [.plant, .cat])
        XCTAssertEqual(look.stored, "oak|plant,cat")
        XCTAssertEqual(ShelfLook(stored: look.stored), look)
        XCTAssertEqual(ShelfLook().stored, "none|")
        XCTAssertEqual(ShelfLook(stored: "none|"), ShelfLook())
        XCTAssertEqual(ShelfLook(stored: ""), ShelfLook())
        XCTAssertEqual(ShelfLook(stored: "marble|sword,plant"), ShelfLook(keepsakes: [.plant]))
        XCTAssertEqual(ShelfLook(stored: "glass"), ShelfLook(shelf: .glass))
        // Spots follow as JSON; a key can hold a bar.
        let moved = ShelfLook(shelf: .oak, keepsakes: [.plant, .cat], spots: [.cat: .init(section: "series-a|b", before: "a1")])
        XCTAssertEqual(moved.stored, #"oak|plant,cat|{"cat":{"before":"a1","section":"series-a|b"}}"#)
        XCTAssertEqual(ShelfLook(stored: moved.stored), moved)
        XCTAssertEqual(ShelfLook(stored: "oak|plant|not json"), ShelfLook(shelf: .oak, keepsakes: [.plant]))
    }

    func testReadsTheShelfBack() throws {
        // Blur until one is picked, and for anything it can't read.
        XCTAssertEqual(try decode(#"{"shelf":"oak"}"#).back, .blur)
        XCTAssertEqual(try decode(#"{"shelf":"oak","back":"brick"}"#).back, .blur)
        XCTAssertEqual(try decode(#"{"shelf":"oak","back":"wood"}"#), ShelfLook(shelf: .oak, back: .wood))
        XCTAssertEqual(try decode(#"{"bookcase_shelf":"glass","bookcase_back":"none"}"#), ShelfLook(shelf: .glass, back: .plain))
        let row = #"{"arrange":"series","shelf":"walnut","back":"color","keepsakes":["mug"]}"#
        XCTAssertEqual(try JSONDecoder().decode(ProfileBookcase.self, from: Data(row.utf8)).look, ShelfLook(shelf: .walnut, back: .color, keepsakes: [.mug]))
        XCTAssertEqual(ShelfLook.Back.allCases.map(\.rawValue), ["none", "blur", "wood", "color"])
        XCTAssertEqual(ShelfLook.Back.allCases.map(\.label), ["None", "Blur", "Wood", "Color"])
    }

    func testRemembersTheShelfBackInTheSameLine() {
        // Blur leaves the line as it was before backs, so a line saved by an older build reads the same.
        XCTAssertEqual(ShelfLook(shelf: .oak, back: .blur, keepsakes: [.plant]).stored, "oak|plant")
        for back in ShelfLook.Back.allCases {
            let look = ShelfLook(shelf: .walnut, back: back, keepsakes: [.plant, .cat], spots: [.cat: .init(section: "a:b|c")])
            XCTAssertEqual(ShelfLook(stored: look.stored), look, back.rawValue)
        }
        XCTAssertEqual(ShelfLook(shelf: .oak, back: .wood, keepsakes: [.plant]).stored, "oak:wood|plant")
        XCTAssertEqual(ShelfLook(stored: "oak:brick|plant"), ShelfLook(shelf: .oak, keepsakes: [.plant]))
        XCTAssertEqual(ShelfLook(stored: "glass:none"), ShelfLook(shelf: .glass, back: .plain))
    }

    func testReadsAndRemembersTheShelfEdge() throws {
        // Labels until the thin one is picked, and for anything it can't read.
        XCTAssertEqual(try decode(#"{"shelf":"oak"}"#).edge, .labels)
        XCTAssertEqual(try decode(#"{"shelf":"oak","edge":"round"}"#).edge, .labels)
        XCTAssertEqual(try decode(#"{"shelf":"oak","edge":"thin"}"#), ShelfLook(shelf: .oak, edge: .thin))
        XCTAssertEqual(try decode(#"{"bookcase_shelf":"glass","bookcase_edge":"thin"}"#), ShelfLook(shelf: .glass, edge: .thin))
        XCTAssertEqual(ShelfLook.Edge.allCases.map(\.label), ["Labels", "Thin with ratings", "Thin with names"])
        for back in ShelfLook.Back.allCases {
            for edge in ShelfLook.Edge.allCases {
                let look = ShelfLook(shelf: .walnut, back: back, edge: edge, keepsakes: [.plant])
                XCTAssertEqual(ShelfLook(stored: look.stored), look, "\(back) \(edge)")
            }
            let look = ShelfLook(shelf: .walnut, back: back, edge: .thin, keepsakes: [.plant], spots: [.plant: .init(section: "a:b|c")])
            XCTAssertEqual(ShelfLook(stored: look.stored), look, back.rawValue)
        }
        XCTAssertEqual(ShelfLook(shelf: .oak, edge: .thin, keepsakes: [.plant]).stored, "oak:blur:thin|plant")
        XCTAssertEqual(ShelfLook(stored: "oak:wood:round|plant"), ShelfLook(shelf: .oak, back: .wood, keepsakes: [.plant]))
    }

    func testABackNeedsAShelfAndAChoice() {
        let teal = PageTheme(rawBackdrop: "custom", rawAccent: "custom", rawFont: "serif", accentColor: "#e8b86b", backdropColor: "#4f787c", rawCards: "custom", cardColor: "#6b4a7a")
        for style in ShelfLook.Style.allCases {
            XCTAssertEqual(style.backWood == nil, style == .plain, style.rawValue)
            for back in ShelfLook.Back.allCases {
                let paint = ShelfBackPaint(ShelfLook(shelf: style, back: back), on: teal)
                XCTAssertEqual(paint == nil, style == .plain || back == .plain, "\(style.rawValue)/\(back.rawValue)")
                if let paint { XCTAssertEqual(paint.kind, back == .blur ? .haze : back == .wood ? .planks : .panel) }
            }
        }
        // Blur follows the page and Color the cards; without a theme they share the app's own tone.
        // Compared as they are drawn: two colors that change with Night and Paper never count as equal.
        func drawn(_ back: ShelfLook.Back, on theme: PageTheme?, _ scheme: ColorScheme) -> Color.Resolved? {
            var here = EnvironmentValues()
            here.colorScheme = scheme
            return ShelfBackPaint(ShelfLook(shelf: .oak, back: back), on: theme)?.from.resolve(in: here)
        }
        for scheme in [ColorScheme.dark, .light] {
            XCTAssertNotNil(drawn(.color, on: teal, scheme))
            XCTAssertNotEqual(drawn(.color, on: teal, scheme), drawn(.blur, on: teal, scheme))
            XCTAssertEqual(drawn(.color, on: nil, scheme), drawn(.blur, on: nil, scheme))
        }
    }

    func testTheBacksOfTheRowsJoinIntoOneBookcase() {
        let tiles: [ShelfBoards.Standing] = [.init(top: 10, line: 150.2), .init(top: 60, line: 149.8), .init(top: 200, line: 322)]
        // The first from above its tallest tile, the next from the bottom of the board above it.
        XCTAssertEqual(ShelfBoards.backs(tiles, rise: 12, board: 44), [.init(top: -2, line: 150), .init(top: 194, line: 322)])
        XCTAssertEqual(ShelfBoards.backs([], rise: 12, board: 44), [])
        // On thin boards each row has a back of its own, above its own tallest tile.
        XCTAssertEqual(ShelfBoards.backs(tiles, rise: 12, board: 11, joined: false), [.init(top: -2, line: 150), .init(top: 188, line: 322)])
        // A book and a keepsake a hair apart, on either side of a rounding: one shelf, not two.
        let split: [ShelfBoards.Standing] = [.init(top: 10, line: 150.6), .init(top: 30, line: 150.4)]
        XCTAssertEqual(ShelfBoards.backs(split, rise: 12, board: 44), [.init(top: -2, line: 150)])
        XCTAssertEqual(ShelfBoards.rows([150.6, 150.4, 320]), [150, 320])
    }

    func testOnlyThePlainLookHasNoBoard() {
        for style in ShelfLook.Style.allCases {
            XCTAssertEqual(style.material == nil, style == .plain, style.rawValue)
        }
        XCTAssertEqual(ShelfLook.Style.plain.rawValue, "none")
        XCTAssertEqual(ShelfLook.Style.allCases.map(\.rawValue), ["none", "oak", "walnut", "white", "glass"])
    }

    func testEveryKeepsakeHasADrawingInsideItsBox() {
        XCTAssertEqual(Set(KeepsakeArt.layers.keys), Set(Keepsake.allCases.map(\.rawValue)))
        for keepsake in Keepsake.allCases {
            XCTAssertFalse(keepsake.art.isEmpty, keepsake.rawValue)
            for layer in keepsake.art {
                // A fill or a stroke, never both, and a stroke has a width.
                XCTAssertNotEqual(layer.fill == nil, layer.stroke == nil, keepsake.rawValue)
                if layer.stroke != nil { XCTAssertGreaterThan(layer.width ?? 0, 0, keepsake.rawValue) }
                let steps = BookplateRules.steps(layer.d)
                XCTAssertFalse(steps.isEmpty, keepsake.rawValue)
                let bounds = KeepsakeView.path(layer.d).boundingRect
                XCTAssertGreaterThanOrEqual(bounds.minX, -0.01, keepsake.rawValue)
                XCTAssertGreaterThanOrEqual(bounds.minY, -0.01, keepsake.rawValue)
                XCTAssertLessThanOrEqual(bounds.maxX, CGFloat(KeepsakeArt.boxWidth) + 0.01, keepsake.rawValue)
                XCTAssertLessThanOrEqual(bounds.maxY, CGFloat(KeepsakeArt.boxHeight) + 0.01, keepsake.rawValue)
            }
        }
    }

    func testOneBoardPerRowOfTiles() {
        XCTAssertEqual(ShelfBoards.rows([150.2, 149.8, 150, 322, 322.4]), [150, 322])
        XCTAssertEqual(ShelfBoards.rows([]), [])
    }

    func testCountsTheColumnsOfACoverGrid() {
        // 96-point covers with 14 between them.
        XCTAssertEqual(CoverGrid<EmptyView>.columns(width: 316, minimum: 96, spacing: 14), 3)
        XCTAssertEqual(CoverGrid<EmptyView>.columns(width: 426, minimum: 96, spacing: 14), 4)
        XCTAssertEqual(CoverGrid<EmptyView>.columns(width: 60, minimum: 96, spacing: 14), 1)
    }
}
