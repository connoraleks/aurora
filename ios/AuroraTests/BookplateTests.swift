import XCTest
@testable import Aurora

/// Mirrors src/domain/bookplate.test.ts: the same bookplate in, the same drawing out.
final class BookplateTests: XCTestCase {
    private typealias MotifBox = BookplateRules.MotifBox
    private typealias InitialsBox = BookplateRules.InitialsBox
    private typealias PlateLayout = BookplateRules.PlateLayout

    private func plate(frame: Bookplate.Frame = .round, motif: Bookplate.Motif? = .book, initials: String = "CA") -> Bookplate {
        Bookplate(frame: frame, ink: .oxblood, motif: motif, initials: initials)
    }

    private func decode(_ json: String) -> Bookplate? {
        (try? JSONDecoder().decode(Lossy<Bookplate>?.self, from: Data(json.utf8)))?.value
    }

    private func stored(_ plate: Bookplate?) throws -> String? {
        guard let plate = BookplateRules.toStore(plate) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(plate), as: UTF8.self)
    }

    func testInitialsKeepCapitalsAndDigitsFoldAccentsAndStopAtThree() {
        XCTAssertEqual(BookplateRules.cleanInitials("ca"), "CA")
        XCTAssertEqual(BookplateRules.cleanInitials(" c. a. "), "CA")
        XCTAssertEqual(BookplateRules.cleanInitials("Élö"), "ELO")
        XCTAssertEqual(BookplateRules.cleanInitials("r2d2"), "R2D")
        XCTAssertEqual(BookplateRules.cleanInitials("书虫 🐛"), "")
    }

    func testANameSuggestsItsFirstAndLastWord() {
        XCTAssertEqual(BookplateRules.initialsFromName("Connor Aleks"), "CA")
        XCTAssertEqual(BookplateRules.initialsFromName("  mary jane watson "), "MW")
        XCTAssertEqual(BookplateRules.initialsFromName("Cher"), "C")
        XCTAssertEqual(BookplateRules.initialsFromName(""), "")
    }

    func testReadsWhatTheDatabaseStores() {
        XCTAssertEqual(decode(#"{"frame":"seal","ink":"forest","motif":"worm","initials":"CA"}"#), Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: "CA"))
        XCTAssertEqual(decode(#"{"frame":"plate","ink":"navy","initials":"R2"}"#), Bookplate(frame: .plate, ink: .navy, motif: nil, initials: "R2"))
        XCTAssertEqual(decode(#"{"frame":"round","ink":"rust","motif":"cat"}"#), Bookplate(frame: .round, ink: .rust, motif: .cat, initials: ""))
    }

    func testHasNoneForNothingOrForAFrameOrInkItCantDraw() {
        for raw in ["null", #""round""#, "[]", "{}", #"{"frame":"hexagon","ink":"navy","motif":"cat"}"#, #"{"frame":"round","ink":"pink","motif":"cat"}"#, #"{"frame":"round","ink":"navy"}"#] {
            XCTAssertNil(decode(raw), raw)
        }
    }

    func testFallsBackToTheInitialsWhenANewerAppAddedTheDrawing() {
        XCTAssertEqual(decode(#"{"frame":"round","ink":"navy","motif":"dragon","initials":"CA"}"#), Bookplate(frame: .round, ink: .navy, motif: nil, initials: "CA"))
        XCTAssertNil(decode(#"{"frame":"round","ink":"navy","motif":"dragon"}"#))
    }

    func testAGuestbookNoteCarriesItsAuthorsBookplate() throws {
        let author = #""id":"7b0e6f0e-5a54-4c0b-9d4e-0f3a3d1c2b1a","username":"sam","display_name":"Sam","avatar_url":null"#
        func note(_ extra: String) throws -> GuestbookNote {
            let json = #"{"id":"0d9a4f8e-2a59-4d0a-8e0b-6a8f0c6d2b11","body":"Hi","created_at":"2026-12-17T00:00:00Z","author":{\#(author)\#(extra)}}"#
            return try JSONDecoder().decode(GuestbookNote.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try note(#","bookplate":{"frame":"seal","ink":"forest","motif":"worm"}"#).authorBookplate, Bookplate(frame: .seal, ink: .forest, motif: .worm, initials: ""))
        // None made, a column that isn't there yet, and one this app can't draw all read as none.
        XCTAssertNil(try note(#","bookplate":null"#).authorBookplate)
        XCTAssertNil(try note("").authorBookplate)
        XCTAssertNil(try note(#","bookplate":{"frame":"hexagon"}"#).authorBookplate)
        XCTAssertEqual(try note("").author?.username, "sam")
        let gone = try JSONDecoder().decode(GuestbookNote.self, from: Data(#"{"id":"0d9a4f8e-2a59-4d0a-8e0b-6a8f0c6d2b11","body":"Hi","created_at":"2026-12-17T00:00:00Z","author":null}"#.utf8))
        XCTAssertNil(gone.author)
        XCTAssertNil(gone.authorBookplate)
    }

    func testStoresOnlyThePartsThatAreSet() throws {
        XCTAssertEqual(try stored(plate()), #"{"frame":"round","initials":"CA","ink":"oxblood","motif":"book"}"#)
        XCTAssertEqual(try stored(plate(initials: "")), #"{"frame":"round","ink":"oxblood","motif":"book"}"#)
        XCTAssertEqual(try stored(plate(motif: nil, initials: "c a")), #"{"frame":"round","initials":"CA","ink":"oxblood"}"#)
        XCTAssertNil(try stored(plate(motif: nil, initials: "")))
        XCTAssertNil(try stored(nil))
    }

    func testSaysWhyABookplateCantBeSaved() {
        XCTAssertNil(BookplateRules.problem(nil))
        XCTAssertNil(BookplateRules.problem(plate()))
        XCTAssertEqual(BookplateRules.problem(plate(motif: nil, initials: "")), "Pick a drawing or type your initials.")
        XCTAssertEqual(BookplateRules.problem(plate(initials: "KKK")), "Pick different initials.")
    }

    func testShowsBothAtAReadableSizeAndTheDrawingAloneWhenSmall() {
        let big = BookplateRules.layout(plate(), size: 56)
        XCTAssertEqual(big.motif, MotifBox(x: 33, y: 20, size: 34, stroke: 2))
        XCTAssertEqual(big.initials, InitialsBox(y: 70, size: 17, spacing: 1.5))
        let small = BookplateRules.layout(plate(), size: 36)
        XCTAssertEqual(small.motif, MotifBox(x: 24, y: 24, size: 52, stroke: 2.4))
        XCTAssertNil(small.initials)
    }

    func testCentersADrawingAloneAndAMonogramAlone() {
        XCTAssertEqual(BookplateRules.layout(plate(initials: ""), size: 56), PlateLayout(motif: MotifBox(x: 27, y: 27, size: 46, stroke: 2), initials: nil))
        XCTAssertEqual(BookplateRules.layout(plate(frame: .plate, initials: ""), size: 56).motif, MotifBox(x: 25, y: 25, size: 50, stroke: 2))
        XCTAssertEqual(BookplateRules.layout(plate(motif: nil, initials: "C"), size: 24), PlateLayout(motif: nil, initials: InitialsBox(y: 51, size: 40, spacing: 0)))
        XCTAssertEqual(BookplateRules.layout(plate(motif: nil, initials: "MJW"), size: 56).initials, InitialsBox(y: 51, size: 24, spacing: 1))
    }

    func testGivesAPlatesSquareCornersMoreRoom() {
        let layout = BookplateRules.layout(plate(frame: .plate, initials: "MJW"), size: 112)
        XCTAssertEqual(layout.motif, MotifBox(x: 30, y: 15, size: 40, stroke: 2))
        XCTAssertEqual(layout.initials, InitialsBox(y: 72, size: 15, spacing: 1.5))
    }

    func testFramesItInInkOnPaperOrPaperOnASealsInk() {
        XCTAssertEqual(BookplateRules.contentTone(.round), .ink)
        XCTAssertEqual(BookplateRules.contentTone(.plate), .ink)
        XCTAssertEqual(BookplateRules.contentTone(.seal), .paper)
        XCTAssertEqual(BookplateRules.frame(.round, small: false).count, 3)
        XCTAssertEqual(BookplateRules.frame(.round, small: true).count, 2)
        XCTAssertEqual(BookplateRules.frame(.plate, small: false).count, 3)
        // 18 bumps and a middle, twice (paper behind ink), and a fine ring.
        XCTAssertEqual(BookplateRules.frame(.seal, small: false).count, 39)
        XCTAssertEqual(BookplateRules.frame(.seal, small: true).count, 38)
        XCTAssertEqual(BookplateRules.frame(.seal, small: true).first, BookplateRules.PlateShape.circle(cx: 92, cy: 50, r: 8, fill: .paper, stroke: nil, width: 0))
    }

    func testSaysWhatItShows() {
        XCTAssertEqual(BookplateRules.label(plate(), owner: "Sam"), "Sam's bookplate: open book, initials C A")
        XCTAssertEqual(BookplateRules.label(plate(initials: "")), "Bookplate: open book")
        XCTAssertEqual(BookplateRules.label(plate(motif: nil)), "Bookplate: initials C A")
    }

    func testNamesAndDrawsEveryMotif() {
        XCTAssertEqual(Bookplate.Motif.allCases.count, 30)
        XCTAssertEqual(Set(BookplateMotifs.paths.keys), Set(Bookplate.Motif.allCases.map(\.rawValue)))
        for motif in Bookplate.Motif.allCases {
            XCTAssertFalse(motif.label.isEmpty, motif.rawValue)
            let steps = BookplateRules.steps(motif.path)
            // Every letter in the path became a step: nothing was cut short by a command the app can't read.
            XCTAssertEqual(steps.count, motif.path.filter(\.isLetter).count, motif.rawValue)
            guard case .move = steps.first else { return XCTFail("\(motif.rawValue) should start with a move") }
            // The drawings sit inside their 24 by 24 box.
            let box = BookplateView.path(motif).boundingRect
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 24, height: 24).contains(box), "\(motif.rawValue) \(box)")
        }
    }

    func testReadsAPathIntoSteps() {
        XCTAssertEqual(BookplateRules.steps("M2 3L4 5C1 2 3 4 5 6Z"), [
            .move(CGPoint(x: 2, y: 3)),
            .line(CGPoint(x: 4, y: 5)),
            .curve(to: CGPoint(x: 5, y: 6), control1: CGPoint(x: 1, y: 2), control2: CGPoint(x: 3, y: 4)),
            .close,
        ])
        // Anything it can't read ends the drawing there instead of guessing.
        XCTAssertEqual(BookplateRules.steps("M2 3L4"), [.move(CGPoint(x: 2, y: 3))])
        XCTAssertEqual(BookplateRules.steps(""), [])
    }

    func testEveryInkIsReadableOnThePaper() {
        func luminance(_ hex: String) -> Double {
            let value = Int(hex.dropFirst(), radix: 16) ?? 0
            let parts = [value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF].map { Double($0) / 255 }
            let linear = parts.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for ink in Bookplate.Ink.allCases {
            XCTAssertGreaterThan((luminance(Bookplate.paperHex) + 0.05) / (luminance(ink.hex) + 0.05), 4.5, ink.rawValue)
        }
    }
}
