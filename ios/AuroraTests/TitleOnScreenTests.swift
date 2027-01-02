import XCTest
@testable import Aurora

/// Which book a player screenshot names. The screens are what Vision read on a Mac (2027-01-01)
/// from Audible's folded player with real covers in it, misreadings and all.
final class TitleOnScreenTests: XCTestCase {
    /// Audible's folded player around what was read off the cover.
    private func screen(_ cover: String) -> String {
        "7:55\n\(cover)\nChapter 2\n+ Ask a Question\t• Play recap\tClips & notes\n31:44\t8h 25m left\t- 01:06\n30\t30\n1.0×\nSpeed\tCar Mode\tTimer\t+ Clip"
    }

    private func names(_ title: String, _ author: String, series: String? = nil, _ cover: String) -> Bool {
        TitleOnScreen.names(title: title, authors: [author], series: series, in: screen(cover))
    }

    func testATitleReadOffTheCoverNamesItsBook() {
        XCTAssertTrue(names("Stoner", "John Williams", "75\nthat it takes your breath awayẠạẠ\nSTONER\t2o0o\nJOHN WILLIAMS"))
        XCTAssertTrue(names("Golden Son", "Pierce Brown", "GOLDEN SON\tBROWN\tPIERCE\t75"))
        XCTAssertTrue(names("The Stranger", "Albert Camus", "75\nThe Stranger\nALBERT CAMUS"))
    }

    func testATitleOverSeveralLinesWithTheStatusBarBetween() {
        XCTAssertTrue(names("A Man Called Ove", "Fredrik Backman", "FREDRIK BACKMAN\t7:55\nA MAN\t75\nCALLED\nOVE"))
        XCTAssertTrue(names("Lola and the Boy Next Door", "Stephanie Perkins", "75\nLola\nand the\nBoy Next Door\nStephanie Perkins"))
    }

    func testATitleReadAsOneWord() {
        XCTAssertTrue(names("A Darker Shade of Magic", "V. E. Schwab", "75\nADARKERSHADEOFMAGIC"))
    }

    func testAMisreadTitleCountsOnlyBesideItsAuthor() {
        XCTAssertTrue(names("Fangirl", "Rainbow Rowell", "Hey, Carn\t75\nMaNGIRL\nRAINBOW ROWELL"))
        XCTAssertFalse(names("Fangirl", "Rainbow Rowell", "Hey, Carn\t75\nMaNGIRL"))
        XCTAssertTrue(names("We Were Liars", "E. Lockhart", "A NEW YORK TIMES BESTSELLER\ne. lockhart\nwe\nwere\nHars"))
        XCTAssertTrue(names("Dark Matter", "Blake Crouch", "751\nDARK\nMATT\tTER\nIAITEI\nBLAKE CROUCH"))
        XCTAssertTrue(names("A Natural History of Dragons", "Marie Brennan", "A NATURAL HISTORY\n*DRAGONS\t75\nA MEMOIR BY LADY TRENT\nMARIE\nBRENNAN"))
    }

    func testTheAuthorAloneIsNotEnough() {
        XCTAssertFalse(names("Every Heart a Doorway", "Seanan McGuire", "75\nEART\nDOORVAY\nSEANAN\nMCGUIRE"))
        XCTAssertFalse(names("Morning Star", "Pierce Brown", "GOLDEN SON\tBROWN\tPIERCE\t75"))
    }

    /// The player's own buttons say "Speed" and "Timer", and a short title is an everyday word.
    func testAShortTitleNeedsItsAuthor() {
        XCTAssertFalse(names("Speed", "William Burroughs", "75\nSTONER\nJOHN WILLIAMS"))
        XCTAssertFalse(names("It", "Stephen King", "75\nthat it takes your breath away"))
        XCTAssertTrue(names("It", "Stephen King", "75\nIT\nSTEPHEN\nKING"))
    }

    func testAWordInsideAnotherIsNotTheTitle() {
        XCTAssertFalse(names("The Stand", "Stephen King", "75\nTHE STANDARD BOOK\nSTEPHEN KING"))
    }

    /// "Book II of the Red Rising Trilogy" is on Golden Son's cover.
    func testASeriesLineIsNotTheFirstBook() {
        XCTAssertFalse(names("Red Rising", "Pierce Brown", "BOOK II OF THE\nRED RISING TRILOGY\nGOLDEN SON\nPIERCE\nBROWN"))
        XCTAssertFalse(names("Red Rising", "Pierce Brown", "A RED RISING NOVEL\nDARK AGE\nPIERCE BROWN"))
        XCTAssertFalse(names("The Martian", "Andy Weir", "AUTHOR OF\nTHE MARTIAN\nPROJECT HAIL MARY\nANDY WEIR"))
    }

    /// Every cover of Dungeon Crawler Carl says so, whichever book of the series it is.
    func testABookNamedLikeItsSeriesIsNotNamedByItsCover() {
        let bride = "WRITTEN BY\nMATT DINNIMAN\nBEDLAM BPA\tWHE EYE OF THE\tDUNGEON CRAWLER CARL\tONLY FROM"
        XCTAssertFalse(names("Dungeon Crawler Carl", "Matt Dinniman", series: "Book 1 · Dungeon Crawler Carl", bride))
        XCTAssertTrue(names("The Eye of the Bedlam Bride", "Matt Dinniman", series: "Book 6 · Dungeon Crawler Carl",
                            "WRITTEN BY\tMATT DINNIMAN\tThe Eye of the\nNARRATED BY\nJEFF HAYS\tWITH\tBedlam Bride\tV"))
    }

    func testTheSubtitleNeedNotBeRead() {
        XCTAssertTrue(names("Sapiens: A Brief History of Humankind", "Yuval Noah Harari", "75\nSapiens\nYuval Noah\nHarari"))
    }

    func testATitleOfNumbers() {
        XCTAssertTrue(names("11/22/63", "Stephen King", "75\nSTEPHEN\nKING\n11/22/63"))
    }
}
