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

    func testKeepsKnownKeepsakesNoneTwiceSixAtMost() {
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
        XCTAssertEqual(Keepsake.bookends.goal, "Finish your first book")
        XCTAssertEqual(Keepsake.candle.goal, "Read 1,000 pages, in any format")
        XCTAssertEqual(Keepsake.plant.label, "Plant, a keepsake from the On a roll stamp")
    }

    func testStampsEarnTheirKeepsakesInTheListsOrder() {
        XCTAssertEqual(ShelfLook.earned(stamps: [String]()), [])
        XCTAssertEqual(ShelfLook.earned(stamps: ["regular", "bookworm", "night_owl"]), [.bookends, .cat])
    }

    func testSetsOutOnlyEarnedKeepsakesSixAtMost() {
        let all = Keepsake.allCases
        XCTAssertEqual(ShelfLook().toggling(.plant, on: true, earned: all), .success(ShelfLook(keepsakes: [.plant])))
        XCTAssertEqual(ShelfLook(keepsakes: [.plant, .cat]).toggling(.plant, on: true, earned: all), .success(ShelfLook(keepsakes: [.cat, .plant])))
        XCTAssertEqual(ShelfLook(shelf: .oak, keepsakes: [.plant, .cat]).toggling(.plant, on: false, earned: all), .success(ShelfLook(shelf: .oak, keepsakes: [.cat])))

        let locked = ShelfLook().toggling(.plant, on: true, earned: [.cat])
        XCTAssertEqual(locked, .failure(.notEarned(.plant)))
        XCTAssertEqual(ShelfLook.ToggleError.notEarned(.plant).message, "Plant comes with the On a roll stamp: read 7 days in a row.")

        let six = ShelfLook(keepsakes: Array(all.prefix(6)))
        XCTAssertEqual(six.toggling(.tome, on: true, earned: all), .failure(.full))
        XCTAssertEqual(ShelfLook.ToggleError.full.message, "You can set out 6 keepsakes. Put one away first.")
    }

    func testStandsOneKeepsakeAtTheEndOfEachSectionComingBackAround() {
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b", "c"], keepsakes: [.plant, .cat]), [[.plant], [.cat], []])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat, .mug]), [[.plant, .mug], [.cat]])
        XCTAssertEqual(ShelfLook.spots(sections: [], keepsakes: [.plant]), [])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: []), [[], []])
    }

    /// The same cases as src/domain/shelf-look.test.ts.
    func testStandsOnTheShelfItWasMovedToTheRestOnShelvesNobodyChose() {
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b", "c"], keepsakes: [.plant, .cat, .mug], chosen: [.cat: "a"]), [[.cat], [.plant], [.mug]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat], chosen: [.plant: "b", .cat: "b"]), [[], [.plant, .cat]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat], chosen: [.plant: "finished-2019"]), [[.plant], [.cat]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant, .cat, .mug], chosen: [.plant: "a", .cat: "b"]), [[.plant, .mug], [.cat]])
        XCTAssertEqual(ShelfLook.spots(sections: ["a", "b"], keepsakes: [.plant], chosen: [.cat: "a"]), [[.plant], []])
    }

    func testMovesToAShelfAndBack() {
        let look = ShelfLook(keepsakes: [.plant]).moving(.plant, to: "reading")
        XCTAssertEqual(look.spots, [.plant: "reading"])
        XCTAssertEqual(look.moving(.plant, to: nil).spots, [:])
        XCTAssertEqual(ShelfLook().moving(.plant, to: String(repeating: "x", count: 300)).spots[.plant]?.count, 200)
        XCTAssertEqual(ShelfLook.cleanSpots(["plant": "reading", "sword": "reading", "cat": "", "tome": String(repeating: "x", count: 201)]), [.plant: "reading"])
        XCTAssertEqual(Keepsake.comingWith(stamp: "goal_getter"), .trophy)
        XCTAssertNil(Keepsake.comingWith(stamp: "nothing"))
    }

    func testReadsSpotsFromTheProfileRowAndTheSettingsColumns() throws {
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":["plant"],"keepsake_spots":{"plant":"finished-2025"}}"#).spots, [.plant: "finished-2025"])
        XCTAssertEqual(try decode(#"{"bookcase_shelf":"oak","bookcase_keepsakes":[],"bookcase_keepsake_spots":{"cat":"reading"}}"#).spots, [.cat: "reading"])
        XCTAssertEqual(try decode(#"{"shelf":"oak","keepsakes":[],"keepsake_spots":[1]}"#).spots, [:])
    }

    func testSavesOnlyEarnedKeepsakes() {
        XCTAssertNil(ShelfLook(shelf: .oak, keepsakes: [.plant, .cat]).problem(earned: [.plant, .cat]))
        XCTAssertNil(ShelfLook().problem(earned: []))
        XCTAssertEqual(ShelfLook(shelf: .oak, keepsakes: [.plant]).problem(earned: []), "Plant comes with the On a roll stamp. Earn it first.")
        XCTAssertEqual(ShelfLook(keepsakes: Keepsake.allCases).problem(earned: Keepsake.allCases), "You can set out 6 keepsakes.")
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
        let moved = ShelfLook(shelf: .oak, keepsakes: [.plant, .cat], spots: [.cat: "series-a|b"])
        XCTAssertEqual(moved.stored, #"oak|plant,cat|{"cat":"series-a|b"}"#)
        XCTAssertEqual(ShelfLook(stored: moved.stored), moved)
        XCTAssertEqual(ShelfLook(stored: "oak|plant|not json"), ShelfLook(shelf: .oak, keepsakes: [.plant]))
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
