import XCTest
@testable import Aurora

private struct Item: BookcaseItem {
    let id = UUID()
    let status: String
    var rating: Int?
    var finishedOn: String?
    var updatedAt = "2026-01-01T00:00:00+00:00"
    var progressPercent: Double = 0
    let bookcaseTitle: String
    var bookcaseAuthors: [String] = []
    var bookcaseCoverURL: URL? { nil }
    let bookcaseBookId = UUID()
    var bookcaseIsComic = false
}

final class BookcaseTests: XCTestCase {
    /// Same cases as "books or comics" in src/domain/bookcase.test.ts.
    func testFiltersToBooksOrComics() {
        let items = [
            Item(status: "finished", bookcaseTitle: "Novel"),
            Item(status: "reading", bookcaseTitle: "Saga 1", bookcaseIsComic: true),
            Item(status: "finished", bookcaseTitle: "Maus", bookcaseIsComic: true),
            Item(status: "finished", bookcaseTitle: "Memoir"),
        ]
        XCTAssertEqual(Bookcase.filter(items, kind: .books).map(\.bookcaseTitle), ["Novel", "Memoir"])
        XCTAssertEqual(Bookcase.filter(items, kind: .comics).map(\.bookcaseTitle), ["Saga 1", "Maus"])
        XCTAssertEqual(Bookcase.filter(items, kind: nil).count, 4)
        XCTAssertEqual(Bookcase.filter(items, query: "saga", kind: .books).count, 0)
        XCTAssertEqual(Bookcase.filter(items, query: "saga", kind: .comics).map(\.bookcaseTitle), ["Saga 1"])
        XCTAssertTrue(Bookcase.offersKindFilter(items, kind: nil))
        XCTAssertFalse(Bookcase.offersKindFilter([items[0], items[3]], kind: nil))
        XCTAssertFalse(Bookcase.offersKindFilter([items[1]], kind: nil))
        XCTAssertTrue(Bookcase.offersKindFilter([items[0]], kind: .comics))
        XCTAssertEqual(Bookcase.countLabel(1, kind: .comics), "1 comic")
        XCTAssertEqual(Bookcase.countLabel(3, kind: .books), "3 books")
    }

    /// Same cases as "byRecentActivity" in src/domain/bookcase.test.ts.
    func testHomeLeadsWithTheBookYouWereLastIn() {
        struct R { let id: String; let updated: String; var active: String? = nil }
        func order(_ list: [R]) -> [String] { Bookcase.byRecentActivity(list, lastActive: \.active, updated: \.updated).map(\.id) }
        XCTAssertEqual(order([
            R(id: "logged", updated: "2026-12-10T10:00:00+00:00", active: "2026-12-10T10:00:00.5+00:00"),
            R(id: "opened", updated: "2026-12-01T10:00:00+00:00", active: "2026-12-12T08:00:00.123456+00:00"),
        ]), ["opened", "logged"])
        XCTAssertEqual(order([
            R(id: "imported", updated: "2026-12-12T00:00:00+00:00"),
            R(id: "older", updated: "2026-11-01T00:00:00+00:00"),
            R(id: "active", updated: "2026-01-01T00:00:00+00:00", active: "2026-02-01T00:00:00+00:00"),
        ]), ["active", "imported", "older"])
    }

    /// Same rule as rpc reorder_library: which book the Library showed first before a drag.
    @MainActor
    func testFirstInLibraryOrder() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        let updated = [a: "2026-12-01T00:00:00+00:00", b: "2026-12-03T00:00:00+00:00", c: "2026-12-02T00:00:00+00:00"]
        func first(_ order: [UUID: Int]) -> UUID? { ShelfModel.firstInLibraryOrder([a, b, c], order: order, updatedAt: { updated[$0]! }) }
        XCTAssertEqual(first([:]), b)
        XCTAssertEqual(first([a: 1, b: 2, c: 3]), a)
        XCTAssertEqual(first([a: 1, b: 2]), c)
    }

    func testTitleSortIgnoresArticles() {
        let items = [Item(status: "finished", bookcaseTitle: "The Wind"), Item(status: "finished", bookcaseTitle: "Anathem"), Item(status: "finished", bookcaseTitle: "A Memory")]
        XCTAssertEqual(Bookcase.sort(items, by: .title).map(\.bookcaseTitle), ["Anathem", "A Memory", "The Wind"])
    }

    func testRatingSortPutsUnratedLast() {
        let items = [Item(status: "finished", rating: nil, bookcaseTitle: "B"), Item(status: "finished", rating: 6, bookcaseTitle: "C"), Item(status: "finished", rating: 9, bookcaseTitle: "A")]
        XCTAssertEqual(Bookcase.sort(items, by: .rating).map(\.bookcaseTitle), ["A", "C", "B"])
    }

    func testSectionsGroupFinishedByYear() {
        let items = [
            Item(status: "reading", bookcaseTitle: "Now"),
            Item(status: "finished", finishedOn: "2025-03-01", bookcaseTitle: "Old"),
            Item(status: "finished", finishedOn: "2026-02-01", bookcaseTitle: "New"),
            Item(status: "finished", bookcaseTitle: "Undated"),
            Item(status: "want_to_read", bookcaseTitle: "Next"),
        ]
        XCTAssertEqual(Bookcase.sections(items, sort: .recent).map(\.title), ["Reading now", "Read in 2026", "Read in 2025", "Read, date unknown", "Want to read"])
        XCTAssertEqual(Bookcase.sections(items, sort: .title).map(\.title), ["Reading now", "Read", "Want to read"])
    }

    func testShelfNameValidation() {
        XCTAssertEqual(try Bookcase.validateShelfName("  Cozy   fantasy ", existing: []).get(), "Cozy fantasy")
        XCTAssertThrowsError(try Bookcase.validateShelfName("   ", existing: []).get())
        XCTAssertThrowsError(try Bookcase.validateShelfName("favorites", existing: ["Favorites"]).get())
        XCTAssertThrowsError(try Bookcase.validateShelfName(String(repeating: "x", count: 61), existing: []).get())
    }

    func testFilterMatchesEveryWordIgnoringCaseAndAccents() {
        let items = [
            Item(status: "finished", bookcaseTitle: "Jane Eyre", bookcaseAuthors: ["Charlotte Brontë"]),
            Item(status: "reading", bookcaseTitle: "The Way of Kings", bookcaseAuthors: ["Brandon Sanderson"]),
            Item(status: "want_to_read", bookcaseTitle: "Words of Radiance", bookcaseAuthors: ["Brandon Sanderson"]),
        ]
        XCTAssertEqual(Bookcase.filter(items, query: "bronte").map(\.bookcaseTitle), ["Jane Eyre"])
        XCTAssertEqual(Bookcase.filter(items, query: "sanderson KINGS").map(\.bookcaseTitle), ["The Way of Kings"])
        XCTAssertEqual(Bookcase.filter(items, query: "  ").count, 3)
        XCTAssertEqual(Bookcase.filter(items, query: "", status: "reading").map(\.bookcaseTitle), ["The Way of Kings"])
        XCTAssertEqual(Bookcase.filter(items, query: "sanderson", status: "want_to_read").map(\.bookcaseTitle), ["Words of Radiance"])
    }

    /// Mirrors the sectionDrop tests in src/domain/bookcase.test.ts.
    func testSectionDrop() {
        let today = "2026-12-13"
        func drop(_ id: String, _ status: String, _ on: String?) -> SectionDrop? {
            Bookcase.sectionDrop(id, status: status, finishedOn: on, today: today)
        }
        XCTAssertEqual(drop("want_to_read", "reading", nil), .status("want_to_read"))
        XCTAssertNil(drop("reading", "reading", nil))
        XCTAssertEqual(drop("finished-undated", "finished", "2026-03-01"), .undated)
        XCTAssertEqual(drop("finished-undated", "reading", nil), .undated)
        XCTAssertNil(drop("finished-undated", "finished", nil))
        XCTAssertNil(drop("finished-2026", "finished", "2026-03-01"))
        XCTAssertEqual(drop("finished-2024", "finished", "2026-03-01"), .pickDate("2024-03-01"))
        XCTAssertEqual(drop("finished-2025", "finished", "2024-02-29"), .pickDate("2025-02-28"))
        XCTAssertEqual(drop("finished-2023", "finished", nil), .pickDate("2023-12-31"))
        XCTAssertEqual(drop("finished-2026", "finished", nil), .pickDate(today))
        XCTAssertEqual(drop("finished-2026", "finished", "2025-12-25"), .pickDate(today))
        XCTAssertEqual(drop("finished-2026", "finished", "2025-06-01"), .pickDate("2026-06-01"))
        XCTAssertEqual(drop("finished", "reading", nil), .pickDate(today))
        XCTAssertFalse(Bookcase.sectionTakesDrops("series-dune"))
        XCTAssertFalse(Bookcase.sectionTakesDrops("standalone"))
        XCTAssertTrue(Bookcase.sectionTakesDrops("finished-2024"))
        XCTAssertNil(drop("series-dune", "finished", nil))
    }

    /// Mirrors the "custom order" tests in src/domain/bookcase.test.ts.
    func testLibraryOrder() {
        let new = Item(status: "reading", updatedAt: "2026-03-01", bookcaseTitle: "new")
        let x = Item(status: "reading", updatedAt: "2026-02-01", bookcaseTitle: "x")
        let y = Item(status: "reading", updatedAt: "2026-01-01", bookcaseTitle: "y")
        let order = [x.id: 2, y.id: 1]
        XCTAssertEqual(Bookcase.sections([y, x, new], sort: .custom, order: order)[0].entries.map(\.bookcaseTitle), ["new", "y", "x"])
        XCTAssertEqual(Bookcase.sections([y, x, new], sort: .recent, order: order)[0].entries.map(\.bookcaseTitle), ["new", "x", "y"])
        XCTAssertEqual(Bookcase.sections([y, x, new], sort: .custom)[0].entries.map(\.bookcaseTitle), ["new", "x", "y"])

        let old = Item(status: "finished", finishedOn: "2026-01-05", bookcaseTitle: "old")
        let late = Item(status: "finished", finishedOn: "2026-06-01", bookcaseTitle: "late")
        let pinned = Item(status: "finished", finishedOn: "2026-02-01", bookcaseTitle: "pinned")
        XCTAssertEqual(Bookcase.sections([old, late, pinned], sort: .custom, order: [pinned.id: 1])[0].entries.map(\.bookcaseTitle),
                       ["late", "old", "pinned"])
    }

    /// Mirrors the "stacks" tests in src/domain/bookcase.test.ts.
    func testDropIntent() {
        XCTAssertEqual(BookDropIntent.at(x: 0.5, y: 0.5, vertical: false, canStack: true), .stack)
        XCTAssertEqual(BookDropIntent.at(x: 0.3, y: 0.5, vertical: false, canStack: true), .before)
        XCTAssertEqual(BookDropIntent.at(x: 0.7, y: 0.5, vertical: false, canStack: true), .after)
        XCTAssertEqual(BookDropIntent.at(x: 0.55, y: 0.1, vertical: false, canStack: true), .after)
        XCTAssertEqual(BookDropIntent.at(x: 0.5, y: 0.5, vertical: false, canStack: false), .after)
        XCTAssertEqual(BookDropIntent.at(x: 0.9, y: 0.2, vertical: true, canStack: true), .before)
        XCTAssertEqual(BookDropIntent.at(x: 0.1, y: 0.5, vertical: true, canStack: true), .stack)
        XCTAssertEqual(BookDropIntent.at(x: 0.1, y: 0.8, vertical: true, canStack: true), .after)
    }

    func testStacks() {
        let a = Item(status: "want_to_read", bookcaseTitle: "a")
        let b = Item(status: "want_to_read", bookcaseTitle: "b")
        let c = Item(status: "want_to_read", bookcaseTitle: "c")
        let d = Item(status: "want_to_read", bookcaseTitle: "d")
        let s = UUID()
        func show(_ items: [Bookcase.SectionItem<Item>]) -> [String] {
            items.map { item in
                switch item {
                case .book(let e): return e.bookcaseTitle
                case .stack(_, let name, let entries): return "\(name):" + entries.map(\.bookcaseTitle).joined()
                }
            }
        }
        let want = Bookcase.Section(id: "want_to_read", title: "Want to read", entries: [a, b, c, d])
        let layout = Bookcase.libraryLayout([want], stackOf: [b.id: s, d.id: s], names: [s: "Cozy"])
        XCTAssertEqual(show(layout["want_to_read"]?.items ?? []), ["a", "Cozy:bd", "c"])
        XCTAssertEqual(layout["want_to_read"]?.elsewhere, [])
        let lone = Bookcase.libraryLayout([Bookcase.Section(id: "want_to_read", title: "Want to read", entries: [a, b])],
                                          stackOf: [a.id: s], names: [s: "Cozy"])
        XCTAssertEqual(lone["want_to_read"]?.items.count, 2)
        XCTAssertEqual(Bookcase.stackName([Item(status: "x", bookcaseTitle: "1", bookcaseAuthors: ["Ursula K. Le Guin"]),
                                           Item(status: "x", bookcaseTitle: "2", bookcaseAuthors: ["Ursula K. Le Guin"])]), "Ursula K. Le Guin")
        XCTAssertEqual(Bookcase.stackName([Item(status: "x", bookcaseTitle: "1", bookcaseAuthors: ["X"]),
                                           Item(status: "x", bookcaseTitle: "2", bookcaseAuthors: ["Y"])]), "Stack")
    }

    /// Same cases as "keeps a series read over several years in one stack" and the stack
    /// order and year tests in src/domain/bookcase.test.ts.
    func testStacksAcrossYears() {
        func read(_ title: String, _ day: String?) -> Item { Item(status: "finished", finishedOn: day, bookcaseTitle: title) }
        let three = read("Three (Dune, #3)", "2026-02-01")
        let solo = read("Solo", "2026-01-05")
        let two = read("Two (Dune, #2)", "2025-06-01")
        let other = read("Other", "2025-03-01")
        let one = read("One (Dune, #1)", "2024-09-01")
        let s = UUID()
        let stackOf = [three.id: s, two.id: s, one.id: s]
        let sections = Bookcase.sections([three, solo, two, other, one], sort: .custom)
        XCTAssertEqual(sections.map(\.id), ["finished-2026", "finished-2025", "finished-2024"])
        let layout = Bookcase.libraryLayout(sections, stackOf: stackOf, names: [s: "Dune"])
        func show(_ id: String) -> [String] {
            (layout[id]?.items ?? []).map { item in
                switch item {
                case .book(let e): return e.bookcaseTitle
                case .stack(_, let name, let entries): return "\(name):\(entries.count)"
                }
            }
        }
        // The tile holds every book, where the 2026 book stood; older years say where theirs are.
        XCTAssertEqual(show("finished-2026"), ["Dune:3", "Solo"])
        XCTAssertEqual(show("finished-2025"), ["Other"])
        XCTAssertEqual(show("finished-2024"), [])
        let away = Bookcase.StackElsewhere(ref: .own(s), name: "Dune", count: 1, home: "finished-2026")
        XCTAssertEqual(layout["finished-2025"]?.elsewhere, [away])
        XCTAssertEqual(layout["finished-2024"]?.elsewhere, [away])
        XCTAssertEqual(sections.map(\.entries.count), [2, 2, 1])
        XCTAssertEqual(Bookcase.elsewhereLabel(Bookcase.StackElsewhere(ref: .own(s), name: "Dune", count: 3, home: "finished-2026"), alone: false, homeTitle: "Read in 2026"),
                       "3 more in your “Dune” stack, under Read in 2026")
        XCTAssertEqual(Bookcase.elsewhereLabel(away, alone: true, homeTitle: "Read in 2026"), "1 book in your “Dune” stack, under Read in 2026")
        XCTAssertEqual(Bookcase.elsewhereLabel(away, alone: true, homeTitle: nil, kind: .comics), "1 comic in your “Dune” stack")

        // A series in reading order; your own order wins, and a book added since goes last.
        XCTAssertEqual(Bookcase.stackOrder([three, one, two]).map(\.id), [one.id, two.id, three.id])
        XCTAssertEqual(Bookcase.stackOrder([one, two, three], positions: [two.id: 1, three.id: 2]).map(\.id), [two.id, three.id, one.id])
        // No series: the order they were read in, undated first.
        let old = read("Old", nil)
        XCTAssertEqual(Bookcase.stackOrder([solo, old, other]).map(\.id), [old.id, other.id, solo.id])

        XCTAssertEqual(Bookcase.stackYears([one, three, old]), "2024–26")
        XCTAssertEqual(Bookcase.stackYears([read("a", "1999-05-01"), read("b", "2003-01-01")]), "1999–2003")
        XCTAssertNil(Bookcase.stackYears([three, solo]))
        XCTAssertNil(Bookcase.stackYears([Item(status: "want_to_read", bookcaseTitle: "x")]))
    }

    /// Mirrors the "folded sections" tests in src/domain/bookcase.test.ts.
    func testFoldedSections() {
        let keys = ["reading", "finished-2024", "series-dungeon crawler carl"]
        XCTAssertEqual(Bookcase.parseCollapsed(Bookcase.serializeCollapsed(keys)), keys)
        XCTAssertEqual(Bookcase.parseCollapsed(""), [])
        XCTAssertEqual(Bookcase.parseCollapsed("{not json"), [])
        XCTAssertEqual(Bookcase.parseCollapsed("{\"a\":1}"), [])
        XCTAssertEqual(Bookcase.parseCollapsed("[\"reading\", 3, \"\", \"reading\"]"), ["reading"])

        XCTAssertEqual(Bookcase.toggleCollapsed(["reading"], "finished-2023", collapsed: true), ["reading", "finished-2023"])
        XCTAssertEqual(Bookcase.toggleCollapsed(["reading", "finished-2023"], "reading", collapsed: false), ["finished-2023"])
        XCTAssertEqual(Bookcase.toggleCollapsed(["reading"], "reading", collapsed: true), ["reading"])

        let many = (0..<Bookcase.maxCollapsed).map { "finished-\(1900 + $0)" }
        let next = Bookcase.toggleCollapsed(many, "reading", collapsed: true)
        XCTAssertEqual(next.count, Bookcase.maxCollapsed)
        XCTAssertEqual(next.first, "finished-1901")
        XCTAssertEqual(next.last, "reading")

        XCTAssertTrue(Bookcase.sectionsFold(shelf: false, stack: false, searching: false))
        XCTAssertFalse(Bookcase.sectionsFold(shelf: true, stack: false, searching: false))
        XCTAssertFalse(Bookcase.sectionsFold(shelf: false, stack: true, searching: false))
        XCTAssertFalse(Bookcase.sectionsFold(shelf: false, stack: false, searching: true))
    }

    /// Mirrors "keeps each profile's folds apart" in src/domain/bookcase.test.ts.
    func testProfileFolds() {
        let ana = UUID(uuidString: "3F2A9C1B-0000-4000-8000-000000000001")!
        let ben = UUID(uuidString: "7d4e1a2b-0000-4000-8000-000000000002")!
        XCTAssertEqual(Bookcase.profileFoldPrefix(ana), "3f2a9c1b:")
        let a = Bookcase.profileFoldPrefix(ana), b = Bookcase.profileFoldPrefix(ben)
        let keys = ["\(a)want_to_read", "\(b)reading", "reading", "\(a)finished-2024", a]
        XCTAssertEqual(Bookcase.profileFolds(keys, ownerId: ana), ["want_to_read", "finished-2024"])
        XCTAssertEqual(Bookcase.profileFolds(keys, ownerId: ben), ["reading"])
        XCTAssertEqual(Bookcase.profileFolds(Bookcase.parseCollapsed(Bookcase.serializeCollapsed(keys)), ownerId: ana), ["want_to_read", "finished-2024"])
    }

    /// The same numbers as stackFan in src/domain/bookcase.ts: the front cover stands untilted,
    /// the ones behind lean on their bottom-right corner without dipping below the shelf or
    /// reaching past the tile.
    func testStackFanKeepsCoversOnTheShelf() {
        let front = Bookcase.stackFan(back: 0)
        XCTAssertEqual(Double(Bookcase.stackOutline.height), front.scale, accuracy: 0.0001)
        XCTAssertEqual(front.scale, 0.84, accuracy: 0.0001)
        XCTAssertEqual(front.shift, 0)
        XCTAssertEqual(front.tilt, 0)
        for back in 1 ... 2 {
            let fan = Bookcase.stackFan(back: back)
            let t = fan.tilt * .pi / 180
            let pivot = fan.shift + fan.scale
            XCTAssertGreaterThanOrEqual(pivot - fan.scale * cos(t), 0)
            XCTAssertLessThanOrEqual(pivot + 1.5 * fan.scale * sin(t), 1.005)
            XCTAssertLessThan(fan.scale, Bookcase.stackFan(back: back - 1).scale)
        }
    }
}
