import XCTest
@testable import Aurora

/// Mirrors src/domain/profile-space.test.ts.
final class ProfileSpaceTests: XCTestCase {
    private func decode(_ json: String) throws -> ProfileSpace {
        try JSONDecoder().decode(ProfileSpace.self, from: Data(json.utf8))
    }

    func testReadsWhatProfileSpaceReturns() throws {
        let s = try decode(#"""
        {"status":{"text":"Ch. 32","set_at":"2026-12-14T10:00:00+00:00","pinned":false},
         "theme":{"backdrop":"rain","accent":"sage","font":"mono"},
         "shows_books":true,
         "top_books":[{"id":"6f1f2a3b-0000-4000-8000-000000000001","title":"Piranesi","authors":["Susanna Clarke"],"cover_url":null},{"nope":true}],
         "theme_book":{"id":"6f1f2a3b-0000-4000-8000-000000000002","title":"Dune","authors":[],"cover_url":"x","note":""}}
        """#)
        XCTAssertEqual(s.status?.text, "Ch. 32")
        XCTAssertEqual(s.theme, PageTheme(backdrop: .rain, accent: .sage, font: .mono))
        XCTAssertEqual(s.topBooks.map(\.title), ["Piranesi"])
        XCTAssertTrue(s.showsBooks)
        XCTAssertEqual(s.themeBook?.book.title, "Dune")
        XCTAssertNil(s.themeBook?.note)
    }

    func testFallsBackToThePlainTheme() throws {
        let s = try decode(#"{"theme":{"backdrop":"neon","accent":"rose"},"top_books":[]}"#)
        XCTAssertEqual(s.theme, PageTheme(backdrop: .glow, accent: .rose, font: .serif))
        XCTAssertNil(s.status)
        XCTAssertFalse(s.showsBooks)
    }

    func testNamesWhatYourAppIsWearing() {
        // Same cases as themeName in src/domain/app-theme.test.ts.
        XCTAssertEqual(AppLook(theme: "night").name(with: nil), "Night")
        XCTAssertEqual(AppLook(theme: "system").name(with: PageTheme(backdrop: .library, accent: .amber, font: .serif)), "Match device, Old library")
        XCTAssertEqual(AppLook(theme: "paper").name(with: PageTheme(backdrop: .library, accent: .sky, font: .serif)), "Paper, Your own")
        // A value a newer app saved reads as the default instead of nothing.
        XCTAssertEqual(AppLook(theme: "neon", backdropStyle: "disco").mode.label, "Night")
        XCTAssertEqual(AppLook(theme: "neon", backdropStyle: "disco").glow.label, "Full")
    }

    /// Settings saves all its settings at once, so it has to take the look Customize just saved.
    func testSettingsTakesTheLookPickedOnYourProfile() {
        var settings = AccountSettings.defaults
        settings.iconSize = "large"
        settings.look = AppLook(theme: "paper", backdropStyle: "calm", backdropIntensity: 60)
        XCTAssertEqual(settings.theme, "paper")
        XCTAssertEqual(settings.backdropStyle, "calm")
        XCTAssertEqual(settings.backdropIntensity, 60)
        XCTAssertEqual(settings.iconSize, "large")
        XCTAssertEqual(settings.look, AppLook(theme: "paper", backdropStyle: "calm", backdropIntensity: 60))
    }

    func testPicksTheBooksABookCoverBackdropGlowsWith() throws {
        let books = #"[{"id":"00000000-0000-0000-0000-00000000000a","title":"Piranesi","authors":[],"cover_url":null},{"id":"00000000-0000-0000-0000-00000000000b","title":"Dune","authors":[],"cover_url":null}]"#
        let plain = try decode(#"{"theme":{"backdrop":"cover"},"shows_books":true,"top_books":\#(books)}"#)
        XCTAssertEqual(plain.theme.backdrop, .cover)
        XCTAssertEqual(ProfileSpaceRules.backdropBooks(plain).map(\.title), ["Piranesi", "Dune"])
        let withThemeBook = try decode(#"{"theme":{"backdrop":"cover"},"shows_books":true,"top_books":\#(books),"theme_book":{"id":"00000000-0000-0000-0000-00000000000b","title":"Dune","authors":[],"cover_url":null}}"#)
        XCTAssertEqual(ProfileSpaceRules.backdropBooks(withThemeBook).map(\.title), ["Dune", "Piranesi"])
        let rain = try decode(#"{"theme":{"backdrop":"rain"},"shows_books":true,"top_books":\#(books)}"#)
        XCTAssertTrue(ProfileSpaceRules.backdropBooks(rain).isEmpty)
        let hidden = try decode(#"{"theme":{"backdrop":"cover"},"top_books":[]}"#)
        XCTAssertTrue(ProfileSpaceRules.backdropBooks(hidden).isEmpty)
    }

    func testTidiesAStatusLine() {
        XCTAssertEqual(ProfileSpaceRules.cleanLine("  Reading   in \n the bath  ", max: 80), "Reading in the bath")
        XCTAssertEqual(ProfileSpaceRules.cleanLine(String(repeating: "x", count: 100), max: 80).count, 80)
    }

    func testSaysHowOldAStatusIs() {
        let now = Timestamp.date("2026-12-15T12:00:00+00:00")!
        XCTAssertEqual(ProfileSpaceRules.statusAge(setAt: "2026-12-15T09:00:00+00:00", pinned: false, now: now), "Set today")
        XCTAssertEqual(ProfileSpaceRules.statusAge(setAt: "2026-12-14T09:00:00+00:00", pinned: false, now: now), "Set yesterday")
        XCTAssertEqual(ProfileSpaceRules.statusAge(setAt: "2026-12-11T09:00:00+00:00", pinned: false, now: now), "Set 4 days ago")
        XCTAssertEqual(ProfileSpaceRules.statusAge(setAt: "2026-12-01T09:00:00+00:00", pinned: true, now: now), "Pinned")
    }

    func testTimesGuestbookNotes() {
        let now = Timestamp.date("2026-12-15T12:00:00+00:00")!
        XCTAssertEqual(ProfileSpaceRules.noteTime("2026-12-15T11:59:40+00:00", now: now), "Just now")
        XCTAssertEqual(ProfileSpaceRules.noteTime("2026-12-15T11:40:00+00:00", now: now), "20 min ago")
        XCTAssertEqual(ProfileSpaceRules.noteTime("2026-12-15T07:00:00+00:00", now: now), "5 h ago")
    }

    func testExplainsARefusedNote() {
        XCTAssertTrue(ProfileSpaceRules.guestbookError("guestbook_rate_limit").contains("tomorrow"))
        XCTAssertTrue(ProfileSpaceRules.guestbookError("new row violates row-level security policy").contains("Only friends"))
    }

    func testMovesABookWithinTheTopEight() {
        XCTAssertEqual(["a", "b", "c"].moving(from: 2, to: 0), ["c", "a", "b"])
        XCTAssertEqual(["a", "b"].moving(from: 0, to: 5), ["a", "b"])
    }

    func testGuestbookNotificationsReadAndLink() throws {
        let json = #"{"id":"6f1f2a3b-0000-4000-8000-000000000003","kind":"guestbook","club_id":null,"data":{"actor_name":"Sam","snippet":"Read Piranesi!","profile_username":"connor","count":1,"actor_ids":["s"]},"created_at":"2026-12-15T12:00:00+00:00","updated_at":"2026-12-15T12:00:00+00:00","read_at":null}"#
        let n = try JSONDecoder().decode(AppNotification.self, from: Data(json.utf8))
        XCTAssertEqual(n.text().title, "Sam signed your guestbook")
        XCTAssertEqual(n.text().body, "Read Piranesi!")
        XCTAssertEqual(n.destination, .person("connor"))
    }

    // MARK: - Your own covers in the page editor

    /// One of your copies, as the shelf query returns it; `own` is the cover you chose for it.
    private func copy(_ id: UUID, title: String, cover: String?, own: String?) throws -> ShelfEntry {
        var row: [String: Any] = [
            "id": UUID().uuidString, "book_id": id.uuidString, "status": "finished", "progress_percent": 100,
            "review_has_spoilers": false, "moods": [String](), "spoiler_shield": true, "updated_at": "2026-12-01T00:00:00Z",
        ]
        var book: [String: Any] = ["id": id.uuidString, "title": title, "authors": ["Douglas Adams"]]
        if let cover { book["cover_url"] = cover }
        if let own { row["cover_url"] = own }
        row["book"] = book
        return try JSONDecoder().decode(ShelfEntry.self, from: JSONSerialization.data(withJSONObject: row))
    }

    func testYourCopyOfABookWearsTheCoverYouChose() throws {
        let id = UUID()
        let chosen = SpaceBook(try copy(id, title: "The Hitchhiker's Guide to the Galaxy", cover: "standard", own: "illustrated"))
        XCTAssertEqual(chosen, SpaceBook(id: id, title: "The Hitchhiker's Guide to the Galaxy", authors: ["Douglas Adams"], coverUrl: "illustrated"))
        // No pick of your own: the book's cover.
        XCTAssertEqual(SpaceBook(try copy(id, title: "Dune", cover: "standard", own: nil)).coverUrl, "standard")
        XCTAssertNil(SpaceBook(try copy(id, title: "Dune", cover: nil, own: nil)).coverUrl)
    }

    /// The page's rows name the shared book (the standard cover). The editor must show what
    /// your page shows: the cover of your own copy.
    func testThePageEditorShowsYourOwnCovers() throws {
        let guide = UUID(), dune = UUID(), gone = UUID(), plain = UUID()
        func shared(_ id: UUID, _ title: String) -> SpaceBook {
            SpaceBook(id: id, title: title, authors: ["Douglas Adams"], coverUrl: "standard")
        }
        var settings = MyPageSettings()
        settings.themeBook = shared(guide, "Guide")
        settings.topBooks = [shared(dune, "Dune"), shared(gone, "Gone"), shared(guide, "Guide"), shared(plain, "Plain")]
        let library = try [
            copy(guide, title: "Guide", cover: "standard", own: "illustrated"),
            copy(dune, title: "Dune", cover: "standard", own: "film tie-in"),
            copy(plain, title: "Plain", cover: "standard", own: nil),
        ].map { SpaceBook($0) }

        settings.showCovers(of: library)

        XCTAssertEqual(settings.themeBook?.coverUrl, "illustrated")
        // In your order, and a book that left your library keeps the standard cover.
        XCTAssertEqual(settings.topBooks.map(\.id), [dune, gone, guide, plain])
        XCTAssertEqual(settings.topBooks.map(\.coverUrl), ["film tie-in", "standard", "illustrated", "standard"])

        // The same on the copy the editor compares with, so covers alone are no unsaved change.
        var original = MyPageSettings()
        original.themeBook = shared(guide, "Guide")
        original.topBooks = [shared(dune, "Dune"), shared(gone, "Gone"), shared(guide, "Guide"), shared(plain, "Plain")]
        original.showCovers(of: library)
        XCTAssertEqual(settings, original)

        // Nothing loaded (the library failed to load): the page's own rows stand.
        var untouched = MyPageSettings()
        untouched.themeBook = shared(guide, "Guide")
        untouched.showCovers(of: [])
        XCTAssertEqual(untouched.themeBook?.coverUrl, "standard")
    }
}
