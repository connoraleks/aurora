import XCTest
@testable import Aurora

/// A club's emblem and motto: the same cases as src/domain/club-look.test.ts.
final class ClubLookTests: XCTestCase {
    private func decode(_ json: String) throws -> ClubLook {
        try JSONDecoder().decode(ClubLook.self, from: Data(json.utf8))
    }

    func testAMottoIsOneTrimmedLine() {
        XCTAssertEqual(ClubLook.cleanMotto("  One more\n chapter  "), "One more chapter")
        XCTAssertEqual(ClubLook.cleanMotto("\t\n "), "")
    }

    func testAMottoHoldsSixtyCharactersCountedAsTheDatabaseCountsThem() {
        XCTAssertEqual(ClubLook.mottoMax, 60)
        XCTAssertEqual(ClubLook.cleanMotto(String(repeating: "x", count: 80)).count, 60)
        XCTAssertEqual(ClubLook.cleanMotto(String(repeating: "📚", count: 70)).unicodeScalars.count, 60)
        // Cut at a space leaves no space at the end.
        XCTAssertEqual(ClubLook.cleanMotto(String(repeating: "x", count: 59) + " tail"), String(repeating: "x", count: 59))
    }

    func testTypingKeepsSpacesAndStopsAtTheLimit() {
        XCTAssertEqual(ClubLook.typedMotto("One more "), "One more ")
        XCTAssertEqual(ClubLook.typedMotto("One\nmore"), "One more")
        XCTAssertEqual(ClubLook.typedMotto(String(repeating: "x", count: 80)).count, 60)
    }

    func testReadsWhatIsStoredAndDropsWhatThisAppCantDraw() throws {
        XCTAssertEqual(try decode(#"{"emblem":null,"motto":null}"#), .empty)
        XCTAssertEqual(try decode("{}"), .empty)
        XCTAssertEqual(
            try decode(##"{"emblem":{"frame":"seal","ink":"forest","motif":"worm","initials":"TR"},"motto":"One more chapter","color":"#1F3A68"}"##),
            ClubLook(emblem: Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: "TR"), motto: "One more chapter", color: "#1f3a68")
        )
        XCTAssertEqual(try decode(#"{"emblem":{"frame":"star","ink":"forest","motif":"worm"},"motto":12,"color":"red"}"#), .empty)
    }

    func testStoresNothingForWhatTheClubDoesntHave() {
        XCTAssertEqual(ClubLook.empty.stored, .empty)
        let look = ClubLook(emblem: Bookplate(frame: .round, ink: .navy, motif: .moon, initials: ""), motto: "  Slow readers  ", color: "#C1FFFE")
        XCTAssertEqual(look.stored, ClubLook(emblem: Bookplate(frame: .round, ink: .navy, motif: .moon, initials: ""), motto: "Slow readers", color: "#c1fffe"))
        // An emblem with nothing to print isn't saved.
        XCTAssertNil(ClubLook(emblem: Bookplate(frame: .round, ink: .navy, motif: nil, initials: ""), motto: "").stored.emblem)
    }

    func testKnowsWhenThereIsOne() {
        XCTAssertTrue(ClubLook.empty.isEmpty)
        XCTAssertFalse(ClubLook(emblem: nil, motto: "Hi").isEmpty)
        XCTAssertFalse(ClubLook(emblem: ClubLook.sampleEmblem(clubName: "Tuesday Readers"), motto: "").isEmpty)
    }

    func testHasTheColorItPickedElseTheEmblemsElseNone() {
        let plate = Bookplate(frame: .round, ink: .plum, motif: .cat, initials: "")
        XCTAssertEqual(ClubLook(emblem: plate, motto: "", color: "#c1fffe").pageColor, "#c1fffe")
        XCTAssertEqual(ClubLook(emblem: nil, motto: "", color: "#c1fffe").pageColor, "#c1fffe")
        XCTAssertEqual(ClubLook(emblem: plate, motto: "").pageColor, Bookplate.Ink.plum.hex)
        XCTAssertNil(ClubLook(emblem: nil, motto: "Hi").pageColor)
    }

    func testPrintsInTheEmblemsInkWhateverColorTheClubPicked() {
        XCTAssertEqual(ClubLook(emblem: Bookplate(frame: .round, ink: .plum, motif: .cat, initials: ""), motto: "Hi", color: "#c1fffe").ink, .plum)
        XCTAssertEqual(ClubLook(emblem: nil, motto: "Hi").ink, .charcoal)
        XCTAssertEqual(ClubLook.mottoInk, .charcoal)
    }

    func testStartsANewEmblemFromTheClubsInitials() {
        XCTAssertEqual(ClubLook.sampleEmblem(clubName: "Tuesday Readers"), Bookplate(frame: .round, ink: .oxblood, motif: .book, initials: "TR"))
        XCTAssertEqual(ClubLook.sampleEmblem(clubName: "  ").initials, "")
    }

    func testIsReadOutAsTheClubsEmblem() {
        XCTAssertEqual(
            ClubLook.emblemLabel(Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: "TR"), clubName: "Tuesday Readers"),
            "Tuesday Readers' emblem: bookworm, initials T R"
        )
        XCTAssertEqual(ClubLook.emblemLabel(Bookplate(frame: .seal, ink: .forest, motif: .moon, initials: ""), clubName: "Night Owl Club"), "Night Owl Club's emblem: moon")
        XCTAssertEqual(ClubLook.emblemLabel(Bookplate(frame: .seal, ink: .forest, motif: nil, initials: "AB")), "Club emblem: initials A B")
    }

    func testAnInviteCarriesTheClubsLook() throws {
        let row = #""club_id":"0d9a4f8e-2a59-4d0a-8e0b-6a8f0c6d2b11","club_name":"Tuesday Readers","member_count":4,"role":"member""#
        let plain = try JSONDecoder().decode(AuroraAPI.InvitePreview.self, from: Data("{\(row)}".utf8))
        XCTAssertEqual(plain.look, .empty)
        let dressed = try JSONDecoder().decode(
            AuroraAPI.InvitePreview.self,
            from: Data(#"{\#(row),"emblem":{"frame":"plate","ink":"teal","motif":"key"},"motto":"Slow readers"}"#.utf8)
        )
        XCTAssertEqual(dressed.clubName, "Tuesday Readers")
        XCTAssertEqual(dressed.look, ClubLook(emblem: Bookplate(frame: .plate, ink: .teal, motif: .key, initials: ""), motto: "Slow readers"))
    }
}
