import XCTest
@testable import Aurora

/// Settings → About → Acknowledgements reads Resources/Acknowledgements.json (written by
/// `npm run notices`). The app must ship it, with each library's license notice in full.
final class AcknowledgementsTests: XCTestCase {
    func testEveryLibraryShipsWithItsLicenseNotice() throws {
        let notices = try XCTUnwrap(Acknowledgements.bundled())
        XCTAssertTrue(notices.libraries.contains { $0.name == "ZIPFoundation" })
        XCTAssertTrue(notices.libraries.contains { $0.name == "supabase-swift" })
        for entry in notices.libraries + notices.fonts {
            XCTAssertGreaterThan(entry.text.count, 500, entry.name)
            XCTAssertEqual(URL(string: entry.url)?.scheme, "https", entry.name)
        }
        XCTAssertEqual(notices.fonts.map(\.name), ["Anton", "Bebas Neue", "Cinzel", "Exo 2", "Fredoka", "Libre Baskerville", "Oswald", "OpenDyslexic", "Lucide (bookplate drawings)", "Open English WordNet 2026 (word definitions, shortened)"])
    }

    func testUnrarKeepsTheParagraphItsLicenseAsksFor() throws {
        let notices = try XCTUnwrap(Acknowledgements.bundled())
        let unrar = try XCTUnwrap(notices.libraries.first { $0.name.hasPrefix("Unrar.swift") })
        XCTAssertTrue(unrar.text.contains("UnRAR source code may be used in any software to handle"))
    }
}
