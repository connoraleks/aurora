#if DEBUG
import Foundation
import UIKit

/// The fictional reader, friends, books and club behind the showcase harness. All names,
/// titles and numbers are made up; covers are left empty so the app draws its typographic
/// placeholders (`-showcaseCovers` paints made-up ones, for the backdrop's cover glows).
enum ShowcaseFixtures {
    static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }
    static func s(_ u: UUID) -> String { u.uuidString.lowercased() }

    // People
    static let me = id(1)
    static let priya = id(2), leo = id(3), ana = id(4)
    /// Has asked to be Sam's friend: the request in Friends' "For you" card.
    static let dana = id(5)
    static let people: [(UUID, String, String)] = [
        (me, "samlee", "Sam Lee"), (priya, "priyashah", "Priya Shah"),
        (leo, "leomartins", "Leo Martins"), (ana, "anareyes", "Ana Reyes"),
        (dana, "danawhit", "Dana Whitfield"),
    ]

    // Books
    static let lantern = id(101), orchard = id(102), rivers = id(103), pines = id(104), salt = id(105), ember = id(106)
    /// Not in Sam's library: the book page's "add it" state.
    static let tide = id(107)
    /// `-showcaseHome longtitle` gives the book you're reading a long title, for Home's layout.
    static let lanternTitle = Showcase.homeState.contains("longtitle")
        ? "The Lighthouse Keeper's Midnight Masquerade" : "The Lantern Keeper"
    static let books: [(UUID, String, String)] = [
        (lantern, lanternTitle, "Mara Ellison"), (orchard, "The Glass Orchard", "Theo Vance"),
        (rivers, "A Map of Quiet Rivers", "Ines Calder"), (pines, "Hollow Pines", "R. J. Okafor"),
        (salt, "Salt and Starlight", "June Hartley"), (ember, "Ember Season", "Cal Whitmore"),
        (tide, "The Tidewater Almanac", "Noor Haddad"),
    ]

    // The club library's free books, all long out of copyright.
    static let frankenstein = id(121), pride = id(123), dracula = id(124)
    static let freeBooks: [(id: UUID, title: String, author: String, year: Int, ebook: String?, audiobook: String?)] = [
        (frankenstein, "Frankenstein", "Mary Shelley", 1818, "mary-shelley/frankenstein", "frankenstein-or-the-modern-prometheus-1818"),
        (id(122), "The Time Machine", "H. G. Wells", 1895, "h-g-wells/the-time-machine", "the-time-machine-by-h-g-wells"),
        (pride, "Pride and Prejudice", "Jane Austen", 1813, "jane-austen/pride-and-prejudice", "pride-and-prejudice-by-jane-austen"),
        (dracula, "Dracula", "Bram Stoker", 1897, "bram-stoker/dracula", nil),
        (id(125), "The Wind in the Willows", "Kenneth Grahame", 1908, nil, "the-wind-in-the-willows-by-kenneth-grahame"),
    ]

    // Sam's shelf entries
    static let eLantern = id(201), eOrchard = id(202), eRivers = id(203), ePines = id(204), eSalt = id(205), eEmber = id(206)

    // Club
    static let club = id(301)
    static let cbLantern = id(401), cbRivers = id(402), cbPines = id(403)
    static let meeting = id(501)
    static let round = id(551)

    // MARK: Time

    /// The club's next meeting: 7 pm, five days out.
    static var meetingDate: Date {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date().addingTimeInterval(5 * 86_400))
        c.hour = 19
        return Calendar.current.date(from: c)!
    }

    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
    static func ago(minutes: Double) -> String { iso(Date().addingTimeInterval(-minutes * 60)) }
    static func ahead(days: Double) -> String { iso(Date().addingTimeInterval(days * 86_400)) }
    static func day(_ offset: Int) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: Date())!)
    }

    // MARK: Building blocks

    static func person(_ u: UUID) -> [String: Any] {
        let p = people.first { $0.0 == u }!
        let photo: Any = u == me && Showcase.avatar ? samPhoto : NSNull()
        return ["id": s(p.0), "username": p.1, "display_name": p.2, "avatar_url": photo]
    }

    /// `-showcaseAvatar`: a made-up "photo" for Sam (a sunset over hills), as a data: URL so
    /// it loads with no network.
    static let samPhoto: String = {
        let side: CGFloat = 256
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(red: 0.98, green: 0.72, blue: 0.45, alpha: 1).cgColor,
                          UIColor(red: 0.85, green: 0.38, blue: 0.42, alpha: 1).cgColor,
                          UIColor(red: 0.35, green: 0.25, blue: 0.50, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: side), options: [])
            UIColor(red: 1, green: 0.93, blue: 0.70, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: side * 0.32, y: side * 0.30, width: side * 0.36, height: side * 0.36))
            UIColor(red: 0.20, green: 0.17, blue: 0.30, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: -side * 0.3, y: side * 0.58, width: side * 1.1, height: side * 0.8))
            UIColor(red: 0.28, green: 0.22, blue: 0.38, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: side * 0.35, y: side * 0.66, width: side * 1.0, height: side * 0.7))
        }
        return "data:image/jpeg;base64," + (image.jpegData(compressionQuality: 0.85)?.base64EncodedString() ?? "")
    }()

    /// `-showcaseCovers`: a made-up cover for each book (a two-colour gradient, a sun and the
    /// title), served by ShowcaseRouter at /showcase-covers/<book id>.jpg. Each book has its own
    /// colours, so the backdrop's cover glow and shelf glow show which books they come from.
    static let coverArt: [String: Data] = {
        let palettes: [UUID: (UIColor, UIColor)] = [
            lantern: (UIColor(red: 0.96, green: 0.62, blue: 0.20, alpha: 1), UIColor(red: 0.45, green: 0.12, blue: 0.10, alpha: 1)),
            orchard: (UIColor(red: 0.30, green: 0.80, blue: 0.62, alpha: 1), UIColor(red: 0.05, green: 0.28, blue: 0.30, alpha: 1)),
            rivers: (UIColor(red: 0.40, green: 0.62, blue: 0.98, alpha: 1), UIColor(red: 0.10, green: 0.14, blue: 0.42, alpha: 1)),
            pines: (UIColor(red: 0.55, green: 0.75, blue: 0.35, alpha: 1), UIColor(red: 0.10, green: 0.22, blue: 0.12, alpha: 1)),
            salt: (UIColor(red: 0.85, green: 0.50, blue: 0.95, alpha: 1), UIColor(red: 0.25, green: 0.10, blue: 0.40, alpha: 1)),
            ember: (UIColor(red: 0.98, green: 0.35, blue: 0.30, alpha: 1), UIColor(red: 0.35, green: 0.05, blue: 0.12, alpha: 1)),
            tide: (UIColor(red: 0.35, green: 0.85, blue: 0.90, alpha: 1), UIColor(red: 0.05, green: 0.25, blue: 0.40, alpha: 1)),
        ]
        var art: [String: Data] = [:]
        // The extra finished books take a hue each.
        let extras = (0 ..< Showcase.extraBooks).map { i -> (UUID, String, (UIColor, UIColor)) in
            let hue = (CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1)
            return (id(10_000 + i), extraTitle(i), (UIColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1), UIColor(hue: hue, saturation: 0.8, brightness: 0.3, alpha: 1)))
        }
        let known = books.map { b -> (UUID, String, (UIColor, UIColor)) in (b.0, b.1, palettes[b.0] ?? (.gray, .darkGray)) }
        let ines = inesBooks.enumerated().map { i, b -> (UUID, String, (UIColor, UIColor)) in
            let hue = (0.08 + CGFloat(i) * 0.137).truncatingRemainder(dividingBy: 1)
            return (inesBookId(i), b.title, (UIColor(hue: hue, saturation: 0.6, brightness: 0.88, alpha: 1), UIColor(hue: hue, saturation: 0.85, brightness: 0.28, alpha: 1)))
        }
        for (u, title, colors) in known + extras + ines {
            let (top, bottom) = colors
            let size = CGSize(width: 300, height: 450)
            let image = UIGraphicsImageRenderer(size: size).image { ctx in
                let cg = ctx.cgContext
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
                UIColor(white: 1, alpha: 0.55).setFill()
                cg.fillEllipse(in: CGRect(x: 90, y: 230, width: 120, height: 120))
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                (title as NSString).draw(
                    in: CGRect(x: 24, y: 40, width: size.width - 48, height: 160),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: UIColor.white, .paragraphStyle: style]
                )
            }
            art[s(u)] = image.jpegData(compressionQuality: 0.8)
        }
        // An author's photo: a drawn head and shoulders.
        art["author"] = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240)).image { ctx in
            UIColor(red: 0.36, green: 0.50, blue: 0.56, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 240))
            UIColor(red: 0.93, green: 0.86, blue: 0.76, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 78, y: 50, width: 84, height: 96))
            ctx.cgContext.fillEllipse(in: CGRect(x: 30, y: 160, width: 180, height: 160))
        }.jpegData(compressionQuality: 0.8)
        return art
    }()

    /// The same book as the app keeps a theme book or a Top 8 pick.
    static func spaceBook(_ u: UUID) -> SpaceBook {
        let b = book(u)
        return SpaceBook(id: u, title: b["title"] as? String ?? "", authors: b["authors"] as? [String] ?? [], coverUrl: b["cover_url"] as? String)
    }

    static func book(_ u: UUID) -> [String: Any] {
        let b = (books + freeBooks.map { ($0.id, $0.title, $0.author) }).first { $0.0 == u }!
        return [
            "id": s(b.0), "title": b.1, "authors": [b.2], "cover_url": Showcase.covers ? "https://showcase.invalid/showcase-covers/\(s(u)).jpg" as Any : NSNull(), "isbn13": NSNull(),
            "subtitle": NSNull(), "series_name": NSNull(), "series_position": NSNull(), "series_count": NSNull(),
            "hardcover_series_id": NSNull(),
        ]
    }

    /// What club_showing() and a shared invite answer.
    static func showing(_ stage: String, _ books: [UUID]) -> [String: Any] {
        [
            "stage": stage, "title": stage == "up_next" ? NSNull() : "February pick" as Any, "total": books.count, "can_share": clubAdmin,
            "books": zip(books, [("fantasy", 312), ("mystery", 288), ("historical-fiction", 405)]).map { b, facts in
                book(b).merging(["subjects": [facts.0], "page_count": facts.1, "comic_kind": NSNull()]) { $1 }
            },
        ]
    }

    static func entry(_ e: UUID, user: UUID = me, book b: UUID, status: String, format: String?, percent: Double,
                      pages: Int? = nil, seconds: Int? = nil, rating: Int? = nil, finished: String? = nil,
                      started: String? = nil, review: String? = nil, moods: [String] = [], updated: Double) -> [String: Any] {
        [
            "id": s(e), "user_id": s(user), "book_id": s(b), "status": status, "format": format ?? NSNull(),
            "progress_percent": percent, "total_pages": pages ?? NSNull(), "total_seconds": seconds ?? NSNull(),
            "rating": rating ?? NSNull(), "review": review ?? NSNull(), "review_has_spoilers": false, "moods": moods,
            "pace": NSNull(), "finished_on": finished ?? NSNull(), "spoiler_shield": true,
            "updated_at": ago(minutes: updated), "cover_url": NSNull(), "own_series_name": NSNull(),
            "own_series_position": NSNull(), "book": book(b), "started_on": started ?? NSNull(), "stack_id": NSNull(),
            // For the book page's reviews: only rows with a rating or review count as reviewed.
            "reviewed_at": rating != nil || review != nil ? ago(minutes: updated) : NSNull(), "profile": person(user),
            // Said outright: a filter on a field a row lacks matches it, so every book would count as private.
            "private": false,
        ]
    }

    static func extraTitle(_ i: Int) -> String { "Shelf Book \(i + 1)" }

    /// The made-up series the last author's extra books are in, with `-showcaseCovers`.
    static let extraSeries = "Harbor Lights"

    /// `-showcaseBooks <n>`: more finished books, spread over the last years, for timing a big
    /// Library. With `-showcaseCovers` they have covers and a series too, for a profile whose
    /// favorites and banner are full.
    static func extraEntries(_ count: Int) -> [[String: Any]] {
        let authors = ["Mara Lindqvist", "Tobias Reed", "Ines Okafor", "Hal Brannigan", "Suri Venkat", "Odile Marchetti"]
        return (0 ..< count).map { i -> [String: Any] in
            let bookId = s(id(10_000 + i)), daysAgo = 40 + i * 6
            let place = Showcase.covers && i % authors.count == 5 ? i / authors.count + 1 : nil
            let book: [String: Any] = [
                "id": bookId, "title": extraTitle(i), "authors": [authors[i % authors.count]],
                "cover_url": Showcase.covers ? "https://showcase.invalid/showcase-covers/\(bookId).jpg" as Any : NSNull(),
                "isbn13": NSNull(), "subtitle": NSNull(), "series_name": place == nil ? NSNull() as Any : extraSeries as Any,
                "series_position": place == nil ? NSNull() as Any : Double(place!) as Any,
                "series_count": NSNull(), "hardcover_series_id": NSNull(),
            ]
            return [
                "id": s(id(20_000 + i)), "user_id": s(me), "book_id": bookId, "status": "finished", "format": "ebook",
                "progress_percent": 100.0, "total_pages": 300 + i % 200, "total_seconds": NSNull(),
                "rating": i % 3 == 0 ? NSNull() as Any : (6 + i % 5) as Any, "review": NSNull(), "review_has_spoilers": false, "moods": [String](),
                "pace": NSNull(), "finished_on": day(-daysAgo), "spoiler_shield": true,
                "updated_at": ago(minutes: Double(daysAgo) * 1440), "cover_url": NSNull(), "own_series_name": NSNull(),
                "own_series_position": NSNull(), "book": book, "started_on": NSNull(), "stack_id": NSNull(),
            ] as [String: Any]
        }
    }

    /// Ines Calder's books, for the author page: what the catalog says, most read first. Only The
    /// Mapmaker's Daughter is in book searches too, so those stay as they were. `at` is a book's
    /// number in the made-up series; `shelf` how Sam has it with `-showcaseCovers -showcaseBooks 24`.
    private static let inesBooks: [(title: String, year: Int, at: Double?, shelf: String?, rating: Int?)] = [
        ("The Mapmaker's Daughter", 2017, 2, "finished", 8), ("Small Cartographies", 2014, 1, "finished", 9), ("River Grammar", 2009, nil, "finished", 10),
        ("The Ferryman's Atlas", 2019, 3, "reading", nil), ("The Quiet Meridian", 2021, 4, nil, nil), ("Letters to a Dry Country", 2011, nil, nil, nil),
        ("Night Survey", 2023, 5, nil, nil), ("The Long Tributary", 2022, nil, nil, nil), ("An Hour of Rain", 2006, nil, nil, nil), ("Weather for Beginners", 2016, nil, nil, nil),
    ]

    private static func inesBookId(_ i: Int) -> UUID { id(35_000 + i) }

    private static func inesCover(_ i: Int) -> Any {
        Showcase.covers ? "https://showcase.invalid/showcase-covers/\(s(inesBookId(i))).jpg" as Any : NSNull()
    }

    /// Sam's own books by Ines Calder, in a Library that is already asked to be bigger.
    private static func inesEntries() -> [[String: Any]] {
        guard Showcase.covers, Showcase.extraBooks > 0 else { return [] }
        return inesBooks.enumerated().compactMap { i, b in
            guard let shelf = b.shelf else { return nil }
            var row = entry(id(36_000 + i), book: rivers, status: shelf, format: "physical", percent: shelf == "finished" ? 100 : 35, pages: 310 + i * 12,
                            rating: b.rating, finished: shelf == "finished" ? day(-60 - i * 20) : nil, updated: 60 * 24 * Double(2 + i))
            row["book_id"] = s(inesBookId(i))
            row["book"] = [
                "id": s(inesBookId(i)), "title": b.title, "authors": ["Ines Calder"], "cover_url": inesCover(i), "isbn13": NSNull(), "subtitle": NSNull(),
                "series_name": NSNull(), "series_position": NSNull(), "series_count": NSNull(), "hardcover_series_id": NSNull(), "published_year": b.year,
            ] as [String: Any]
            return row
        }
    }

    /// Her books as the catalog lists them, the ones of the made-up series with their number.
    private static func inesCandidates() -> [[String: Any]] {
        inesBooks.enumerated().map { i, b in
            var row = candidate((b.title, "Ines Calder", b.year, b.at == 1 ? "finished" : nil, 0))
            row["coverUrl"] = inesCover(i)
            if let at = b.at {
                row["seriesName"] = "The Mapmaker Books"
                row["seriesPosition"] = at
            }
            return row
        }
    }

    /// The books of that series, in order.
    private static func mapmakerBooks() -> [[String: Any]] {
        inesCandidates().filter { $0["seriesPosition"] != nil }.sorted { ($0["seriesPosition"] as? Double ?? 0) < ($1["seriesPosition"] as? Double ?? 0) }
    }

    /// The one series the catalog knows, for Search and its page (`showcase-series`).
    private static func seriesSearch(_ query: String) -> [[String: Any]] {
        guard SearchMatch.score(query, title: "The Mapmaker Books", others: ["Ines Calder"]) > 0 else { return [] }
        let books = mapmakerBooks()
        let covers = books.prefix(SeriesSearch.covers).map { b in ["title": b["title"], "authors": b["authors"], "coverUrl": b["coverUrl"]].compactMapValues { $0 } }
        return [["key": SeriesShelf.key("The Mapmaker Books"), "name": "The Mapmaker Books", "author": "Ines Calder", "count": books.count, "books": covers]]
    }

    /// An author's page. Ines Calder's has everything on it; without Sam's own copies, the
    /// catalog says Sam read the first of the series, so there is a book up next.
    private static func authorPage(_ name: String) -> [String: Any] {
        let key = SearchMatch.authorKey(name)
        let isInes = key == SearchMatch.authorKey("Ines Calder")
        let author = authors.first { SearchMatch.authorKey($0.name) == key }
        let found = catalog.filter { SearchMatch.authorKey($0.author) == key }
        let ines = inesCandidates()
        let others = found.filter { b in !inesBooks.contains { $0.title == b.title } }.map(candidate)
        let friends: [String: Any] = ["people": [priya, leo].map(person), "line": "2 friends read Ines Calder. They rate River Grammar highest."]
        return [
            "author": author.map(authorJSON) ?? NSNull(),
            "bio": isInes ? "Ines Calder surveyed rivers for twenty years before writing about them. Her Mapmaker books follow a family of mapmakers across a country that keeps redrawing itself. She lives by the sea with two dogs and a great many maps." as Any : NSNull(),
            "books": isInes ? ines + others : found.map(candidate),
            "friends": isInes ? friends as Any : NSNull(),
            "favorite": isInes,
        ]
    }

    static func authUser() -> [String: Any] {
        [
            "id": s(me), "aud": "authenticated", "role": "authenticated", "email": "sam@example.com",
            "created_at": ago(minutes: 60 * 24 * 300), "updated_at": ago(minutes: 60),
            "app_metadata": ["provider": "email"], "user_metadata": ["has_password": true],
            "identities": [Any](), "is_anonymous": false,
        ]
    }

    // MARK: Tables

    static func tables() -> [String: [[String: Any]]] {
        var t: [String: [[String: Any]]] = [:]
        // `-showcaseHome noformat`: nobody has said how the book they're reading is read.
        let lanternFormat: String? = Showcase.homeState.contains("noformat") ? nil : "ebook"
        t["user_books"] = [
            entry(eLantern, book: lantern, status: "reading", format: lanternFormat, percent: 42, pages: 384, started: day(-8), updated: 40),
            entry(eOrchard, book: orchard, status: "reading", format: "audiobook", percent: 63, seconds: 11 * 3600 + 20 * 60, updated: 60 * 20),
            entry(eRivers, book: rivers, status: "want_to_read", format: "physical", percent: 0, updated: 60 * 48),
            entry(eEmber, book: ember, status: "want_to_read", format: "ebook", percent: 0, updated: 60 * 72),
            entry(ePines, book: pines, status: "finished", format: "physical", percent: 100, pages: 296, rating: 8, finished: day(-9), started: day(-20), updated: 60 * 24 * 9),
            entry(eSalt, book: salt, status: "finished", format: "ebook", percent: 100, pages: 352, rating: 10, finished: day(-30), updated: 60 * 24 * 30),
        ] + inesEntries() + extraEntries(Showcase.extraBooks)
        if Showcase.spines {
            t["user_books"] = spineEntries()
            t["book_stacks"] = [["id": s(spineStack), "user_id": s(me), "name": "Hyperion Cantos"]]
        }
        t["profiles"] = people.map { p in
            var row = person(p.0)
            row["bio"] = p.0 == me ? "Mysteries on the train, fantasy before bed." : NSNull()
            row["favorite_genres"] = ["Fantasy", "Mystery"]
            // Sam's bookplate: the bookworm on a forest seal, in the picture's place in the profile header.
            if p.0 == me { row["bookplate"] = ["frame": "seal", "ink": "forest", "motif": "worm", "initials": "SL"] }
            row["filter_profanity"] = false
            row["onboarded_at"] = ago(minutes: 60 * 24 * 200)
            return row
        }
        t["reading_presence"] = [
            ["user_id": s(priya), "started_at": ago(minutes: 18), "updated_at": ago(minutes: 1), "user": person(priya), "book": book(lantern)],
            ["user_id": s(leo), "started_at": ago(minutes: 42), "updated_at": ago(minutes: 2), "user": person(leo), "book": book(pines)],
        ]
        t["cheers"] = [
            ["id": s(id(701)), "emoji": "fire", "created_at": ago(minutes: 90), "to_user": s(me),
             "from": person(priya), "event": ["id": 9001, "percent": 42, "book": book(lantern)]],
            ["id": s(id(702)), "emoji": "clap", "created_at": ago(minutes: 300), "to_user": s(me),
             "from": person(ana), "event": ["id": 9001, "percent": 42, "book": book(lantern)]],
            // Older ones, cleared from Home but still in Social's Friend activity.
            ["id": s(id(703)), "emoji": "party", "created_at": ago(minutes: 60 * 24 * 9), "to_user": s(me),
             "from": person(leo), "event": ["id": 9002, "percent": 100, "book": book(pines)]],
            ["id": s(id(704)), "emoji": "party", "created_at": ago(minutes: 60 * 24 * 9 + 30), "to_user": s(me),
             "from": person(priya), "event": ["id": 9002, "percent": 100, "book": book(pines)]],
            ["id": s(id(705)), "emoji": "clap", "created_at": ago(minutes: 60 * 24 * 20), "to_user": s(me),
             "from": person(ana), "event": ["id": 9003, "percent": 100, "book": book(salt)]],
        ]
        let clubRow: [String: Any] = [
            "id": s(club), "name": "Thursday Night Readers", "description": "One book a month, Thursdays at 7.",
            "club_memberships": [["count": 4]], "created_at": ago(minutes: 60 * 24 * 400),
            // The club's look: a forest seal with the bookworm, a motto in the same ink, and a page of its own color.
            "emblem": ["frame": "seal", "ink": "forest", "motif": "worm", "initials": "TR"], "motto": "One more chapter", "color": "#1f3a68",
            // Superlatives are on (the switch in club settings turns them off).
            "superlatives": true, "chat_on": true, "members_share": false,
            // Its room: the shelf the book stands on, and a keepsake at each end.
            "room_shelf": "walnut", "room_keepsakes": ["candle", "globe"],
        ]
        // `-showcaseHome clubadmin`: Sam is an admin, to reach what only admins see in club settings.
        t["club_memberships"] = [(priya, "owner"), (me, clubAdmin ? "admin" : "member"), (leo, "member"), (ana, "member")].map { u, role in
            [
                "user_id": s(u), "club_id": s(club), "role": role, "joined_at": ago(minutes: 60 * 24 * 300),
                "clubs": clubRow, "club": clubRow, "profile": person(u),
            ]
        }
        t["clubs"] = [clubRow]
        t["friendships"] = [priya, leo, ana].enumerated().map { i, u in
            [
                "id": s(id(801 + i)), "requester_id": s(me), "addressee_id": s(u), "status": "accepted",
                "created_at": ago(minutes: 60 * 24 * Double(100 + i)), "requester": person(me), "addressee": person(u),
            ]
        }
        t["friendships"]! += [[
            "id": s(id(811)), "requester_id": s(dana), "addressee_id": s(me), "status": "pending",
            "created_at": ago(minutes: 90), "requester": person(dana), "addressee": person(me),
        ]]
        // Leo thinks Sam would like a book: the recommendation in "For you".
        t["friend_notes"] = [[
            "id": s(id(821)), "kind": "recommend", "percent": NSNull(), "body": "Quiet, salty and odd. Very you.",
            "created_at": ago(minutes: 60 * 5), "reached_at": NSNull(), "outcome": NSNull(),
            "author_id": s(leo), "recipient_id": s(me), "book_id": s(tide),
            "author": person(leo), "recipient": person(me), "book": book(tide),
        ]]
        // Sam's own tags: two on the book he's reading, one shared with a finished book.
        t["book_tags"] = [
            ["user_book_id": s(eLantern), "tag": "comfort read"],
            ["user_book_id": s(eLantern), "tag": "book club pick"],
            ["user_book_id": s(ePines), "tag": "comfort read"],
            ["user_book_id": s(eSalt), "tag": "beach"],
        ]
        t["collections"] = [
            ["id": s(id(901)), "user_id": s(me), "name": "Cozy winter", "description": NSNull(), "position": 0, "created_at": ago(minutes: 60 * 24 * 60),
             "books": [["user_book_id": s(eLantern), "added_at": ago(minutes: 9000), "position": 0],
                       ["user_book_id": s(eEmber), "added_at": ago(minutes: 8000), "position": 1]]],
            ["id": s(id(902)), "user_id": s(me), "name": "Book club picks", "description": NSNull(), "position": 1, "created_at": ago(minutes: 60 * 24 * 50),
             "books": [["user_book_id": s(eLantern), "added_at": ago(minutes: 7000), "position": 0],
                       ["user_book_id": s(ePines), "added_at": ago(minutes: 6000), "position": 1],
                       ["user_book_id": s(eRivers), "added_at": ago(minutes: 5000), "position": 2]]],
        ]
        // Clubmates' copies of the club book (the race line and member progress). With
        // `-showcaseHome neck`, two have finished and one is right behind Sam.
        t["user_books"]! += [
            entry(id(211), user: priya, book: lantern, status: neck ? "finished" : "reading", format: "ebook", percent: neck ? 100 : 55, updated: 30),
            entry(id(212), user: leo, book: lantern, status: "reading", format: "physical", percent: neck ? 41 : 38, updated: 200),
            entry(id(213), user: ana, book: lantern, status: neck ? "finished" : "reading", format: "audiobook", percent: neck ? 100 : 71, updated: 500),
            // Friends' copies of other books, for the book page's "With your people".
            entry(id(214), user: priya, book: pines, status: "finished", format: "ebook", percent: 100, rating: 9, finished: day(-14),
                  review: "The last hundred pages are a sprint. I read them standing up in the kitchen.", moods: ["tense", "mysterious"], updated: 60 * 24 * 14),
            entry(id(215), user: leo, book: pines, status: "finished", format: "physical", percent: 100, rating: 7, finished: day(-11), updated: 60 * 24 * 11),
            entry(id(216), user: ana, book: pines, status: "want_to_read", format: "audiobook", percent: 0, updated: 60 * 24 * 2),
            entry(id(217), user: priya, book: tide, status: "finished", format: "physical", percent: 100, rating: 8, finished: day(-40),
                  review: "Quiet, salty and odd in the best way.", moods: ["reflective"], updated: 60 * 24 * 40),
            entry(id(218), user: ana, book: tide, status: "reading", format: "audiobook", percent: 24, updated: 60 * 5),
            // Two of them have started a free book in the club's library.
            entry(id(219), user: priya, book: frankenstein, status: "reading", format: "ebook", percent: 34, updated: 60 * 9),
            entry(id(220), user: leo, book: frankenstein, status: "reading", format: "audiobook", percent: 12, updated: 60 * 20),
        ]
        t["books"] = books.map { book($0.0) } + freeBooks.map { book($0.id) }
        if Showcase.spines { t["books"]! += spineGaps() }
        t["club_library_books"] = freeBooks.enumerated().map { i, b -> [String: Any] in
            [
                "club_id": s(club), "book_id": s(b.id), "added_by": s([ana, me, priya, leo, ana][i]), "created_at": ago(minutes: 60 * 24 * Double(6 + i * 4)),
                "book": book(b.id).merging([
                    "published_year": b.year, "standard_ebooks_id": b.ebook ?? NSNull(),
                    "gutenberg_id": b.ebook.map { _ in "84" } ?? NSNull(), "librivox_id": b.audiobook ?? NSNull(),
                ] as [String: Any]) { _, new in new },
            ]
        }
        t["club_books"] = [
            ["id": s(cbLantern), "club_id": s(club), "status": "current", "book_id": s(lantern), "started_at": ago(minutes: 60 * 24 * 12), "finish_by": day(16),
             "cover_url": NSNull(), "created_at": ago(minutes: 60 * 24 * 12), "book": book(lantern), "club": clubRow],
            ["id": s(cbRivers), "club_id": s(club), "status": "upcoming", "book_id": s(rivers), "started_at": NSNull(), "finish_by": NSNull(),
             "cover_url": NSNull(), "created_at": ago(minutes: 60 * 24 * 3), "book": book(rivers), "club": clubRow],
            ["id": s(cbPines), "club_id": s(club), "status": "finished", "book_id": s(pines), "started_at": ago(minutes: 60 * 24 * 45), "finish_by": day(-10),
             "cover_url": NSNull(), "created_at": ago(minutes: 60 * 24 * 45), "book": book(pines), "club": clubRow].merging(readNow) { $1 },
            // Read before the club came to Book Worms.
            pastBook(id(404), book(pride), year: thisYear - 1, month: 3, favorite: false, club: clubRow),
            pastBook(id(405), book(dracula), year: thisYear - 2, month: nil, favorite: true, club: clubRow),
        ]
        let thursday = meetingDate
        t["meetings"] = [[
            "id": s(meeting), "club_id": s(club), "club_book_id": s(cbLantern), "title": "The Lantern Keeper, part one",
            "starts_at": iso(thursday), "ends_at": iso(thursday.addingTimeInterval(7200)), "timezone": TimeZone.current.identifier,
            "location": "Priya's place", "video_url": NSNull(), "notes": "Up to chapter 14. Bring a snack!", "updated_at": ago(minutes: 600),
            "rsvps": [(me, "going"), (priya, "going"), (leo, "going"), (ana, "maybe")].map { u, r in
                let person = people.first { $0.0 == u }!
                return ["user_id": s(u), "response": r, "profile": ["username": person.1, "display_name": person.2]] as [String: Any]
            },
            "club_book": ["book": ["id": s(lantern), "title": "The Lantern Keeper"]],
        ]]
        // `-showcaseHome sociable,novote`: no round open, so the page shows the wishlists' books
        // (with `clubadmin`, to pick from).
        t["book_rounds"] = Showcase.homeState.contains("novote") ? [] : [[
            "id": s(round), "club_id": s(club), "title": "February pick", "status": "voting", "nominations_per_member": 1,
            "winner_book_id": NSNull(), "created_at": ago(minutes: 60 * 24 * 4), "closed_at": NSNull(),
        ]]
        t["round_nominations"] = [(ember, leo, "Short chapters, big feelings. Perfect for February."),
                                  (salt, ana, "A sea voyage and a mystery. I couldn't put it down."),
                                  (orchard, priya, "The audiobook narrator is wonderful.")].enumerated().map { i, n in
            [
                "id": s(id(561 + i)), "round_id": s(round), "book_id": s(n.0), "nominated_by": s(n.1), "pitch": n.2,
                "created_at": ago(minutes: Double(5000 - i * 100)), "book": book(n.0),
                "nominator": ["username": people.first { $0.0 == n.1 }!.1, "display_name": people.first { $0.0 == n.1 }!.2],
            ]
        }
        // `-showcaseHome sociable,nominating`: a round taking nominations, one of them yours and one
        // from two wishlists, and a last round that closed with one book and no votes.
        if Showcase.homeState.contains("nominating") {
            let last = id(565)
            t["book_rounds"] = [(round, "February pick", "nominating"), (last, "January pick", "closed")].enumerated().map { i, r in
                [
                    "id": s(r.0), "club_id": s(club), "title": r.1, "status": r.2, "nominations_per_member": 2,
                    "winner_book_id": i == 1 ? s(rivers) as Any : NSNull(), "created_at": ago(minutes: Double(60 * 24 * (4 + i * 30))),
                    "closed_at": i == 1 ? ago(minutes: 60 * 24 * 28) as Any : NSNull(),
                ] as [String: Any]
            }
            t["round_nominations"] = [(round, tide, me, false), (round, ember, me, true), (last, rivers, me, false)].enumerated().map { i, n in
                [
                    "id": s(id(566 + i)), "round_id": s(n.0), "book_id": s(n.1), "nominated_by": s(n.2), "from_overlap": n.3,
                    "pitch": n.3 ? "On 2 wishlists" as Any : NSNull(), "created_at": ago(minutes: Double(5000 - i * 100)), "book": book(n.1),
                    "nominator": ["username": people.first { $0.0 == n.2 }!.1, "display_name": people.first { $0.0 == n.2 }!.2],
                ] as [String: Any]
            }
        }
        // `-showcaseHome sociable,winner`: voting closed an hour ago, and what won is up next
        // (with `clubadmin`, to start it).
        if Showcase.homeState.contains("winner"), var closed = t["book_rounds"]?.first {
            closed.merge(["status": "closed", "winner_book_id": s(ember), "closed_at": ago(minutes: 60)]) { _, new in new }
            t["book_rounds"] = [closed]
            t["club_books", default: []].append([
                "id": s(id(569)), "club_id": s(club), "status": "upcoming", "book_id": s(ember), "finish_by": NSNull(),
                "cover_url": NSNull(), "created_at": ago(minutes: 60), "book": book(ember), "club": clubRow,
            ])
        }
        t["round_ballots"] = []
        // `voted`: two more books on the ballot, and Sam has sent a vote with all five in it.
        if Showcase.homeState.contains("voted"), let one = t["round_nominations"]?.first {
            t["round_nominations", default: []] += [(id(564), pines, priya), (id(570), tide, leo)].map { n, b, who in
                one.merging(["id": s(n), "book_id": s(b), "nominated_by": s(who), "pitch": NSNull(), "book": book(b),
                             "nominator": ["username": people.first { $0.0 == who }!.1, "display_name": people.first { $0.0 == who }!.2]]) { $1 }
            }
            t["round_ballots"] = [["round_id": s(round), "user_id": s(me), "ranking": [562, 561, 564, 563, 570].map { s(id($0)) }]]
        }
        t["polls"] = [[
            "id": s(id(571)), "club_id": s(club), "question": "Snack theme for Thursday?", "allow_multiple": false,
            "closes_at": ahead(days: 3), "closed_at": NSNull(), "created_by": s(priya), "created_at": ago(minutes: 60 * 20),
            "creator": ["username": people.first { $0.0 == priya }!.1, "display_name": "Priya Shah"],
            "options": [["id": s(id(581)), "label": "Lighthouse cookies", "position": 0],
                        ["id": s(id(582)), "label": "Harbor chowder", "position": 1],
                        ["id": s(id(583)), "label": "Whatever Leo bakes", "position": 2]],
            "votes": [["option_id": s(id(581)), "user_id": s(priya)], ["option_id": s(id(583)), "user_id": s(ana)],
                      ["option_id": s(id(583)), "user_id": s(leo)]],
        ]]
        t["club_invites"] = []
        t["club_wishlists"] = sociable ? [me, priya, leo].map { ["club_id": s(club), "user_id": s($0), "collection_id": NSNull()] } : []
        // An admin has one to look at: a message in the club's chat (ShowcaseChats).
        t["reports"] = !clubAdmin ? [] : [[
            "id": s(id(1091)), "club_id": s(club), "subject_type": "message", "subject_id": s(id(1160)), "reason": "harassment",
            "details": NSNull(), "status": "open", "created_at": ago(minutes: 30), "reporter": person(ana),
        ]]
        func comment(_ n: Int, _ author: UUID, _ at: Double, _ label: String, _ body: String, parent: Int? = nil,
                     passage: Int? = nil, minutes: Double, reactions: [(String, UUID)] = []) -> [String: Any] {
            let p = people.first { $0.0 == author }!
            return [
                "id": s(id(n)), "club_book_id": s(cbLantern), "parent_id": parent.map { s(id($0)) } ?? NSNull(), "author_id": s(author),
                "passage_id": passage.map { s(id($0)) } ?? NSNull(),
                "body": body, "anchor_percent": at, "anchor_label": label, "created_at": ago(minutes: minutes),
                "edited_at": NSNull(), "deleted_at": NSNull(), "hidden_at": NSNull(),
                "author": ["display_name": p.2, "username": p.1, "avatar_url": NSNull()],
                "reactions": reactions.map { ["kind": $0.0, "user_id": s($0.1)] },
            ]
        }
        t["passages"] = ShowcasePassages.seed { ago(minutes: $0) }
        t["comments"] = [
            comment(601, priya, 9, "Chapter 3", "The map on the endpaper is doing a lot of work. Anyone else flipping back to it every few pages?",
                    minutes: 60 * 24 * 6, reactions: [("heart", leo), ("heart", ana)]),
            comment(602, leo, 9, "Chapter 3", "Every chapter. I'm convinced the island with no name matters.", parent: 601, minutes: 60 * 24 * 5),
            comment(603, ana, 24, "Chapter 7", "Mara Ellison writes weather like it's a character. That first storm!",
                    minutes: 60 * 24 * 3, reactions: [("fire", priya), ("fire", me)]),
            comment(604, leo, 38, "Chapter 11", "I didn't trust the harbor master from the start, and now I really don't.",
                    minutes: 60 * 26, reactions: [("laugh", priya)]),
            comment(605, priya, 38, "Chapter 11", "Same. Why does he keep the lamp oil locked up?", parent: 604, minutes: 60 * 3),
            comment(606, ana, 25.8, "2. The Map on the Wall", "The oilskin sliding off by itself got me. That map wants to be read.", passage: 621, minutes: 60 * 60),
            comment(607, priya, 39.2, "3. Weather", "He's lying to her, and he knows she knows.", passage: 622, minutes: 60 * 30),
            comment(608, leo, 41, "3. Weather", "The narrator drops to a whisper here. Chills.", passage: 623, minutes: 60 * 20),
            comment(609, priya, 46.04, "3. Weather", "I read this line three times. The storm was the safe part.", passage: 624, minutes: 60 * 2),
            comment(610, leo, 46.04, "3. Weather", "And he's asleep with the logbook open. On purpose?", parent: 609, passage: 624, minutes: 52),
        ]
        t["comment_reactions"] = []
        t["reading_goals"] = [["user_id": s(me), "year": Calendar.current.component(.year, from: Date()), "books": 30]]
        // The theme too: a row without one reads as Night, over the Paper that was asked for.
        t["user_settings"] = sociable ? [["user_id": s(me), "theme": Showcase.theme, "league_joined_at": ago(minutes: 60 * 24 * 30), "public_page": false, "shelf_visibility": "friends_and_clubs"]] : []
        t["notifications"] = []
        t["achievements"] = []
        t["blocks"] = []
        // Sam's own log, for the book page. (Friends' feeds filter on user_id, so these stay out.)
        func logged(_ n: Int, _ e: UUID, format: String, percent: Double, page: Int?, chapter: String? = nil, note: String? = nil, timeRead: Int? = nil, minutes: Double) -> [String: Any] {
            [
                "id": n, "user_id": s(me), "user_book_id": s(e), "format": format, "percent": percent, "page": page ?? NSNull(),
                "position_seconds": NSNull(), "chapter_label": chapter ?? NSNull(), "note": note ?? NSNull(), "created_at": ago(minutes: minutes),
                "minutes": timeRead ?? NSNull(),
            ]
        }
        // What friends logged lately: Friends' timeline, and "2h ago" under Ana in the bar.
        func friendLogged(_ n: Int, _ u: UUID, _ e: UUID, _ b: UUID, format: String, percent: Double, minutes: Double) -> [String: Any] {
            [
                "id": n, "user_id": s(u), "user_book_id": s(e), "format": format, "percent": percent, "page": NSNull(),
                "position_seconds": NSNull(), "chapter_label": NSNull(), "note": NSNull(), "created_at": ago(minutes: minutes),
                "user": person(u), "book": book(b), "cheers": [Any](),
            ]
        }
        t["progress_events"] = [
            friendLogged(9201, ana, id(213), lantern, format: "audiobook", percent: 71, minutes: 130),
            friendLogged(9202, priya, id(211), lantern, format: "ebook", percent: 55, minutes: 60 * 7),
            friendLogged(9203, leo, id(215), pines, format: "physical", percent: 100, minutes: 60 * 24 * 11),
            logged(9101, eLantern, format: "ebook", percent: 42, page: 161, chapter: "Chapter 12", note: "The harbor master again.", timeRead: 35, minutes: 40),
            logged(9102, eLantern, format: "ebook", percent: 36, page: 139, chapter: "Chapter 10", timeRead: 65, minutes: 60 * 26),
            logged(9103, eLantern, format: "ebook", percent: 27, page: 104, chapter: "Chapter 8", minutes: 60 * 50),
            logged(9104, eLantern, format: "ebook", percent: 15, page: 58, chapter: "Chapter 4", minutes: 60 * 24 * 5),
            logged(9105, eLantern, format: "ebook", percent: 6, page: 23, chapter: "Chapter 2", minutes: 60 * 24 * 8),
            logged(9111, ePines, format: "physical", percent: 100, page: 296, minutes: 60 * 24 * 9),
            logged(9112, ePines, format: "physical", percent: 71, page: 210, minutes: 60 * 24 * 12),
            logged(9113, ePines, format: "physical", percent: 34, page: 101, minutes: 60 * 24 * 16),
            logged(9114, ePines, format: "physical", percent: 9, page: 27, minutes: 60 * 24 * 20),
        ]
        return t
    }

    // MARK: RPCs

    static var clubAdmin: Bool { Showcase.homeState.contains("clubadmin") }
    /// `-showcaseHome neck`: members at the same place in the club's book, for the race line.
    static var neck: Bool { Showcase.homeState.contains("neck") }
    /// `-showcaseHome sociable`: a league under way, a club goal, wishlists brought to the club,
    /// and Leo's favorite authors, for layout checks of the screens that list them.
    static var sociable: Bool { Showcase.homeState.contains("sociable") }

    /// The buddy read Sam gets by starting one from a book's page.
    static let buddyRead: [String: Any] = [
        "id": s(id(951)), "created_at": ago(minutes: 5), "ended": false, "my_status": "joined", "my_role": "host",
        "book": ["id": s(lantern), "title": "The Lantern Keeper", "authors": ["Mara Ellison"], "cover_url": NSNull()] as [String: Any],
        "weeks": [Any](),
        "members": [(me, "joined", "host", 42.0), (leo, "joined", "reader", 38.0), (priya, "invited", "reader", nil)].map { u, status, role, percent -> [String: Any] in
            person(u).merging([
                "status": status, "role": role, "percent": percent.map { $0 as Any } ?? NSNull(), "rated": false, "rating": NSNull(),
            ]) { _, new in new }
        },
    ]

    /// What club_superlatives answers: four titles (one shared, one Sam's) while they're on.
    static func superlatives(on: Bool) -> [String: Any] {
        func title(_ key: String, _ amount: Int, _ holders: [UUID]) -> [String: Any] { ["key": key, "amount": amount, "holders": holders.map(s)] }
        return [
            "enabled": on, "can_edit": clubAdmin, "members": 4, "since": "2026-09-18",
            "titles": on ? [title("talker", 14, [priya]), title("regular", 3, [leo, ana]), title("page_turner", 1240, [me]), title("tastemaker", 2, [ana])] : [[String: Any]](),
        ]
    }

    /// What my_pick_vote answers: three books up for a vote.
    static func pickVote(closed: Bool, votes: [Int]) -> [String: Any] {
        [
            "code": "k3m9x2ab", "name": "Sam", "closes_at": ahead(days: closed ? -1 : 2.6), "closed": closed, "mine": true,
            "voted_for": NSNull(), "total": votes.reduce(0, +),
            "books": zip([orchard, rivers, pines], votes).map { pick, count in book(pick).merging(["votes": count]) { $1 } },
        ]
    }

    static func rpc(_ name: String, params: [String: Any]) -> Any? {
        switch name {
        case "my_blocks": return [Any]()
        case "set_reading_goal":
            if let unit = params["p_unit"] as? String, let target = params["p_target"] as? Int { goalSet = (unit, target) }
            return NSNull()
        case "reader_goal":
            // The year's goal with its progress, in the unit `-showcaseGoal` picks. Next year's isn't set.
            if let year = params["p_year"] as? Int, year > Calendar.current.component(.year, from: Date()) { return [Any]() }
            let g = yearGoal
            return [["unit": g["unit"] ?? "books", "target": g["target"] ?? 0, "done": g["finished"] ?? 0]]
        case "profile_bookcase":
            // `-showcaseShelf`: the boards and keepsakes every bookcase shows.
            guard let look = Showcase.shelfLook ?? (Showcase.stacks ? ShelfLook() : nil) else { return nil }
            return [[
                "arrange": "status", "stack_series": Showcase.stacks, "show_dates": true, "pinned": [String](),
                "shelf": look.shelf.rawValue, "back": look.back.rawValue, "edge": look.edge.rawValue, "keepsakes": look.keepsakes.map(\.rawValue),
                "keepsake_spots": Dictionary(uniqueKeysWithValues: look.spots.map { keepsake, spot in
                    var fields: [String: Any] = ["section": spot.section]
                    fields["before"] = spot.before
                    fields["order"] = spot.order
                    return (keepsake.rawValue, fields)
                }),
            ] as [String: Any]]
        case "invite_prompt_state":
            // `-showcaseHome invite`: Home's "Reading's better together" card (logged, not
            // closed); add noclubs for its "Start a club". Otherwise the card stays hidden.
            guard Showcase.homeState.contains("invite") else { return nil }
            return ["has_logged": true, "done": false]
        case "friend_suggestions":
            // People Sam likely knows: who invited him, a clubmate, a friend of friends.
            func suggestion(_ n: Int, _ username: String, _ name: String, _ reason: String, club: String? = nil, mutual: Int = 0) -> [String: Any] {
                [
                    "id": s(id(n)), "username": username, "display_name": name, "avatar_url": NSNull(),
                    "reason": reason, "club_name": club ?? NSNull(), "mutual_friends": mutual,
                ]
            }
            return [
                suggestion(11, "inesvarga", "Ines Varga", "invited_you"),
                suggestion(12, "caseybrandt", "Casey Brandt", "club", club: "Thursday Night Readers"),
                suggestion(13, "felixauer", "Felix Auer", "mutual", mutual: 2),
            ]
        case "club_cards":
            // The same current read and meeting the club screen shows.
            return [[
                "club_id": s(club), "club_book_id": s(cbLantern), "book_id": s(lantern),
                "book_title": "The Lantern Keeper", "book_authors": ["Mara Ellison"], "cover_url": NSNull(),
                "my_percent": 42.0, "average_percent": 51.5, "readers": 4, "new_comments": 3,
                "meeting_id": s(meeting), "meeting_title": "The Lantern Keeper, part one",
                "meeting_starts_at": iso(meetingDate),
                "round_id": NSNull(), "round_status": NSNull(), "nominations": 0,
            ] as [String: Any]]
        case "club_discussion_new":
            // Matches the club card's "3 new comments".
            return [["club_book_id": s(cbLantern), "new_comments": 3] as [String: Any]]
        case "notification_badges":
            // `-showcaseBadges`: something new in the club and from a friend, to shoot the
            // Social tab's badge and the counts on its switch.
            guard ProcessInfo.processInfo.arguments.contains("-showcaseBadges") else { return [String: Any]() }
            return ["unread": 5, "friends": 2, "clubs": [s(club): 3], "messages": ShowcaseChats.waiting] as [String: Any]
        case "sync_achievements" where ProcessInfo.processInfo.arguments.contains("-showcaseUnlock"):
            // One new achievement, for the card that says so.
            return [["key": "on_a_roll", "level": 1, "backfilled": false]] as [[String: Any]]
        case "achievement_feed" where Showcase.homeState.contains("trophy"):
            // `-showcaseHome trophy`: a friend's trophy in Activity.
            return [[
                "id": 9_101, "user_id": s(leo), "key": "night_owl", "level": 1, "level_count": 1, "yearly": false,
                "earned_at": ago(minutes: 6), "cheers": [Any](),
            ] as [String: Any]]
        case "sync_achievements", "achievement_feed", "mark_notifications_read_for", "mark_notifications_read": return [Any]()
        case "create_poll": return s(id(572))
        case "start_buddy_read": return s(id(951))
        case "buddy_read": return buddyRead
        case "my_buddy_reads": return [Any]()
        case "friends_lending": return friendsLending(book: (params["p_book"] as? String)?.lowercased())
        case "my_borrowing": return lends ? myBorrowing : [Any]()
        case "free_to_share":
            return [(rivers, true, true), (pines, true, false), (salt, false, true)].map { b, ebook, audiobook in
                book(b).merging(["ebook": ebook, "audiobook": audiobook]) { $1 }
            }
        case "friend_league":
            guard sociable else { return [Any]() }
            let weekStart = day(-6 - 7 * (params["p_weeks_ago"] as? Int ?? 0))
            return [(ana, 412, 1, 6, 462), (me, 298, 0, 6, 298), (priya, 240, 0, 5, 240), (leo, 96, 0, 3, 96)].enumerated().map { i, r in
                [
                    "week_start": weekStart, "user_id": s(r.0), "pages": r.1, "finishes": r.2, "days": r.3, "points": r.4,
                    "rank": i + 1, "days_rank": i + 1,
                ] as [String: Any]
            }
        case "club_goal":
            guard sociable else { return nil }
            let year = Calendar.current.component(.year, from: Date())
            if let asked = params["p_year"] as? Int, asked != year {
                // December's line for next year: nothing set yet.
                return [[
                    "year": asked, "kind": NSNull(), "target": NSNull(), "progress": 0, "members": 4, "contributors": 0,
                    "my_amount": NSNull(), "completed_at": NSNull(), "can_edit": clubAdmin, "leaders": [Any](),
                ] as [String: Any]]
            }
            // `-showcaseHome sociable,goalreached`: this year's goal, reached.
            let mine = Showcase.homeState.contains("goalreached") ? 33 : 27
            return [[
                "year": year, "kind": "books", "target": 100, "progress": 67 + mine, "members": 4,
                "contributors": 4, "my_amount": mine, "completed_at": NSNull(), "can_edit": clubAdmin,
                "leaders": [(priya, 31), (me, mine), (ana, 22), (leo, 14)].sorted { $0.1 > $1.1 }.map { ["user_id": s($0.0), "amount": $0.1] as [String: Any] },
            ] as [String: Any]]
        case "club_wishlist_overlap":
            // `-showcaseHome sociable,nooverlap`: three lists and nothing in common.
            guard sociable, !Showcase.homeState.contains("nooverlap") else { return [Any]() }
            return [(rivers, [me, priya, leo], true), (ember, [me, leo], false), (orchard, [priya, leo], false)].map { b, wanted, inClub in
                let row = book(b)
                return [
                    "match_key": s(b), "book_id": s(b), "title": row["title"] ?? "", "authors": row["authors"] ?? [String](), "cover_url": NSNull(),
                    "wanted_by": wanted.map(s), "wanted_count": wanted.count, "in_club": inClub, "nominated": !inClub,
                ] as [String: Any]
            }
        case "round_votes_in":
            return 2
        case "round_results":
            if Showcase.homeState.contains("winner") {
                // `tied`: two books with as many points, for the line that says what decided it.
                let counts = Showcase.homeState.contains("tied")
                    ? [(561, ember, 9, 1, 2), (562, salt, 9, 2, 3), (563, orchard, 6, 1, 3)]
                    : [(561, ember, 10, 2, 2), (562, salt, 8, 1, 3), (563, orchard, 6, 1, 3)]
                return counts.map { n, b, points, first, lowest in
                    ["nomination_id": s(id(n)), "book_id": s(b), "points": points, "first_place": first, "ballots": 4, "lowest_place": lowest] as [String: Any]
                }
            }
            return [["nomination_id": s(id(568)), "book_id": s(rivers), "points": 0, "first_place": 0, "ballots": 0, "lowest_place": 0]]
        case "club_showing":
            // What the club would show: the round's books, or Up next with `novote`. Only an admin
            // (`clubadmin`) may share it.
            if Showcase.homeState.contains("novote") { return showing("up_next", [rivers]) }
            return Showcase.homeState.contains("nominating") ? showing("nominating", [tide, ember]) : showing("voting", [ember, salt, orchard])
        case "share_club_link": return "NEXTBOOK27"
        case "preview_club_invite":
            // The invite `showcase-join` opens: a club Sam isn't in, sharing its vote.
            return [[
                "club_id": s(id(990)), "club_name": "The Night Owls", "member_count": 6, "role": "member",
                "emblem": ["frame": "plate", "ink": "teal", "motif": "moon", "initials": "NO"], "motto": "Past our bedtime",
                "showing": showing("voting", [ember, salt, orchard]),
            ] as [String: Any]]
        case "club_vote_books":
            guard sociable else { return [Any]() }
            let nominated = Showcase.homeState.contains("nominating") ? [ember, tide] : []
            return [(ember, [me, leo]), (orchard, [priya, leo]), (salt, [priya]), (tide, [me])].filter { !nominated.contains($0.0) }.map { b, wanted in
                let row = book(b)
                return [
                    "match_key": s(b), "book_id": s(b), "title": row["title"] ?? "", "authors": row["authors"] ?? [String](), "cover_url": NSNull(),
                    "wanted_by": wanted.map(s), "wanted_count": wanted.count, "in_club": false, "nominated": false,
                ] as [String: Any]
            }
        case "annotations_since":
            // Nothing on the account that this device doesn't have.
            return [Any]()
        case "my_book_marks":
            // "Your highlights" on the book's page: three from the reader, two with a note.
            func mark(_ n: Int, _ kind: String, _ colour: String, _ excerpt: String, note: String? = nil, chapter: Int, _ title: String) -> [String: Any] {
                [
                    "id": s(id(900 + n)), "kind": kind, "excerpt": excerpt, "note": note ?? NSNull(), "color": colour,
                    "chapter_title": title, "chapter_index": chapter,
                    "created_at": ago(minutes: Double(60 * 24 * n)), "updated_at": ago(minutes: Double(60 * 24 * n)),
                ]
            }
            return [
                mark(3, "highlight", "yellow", "She kept the lamp lit long after the boats had stopped coming, because a light is a promise and she had made one.", chapter: 2, "Chapter 2: The Long Stair"),
                mark(2, "note", "pink", "Nobody tells you that keeping watch is mostly waiting.", note: "Bring this up on Thursday.", chapter: 5, "Chapter 5: Fog"),
                mark(1, "highlight", "blue", "The sea gives back what it likes, when it likes.", note: "Same line as the prologue?", chapter: 9, "Chapter 9: What the Tide Left"),
            ]
        case "discussion_summary":
            return [["visible_count": 5, "locked_count": 4, "viewer_percent": 42, "next_locked_percent": 51]]
        case "visit_discussion":
            return [["new_since": ago(minutes: 60 * 30), "unlocked_from": 30]]
        case "club_race":
            let places: [(UUID, Double, String, Double)] = neck
                ? [(me, 42, "reading", 30), (priya, 100, "finished", 41), (leo, 41, "reading", 22), (ana, 100, "finished", 60)]
                : [(me, 42, "reading", 30), (priya, 55, "reading", 41), (leo, 38, "reading", 22), (ana, 71, "reading", 60)]
            return places.map {
                ["user_id": s($0.0), "progress_percent": $0.1, "status": $0.2, "week_ago_percent": $0.3] as [String: Any]
            }
        case "club_leaderboard":
            return [(me, 6, 27, 12), (priya, 5, 31, 9), (leo, 4, 14, 3), (ana, 3, 22, 5)].map {
                ["user_id": s($0.0), "days_this_week": $0.1, "books_this_year": $0.2, "streak": $0.3] as [String: Any]
            }
        // The club's room: what each member has read, and the books two or more have finished.
        case "club_room":
            let common: [(UUID, [UUID])] = [
                (pines, [me, priya, leo, ana]), (salt, [me, priya, ana]), (rivers, [priya, leo, ana]), (orchard, [me, leo]), (ember, [priya, ana]), (tide, [leo, ana]),
            ]
            return [
                "since": ago(minutes: 60 * 24 * 400), "founder": s(priya), "books_read": 214, "shared_count": common.count,
                "members": [(me, 27, 88), (priya, 31, 124), (leo, 14, 41), (ana, 22, 67)].map { ["id": s($0.0), "this_year": $0.1, "all_time": $0.2] as [String: Any] },
                "shared": common.map { b, readers in book(b).merging(["readers": readers.map(s)]) { $1 } },
            ] as [String: Any]
        // Two quests done together and one under way.
        case "club_quests":
            guard sociable else { return [Any]() }
            let month = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
            func quest(_ n: Int, _ kind: String, month: Date?, target: Int, progress: Int, done: Bool) -> [String: Any] {
                [
                    "id": s(id(n)), "kind": kind, "month": month.map { DateFormatting.text($0, "yyyy-MM-01") } as Any? ?? NSNull(),
                    "club_book_id": kind == "halfway" ? s(cbPines) as Any : NSNull(), "book_title": kind == "halfway" ? "Hollow Pines" as Any : NSNull(),
                    "target": target, "progress": progress, "participants": 4, "starts_at": ago(minutes: 60 * 24 * 20), "ends_at": ago(minutes: -60 * 24 * 10),
                    "completed_at": done ? ago(minutes: 60 * 24 * 12) as Any : NSNull(), "my_pages": 210, "helped": true,
                ]
            }
            return [
                quest(841, "pages", month: Date(), target: 900, progress: 640, done: false),
                quest(842, "halfway", month: nil, target: 4, progress: 4, done: true),
                quest(843, "pages", month: month, target: 800, progress: 800, done: true),
            ]
        case "profile_access":
            let mine = (params["p_user"] as? String)?.lowercased() == s(me).lowercased()
            return [["can_see_shelf": mine || !Showcase.stranger, "accepts_friend_requests": true]]
        // `-showcaseVote open|closed` starts with a vote; without it you haven't asked yet.
        case "my_pick_vote":
            let args = ProcessInfo.processInfo.arguments
            guard let i = args.firstIndex(of: "-showcaseVote"), i + 1 < args.count else { return NSNull() }
            return pickVote(closed: args[i + 1] == "closed", votes: [4, 2, 1])
        case "start_pick_vote": return pickVote(closed: false, votes: [0, 0, 0])
        case "public_page":
            let reading = book(tide).merging(["percent": 31]) { $1 }
            let finished = [(salt, 10), (pines, 9), (orchard, 7), (rivers, 8), (ember, 6)].map { pick, rating in
                book(pick).merging(["rating": rating]) { $1 }
            }
            return ["top_books": [salt, lantern, pines, orchard].map(book), "reading": [reading], "finished": finished, "dates_hidden": false] as [String: Any]
        case "profile_space":
            let owner = (params["p_user"] as? String)?.lowercased()
            if Showcase.themeBook, owner == s(me).lowercased() || owner == s(leo).lowercased() {
                return [
                    "shows_books": true,
                    "theme": ["backdrop": Showcase.appTheme?.backdrop.rawValue ?? "glow", "accent": "cream", "font": "serif"],
                    "theme_book": book(rivers).merging(["note": "I reread it every winter."]) { $1 },
                    "top_books": [rivers, tide].map(book),
                ] as [String: Any]
            }
            // Sam's own page, arranged for the App Store shot: a full Top 8, the reader portrait
            // right under it, then the bookcase; panels with nothing to show are hidden.
            if sociable, (params["p_user"] as? String)?.lowercased() == s(leo).lowercased() {
                return [
                    "shows_books": true,
                    "favorites": ["authors": ["Mara Ellison", "Ines Calder", "Theo Vance", "Marguerite Vale", "R. J. Okafor"], "series": ["Marrowgate"]],
                ] as [String: Any]
            }
            guard (params["p_user"] as? String)?.lowercased() == s(me).lowercased() else { return nil }
            // With `-showcaseCovers -showcaseBooks 24` the favorites have stacks of books, and come
            // right after the Top 8 to be seen.
            let stacked = Showcase.covers && Showcase.extraBooks > 0
            return [
                "shows_books": true,
                "favorites": [
                    "authors": stacked ? ["Mara Lindqvist", "Mara Ellison", "Tobias Reed", "Suri Venkat", "Marguerite Vale"] : ["Mara Ellison", "Theo Vance", "Ines Calder"],
                    "series": stacked ? [extraSeries] : [],
                ],
                // An eighth, made-up book only for the Top 8, so all eight places are filled.
                "top_books": [salt, lantern, pines, orchard, tide, rivers, ember].map(book) + [[
                    "id": s(id(291)), "title": "The Paper Comet", "authors": ["Wren Abernathy"], "cover_url": NSNull(),
                ]],
                "panels": [
                    "order": stacked ? ["top_books", "favorites", "portrait", "bookcase", "reading", "achievements"]
                        : ["top_books", "portrait", "bookcase", "favorites", "reading", "achievements"],
                    "hidden": ["theme_book", "prompts", "review", "shelf", "quotes", "guestbook"],
                ],
            ] as [String: Any]
        case "reader_summary": return [["books_this_year": 27, "books_all_time": 133, "streak": 12, "days_this_week": 6]]
        case "reader_portrait":
            return [
                "books": 133,
                "genres": [["slug": "fantasy", "books": 48], ["slug": "mystery", "books": 21], ["slug": "romance", "books": 12]],
                "genre_books": 120,
                "formats": ["physical": 71, "ebook": 19, "audiobook": 39],
                "length": ["median_pages": 352, "books": 118],
                "series": ["started": 14, "continued": 9, "completed": 4, "books": 61],
                "pace": ["median_days": 9, "dated_books": 80, "last_year": 27],
                "hours": ["morning": 12, "afternoon": 20, "evening": 60, "night": 140, "days": 190, "weekend_days": 70],
                "dates_hidden": false,
            ] as [String: Any]
        case "achievement_board": return achievementBoard()
        case "book_people": return bookPeople(params["p_book"] as? String)
        case "finish_times": return finishTimes(params["p_book"] as? String)
        case "club_finish_times": return (params["p_club_book"] as? String)?.lowercased() == s(cbPines) ? finishTimes(s(pines)) : []
        case "my_reading_speeds":
            // Two books by eye, one of them finished, and an audiobook logged from a screenshot at 2×.
            let asked = (params["p_book"] as? String)?.lowercased()
            let rows: [(UUID, Bool, Double, Double, Double?, Bool)] = [
                (lantern, false, 161, 3.9 * 3600, nil, false), (orchard, true, 412, 412 / 72.7 * 3600, 2, true), (pines, false, 296, 6.9 * 3600, nil, false),
            ]
            return rows.filter { asked == nil || asked == s($0.0) }.map { b, listening, pages, seconds, speed, estimated in
                [
                    "book_id": s(b), "title": book(b)["title"] ?? "", "cover_url": book(b)["cover_url"] ?? NSNull(), "listening": listening,
                    "pages": pages, "seconds": seconds, "speed": speed ?? NSNull(), "estimated": estimated,
                ] as [String: Any]
            }
        case "my_quickest_reads":
            return [(salt, 352, 4), (pines, 296, 12)].map { b, pages, days in
                ["book_id": s(b), "title": book(b)["title"] ?? "", "cover_url": book(b)["cover_url"] ?? NSNull(), "pages": pages, "days": days] as [String: Any]
            }
        case "review_feed": return [reviewCards[0], reviewCards[1]]
        case "book_reviews":
            let cards: [[String: Any]] = (params["p_book"] as? String)?.lowercased() == s(pines) ? reviewCards : []
            return cards
        case "uncheer_review": return NSNull()
        default: return nil
        }
    }

    /// Hollow Pines as friends finished and reviewed it, and Sam's own copy with the cheers and
    /// the reply it got: Friends' Activity, the book's page and the review's own page.
    static var reviewCards: [[String: Any]] {
        func card(_ copy: UUID, _ user: UUID, rating: Int, review: String?, moods: [String], finished: Int, minutes: Double,
                  cheers: [(String, UUID)], replies: Int, last: (UUID, String)?) -> [String: Any] {
            [
                "id": s(copy), "user": person(user), "book": book(pines), "status": "finished", "rating": rating,
                "review": review.map { $0 as Any } ?? NSNull(), "review_has_spoilers": false, "moods": moods, "pace": NSNull(),
                "finished_on": day(finished), "at": ago(minutes: minutes), "waits": false, "my_percent": NSNull(),
                "cheers": cheers.map { ["emoji": $0.0, "from_user": s($0.1)] }, "reply_count": replies,
                "last_reply": lastReply(last),
            ]
        }
        func lastReply(_ last: (UUID, String)?) -> Any {
            guard let last else { return NSNull() }
            let name = people.first { $0.0 == last.0 }?.2 ?? "A friend"
            return ["author_id": s(last.0), "author_name": name, "body": last.1, "created_at": ago(minutes: 90)] as [String: Any]
        }
        return [
            card(id(214), priya, rating: 9, review: "The last hundred pages are a sprint. I read them standing up in the kitchen.", moods: ["tense", "mysterious"],
                 finished: -14, minutes: 60 * 20, cheers: [("fire", me), ("clap", leo), ("fire", ana)], replies: 3, last: (priya, "Right? I burned the rice.")),
            card(id(215), leo, rating: 7, review: nil, moods: [], finished: -11, minutes: 60 * 24 * 11, cheers: [("party", priya)], replies: 0, last: nil),
            card(ePines, me, rating: 8, review: nil, moods: [], finished: -9, minutes: 60 * 24 * 9, cheers: [("clap", priya), ("party", ana)], replies: 1,
                 last: (ana, "Saving this one for the holidays.")),
        ]
    }

    static var reviewReplies: [[String: Any]] {
        let said: [(Int, UUID, String, Double)] = [
            (771, leo, "The kitchen scene! I had to put it down and walk around.", 60 * 9),
            (772, me, "Standing up is the only way to read that ending.", 60 * 4),
            (773, priya, "Right? I burned the rice.", 90),
        ]
        return said.map { n, who, words, minutes -> [String: Any] in
            ["id": s(id(n)), "author": person(who), "body": words, "created_at": ago(minutes: minutes)]
        }
    }

    /// Friends and clubmates who have a book, as the book page lists them.
    static func bookPeople(_ bookId: String?) -> [[String: Any]] {
        let rows: [(UUID, String, Double, String, Int?)]
        switch (bookId ?? "").lowercased() {
        case s(lantern): rows = [(priya, "reading", 55, "ebook", nil), (leo, "reading", 38, "physical", nil), (ana, "reading", 71, "audiobook", nil)]
        case s(pines): rows = [(priya, "finished", 100, "ebook", 9), (leo, "finished", 100, "physical", 7), (ana, "want_to_read", 0, "audiobook", nil)]
        case s(tide): rows = [(priya, "finished", 100, "physical", 8), (ana, "reading", 24, "audiobook", nil)]
        default: rows = []
        }
        return rows.map { r in
            let p = people.first { $0.0 == r.0 }!
            return [
                "user_id": s(r.0), "username": p.1, "display_name": p.2, "avatar_url": NSNull(), "status": r.1,
                "progress_percent": r.2, "format": r.3, "rating": r.4 ?? NSNull(), "is_friend": true, "updated_at": ago(minutes: 90),
            ]
        }
    }

    /// Who finished a book in how many days, then who is reading it. `-showcaseHome neck`: two
    /// have finished the book you're reading.
    static func finishTimes(_ bookId: String?) -> [[String: Any]] {
        let done: [(UUID, Int, Int, String)], reading: [(UUID, Int, Double, String)]
        switch (bookId ?? "").lowercased() {
        case s(lantern) where neck: (done, reading) = ([(priya, 1, 7, "ebook"), (ana, 2, 10, "audiobook")], [(me, 9, 42, "ebook"), (leo, 6, 41, "physical")])
        case s(lantern): (done, reading) = ([], [(ana, 11, 71, "audiobook"), (priya, 10, 55, "ebook"), (me, 9, 42, "ebook"), (leo, 6, 38, "physical")])
        case s(pines): (done, reading) = ([(priya, 1, 7, "ebook"), (me, 2, 12, "physical"), (leo, 2, 12, "physical")], [])
        case s(tide): (done, reading) = ([(priya, 1, 9, "physical")], [(ana, 4, 24, "audiobook")])
        default: (done, reading) = ([], [])
        }
        func row(_ u: UUID, _ format: String, _ rest: [String: Any]) -> [String: Any] {
            let p = people.first { $0.0 == u }!
            let none: [String: Any] = ["place": NSNull(), "days": NSNull(), "day": NSNull(), "progress_percent": NSNull()]
            return ["user_id": s(u), "username": p.1, "display_name": p.2, "avatar_url": NSNull(), "format": format].merging(none) { $1 }.merging(rest) { $1 }
        }
        return done.map { row($0.0, $0.3, ["place": $0.1, "days": $0.2]) } + reading.map { row($0.0, $0.3, ["day": $0.1, "progress_percent": $0.2]) }
    }

    /// What the website says about a book: description, genres, year, pages.
    static func bookDetails(_ bookId: String) -> [String: Any]? {
        let known: [(UUID, String, [(String, String)], Int, Int, Int?)] = [
            (lantern, "On an island the charts leave unnamed, a lighthouse keeper's daughter inherits a lamp that will not stay lit and a logbook written in three hands. To keep the light burning through one long winter she has to learn who kept it before her, and what they were signalling to.\n\nA slow-burning mystery about weather, work and the stories small places tell about themselves.",
             [("fantasy", "Fantasy"), ("mystery", "Mystery")], 2021, 384, nil),
            (pines, "A forester returns to the valley she left at seventeen to find the pines dying from the inside and her brother missing. Told over nine days, Hollow Pines is a taut literary thriller about what families bury and what grows over it.",
             [("thriller", "Thriller"), ("literary-fiction", "Literary fiction")], 2019, 296, 9 * 3600 + 14 * 60),
            (tide, "Part almanac, part memoir, part ghost story: a year on a tidal river, told month by month by the last ferryman to work it.",
             [("nature", "Nature"), ("memoir", "Memoir")], 2023, 248, nil),
            (orchard, "Three sisters, one failing orchard and a glasshouse nobody remembers building.",
             [("literary-fiction", "Literary fiction")], 2022, 412, 11 * 3600 + 20 * 60),
            // Several paragraphs, for the whole of it opened (`book-summary`).
            (ember, "Every autumn the hills above Carrow burn, and every autumn the same nine people climb up to meet the fire.\n\nThis year there are eight. Wren Aldous has led the crew for two decades and has never lost anyone to the smoke, until the morning her oldest friend walks into it and does not come back. The county calls it an accident. His notebook, left open on her kitchen table, calls it something else.\n\nWith three weeks left in the season and the wind turning, Wren has to hold together a crew that no longer trusts her, train the newcomer nobody asked for, and follow a trail of small fires that somebody has been setting for years.\n\nTold in short, bright chapters, one for each day of the burn, this is a story about work that is never finished, the towns that depend on it, and what people owe the ones who stand between them and the hill.\n\nIt is also, in the end, a love story, though nobody in it would thank you for saying so.",
             [("literary-fiction", "Literary fiction")], 2024, 318, nil),
        ]
        guard let row = known.first(where: { s($0.0) == bookId.lowercased() }) else {
            return ["description": NSNull(), "descriptionSource": NSNull(), "genres": [Any](), "publishedYear": NSNull(), "pageCount": NSNull(), "audioSeconds": NSNull()]
        }
        return [
            "description": row.1, "descriptionSource": "open_library",
            "genres": row.2.map { ["slug": $0.0, "label": $0.1] },
            "publishedYear": row.3, "pageCount": row.4, "audioSeconds": row.5 ?? NSNull(),
            "awards": row.0 != pines ? [Any]() : [
                ["text": "Won the Pulitzer Prize for Fiction, 2020", "won": true, "award": "pulitzer", "name": "Pulitzer Prize", "category": "fiction", "year": 2020],
                ["text": "Shortlisted for the Booker Prize, 2019", "won": false, "award": "booker", "name": "Booker Prize", "category": "fiction", "year": 2019],
            ],
        ]
    }

    static func bookRatings(_ bookId: String) -> [String: Any] {
        switch bookId.lowercased() {
        case s(lantern), s(pines):
            return [
                "bookWorms": ["ratingsCount": 14, "average": 4.3, "readers": 31, "moods": ["mysterious", "reflective"], "pace": "medium"],
                "openLibrary": ["average": 3.9, "count": 12_431, "wantToRead": 5210, "url": "https://openlibrary.org"],
                "google": NSNull(),
            ]
        case s(tide):
            return ["bookWorms": ["ratingsCount": 2, "average": NSNull(), "readers": 2, "moods": [String](), "pace": NSNull()],
                    "openLibrary": ["average": 4.1, "count": 843, "wantToRead": 310, "url": "https://openlibrary.org"], "google": NSNull()]
        default:
            return ["bookWorms": NSNull(), "openLibrary": NSNull(), "google": NSNull()]
        }
    }

    /// The ways to give a friend any book. The menu offers it only with `-copyStorefront USA`.
    static func bookGift() -> [String: Any] {
        func choice(_ id: String, _ kind: String, _ store: String, _ monogram: String, _ detail: String) -> [String: Any] {
            ["id": id, "kind": kind, "store": store, "monogram": monogram, "detail": detail, "url": "https://example.com/\(id)", "referral": false]
        }
        return [
            "choices": [
                choice("bookshop", "Print book", "Bookshop.org", "B", "Your message is printed on the packing slip"),
                choice("libro_fm", "Audiobook", "Libro.fm", "L", "Choose “Send as gift” and pick the day it's emailed"),
                choice("kindle", "Ebook", "Kindle", "Ki", "Choose “Buy for others” and enter Priya's email"),
            ],
            "footnote": "Priya isn't told you looked. You buy from the store. Book Worms may earn a small commission if you buy or sign up through these links. The price is the same for you.",
        ]
    }

    /// "Get a copy" for every book, off unless asked for with `-copyFixture free|drmfree|check`
    /// (the website's screenshots don't show stores). Add `-copyStorefront USA` to see the
    /// shops; without it the harness behaves like a phone outside the US App Store.
    static func getACopy() -> [String: Any]? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-copyFixture"), i + 1 < args.count else { return nil }
        func link(_ id: String, _ name: String, _ monogram: String, _ detail: String, _ tag: String, _ label: String) -> [String: Any] {
            let tone = tag == "check" ? "warn" : tag == "locked" || tag == "library" ? "plain" : "good"
            return ["id": id, "name": name, "monogram": monogram, "detail": detail, "url": "https://example.com/\(id)",
                    "tag": tag, "tagLabel": label, "tagTone": tone, "allowedEverywhere": id == "apple_books"]
        }
        let apps: [String: Any] = [
            "key": "apps", "title": "Popular stores", "purchase": true,
            "note": ["tone": "plain", "lead": NSNull(), "purchase": true,
                     "text": "These stores lock books to their own apps, so they won't open in Book Worms. Read or listen there and log your progress here."],
            "links": [
                link("kindle", "Kindle", "Ki", "Read in the Kindle app", "locked", "Has DRM"),
                link("audible", "Audible", "Au", "Listen in the Audible app", "locked", "Has DRM"),
                link("apple_books", "Apple Books", "AB", "Read in Apple Books", "locked", "Has DRM"),
            ],
        ]
        let library: [String: Any] = [
            "key": "library", "title": "Borrow from your library", "purchase": false,
            "note": ["tone": "plain", "lead": NSNull(), "purchase": false,
                     "text": "Read or listen in the library's app and log your progress here."],
            "links": [
                link("libby", "Libby", "Li", "Searches OverDrive's site", "library", "Library card"),
                link("hoopla", "hoopla", "h", "If your library offers hoopla", "library", "Library card"),
            ],
        ]
        let sure = args[i + 1] == "drmfree"
        let ebookTag = sure ? ("usually_drm_free", "Usually DRM-free") : ("check", "Check store")
        let unsure: [String: Any] = [
            "tone": "warn", "lead": NSNull(), "purchase": true,
            "text": "Many ebooks are locked to the store's app. Look for “DRM-free” on the store page before buying if you want to read it here.",
        ]
        let ebooks: [String: Any] = [
            "key": "ebook", "title": "Ebook", "purchase": true,
            "note": args[i + 1] == "check" ? unsure : NSNull(),
            "links": [
                link("bookshop", "Bookshop.org", "B", "Supports local bookshops", ebookTag.0, ebookTag.1),
                link("kobo", "Kobo", "K", sure ? "Download the EPUB after buying" : "Biggest catalog", ebookTag.0, ebookTag.1),
                link("ebooks_com", "eBooks.com", "e", "Labels DRM-free clearly", ebookTag.0, ebookTag.1),
            ],
        ]
        let audiobooks: [String: Any] = [
            "key": "audiobook", "title": "Audiobook", "purchase": true, "note": NSNull(),
            "links": [link("libro_fm", "Libro.fm", "L", "Every audiobook is DRM-free", "drm_free", "DRM-free")],
        ]
        let footnote = "Bought a DRM‑free ebook? Download the file on your iPhone, then import it with the + in your Library. Book Worms doesn't sell books; you buy from the store."
        switch args[i + 1] {
        case "free":
            let free: [String: Any] = [
                "key": "free", "title": "Also free", "purchase": false, "note": NSNull(),
                "links": [
                    link("standard_ebooks", "Standard Ebooks", "SE", "Ebook · nicer edition", "free", "Free"),
                    link("librivox", "LibriVox", "LV", "Audiobook · read by volunteers", "free", "Free"),
                ],
            ]
            return [
                "note": ["tone": "good", "lead": "Free to read.", "text": "This book is in the public domain in the US.", "purchase": false],
                "freeEbook": [
                    "source": "gutenberg", "name": "Project Gutenberg",
                    "pageUrl": "https://www.gutenberg.org/ebooks/84",
                    "catalogUrl": "https://www.gutenberg.org/ebooks/84.opds",
                ],
                "groups": [free, library, ebooks, audiobooks, apps], "foldPurchases": true, "purchaseFootnote": footnote,
            ]
        case "drmfree":
            return [
                "note": ["tone": "good", "lead": "Usually works in Book Worms.", "purchase": true,
                         "text": "Tor sells its ebooks without DRM. Check the store page says DRM-free before you buy."],
                "freeEbook": NSNull(), "groups": [library, ebooks, audiobooks, apps], "foldPurchases": false, "purchaseFootnote": footnote,
            ]
        default:
            return ["note": NSNull(), "freeEbook": NSNull(), "groups": [library, audiobooks, ebooks, apps], "foldPurchases": false, "purchaseFootnote": footnote]
        }
    }

    static func achievementBoard() -> [[String: Any]] {
        let rows: [(String, String, [Int], Bool, Double, [Int], Double?)] = [
            ("bookworm", "milestones", [1, 10, 25, 50, 100], false, 133, [1, 2, 3, 4, 5], 60 * 24 * 40),
            ("page_turner", "milestones", [1000, 10000, 50000], false, 41200, [1, 2], 60 * 24 * 90),
            ("on_a_roll", "milestones", [3, 7, 30, 100], false, 12, [1, 2], 60 * 24 * 5),
            ("ring_closer", "milestones", [1, 7, 30, 100], false, 44, [1, 2, 3], 60 * 24 * 2),
            ("goal_getter", "milestones", [1], true, 0, [2024, 2025], 60 * 24 * 300),
            ("read_and_listen", "range", [1], false, 1, [1], 60 * 24 * 20),
            ("every_which_way", "range", [1], false, 2, [], nil),
            ("doorstopper", "range", [1], false, 0, [], nil),
            ("night_owl", "hidden", [1], false, 1, [1], 60 * 24 * 12),
            ("critic", "milestones", [1, 10, 50], false, 8, [1], 60 * 24 * 70),
        ]
        return rows.enumerated().map { i, r in
            [
                "key": r.0, "category": r.1, "position": i, "thresholds": r.2, "yearly": r.3, "hidden": r.1 == "hidden",
                "value": r.4, "levels": r.5, "earned_at": r.6.map { ago(minutes: $0) } ?? NSNull(), "pinned": r.0 == "on_a_roll",
            ]
        }
    }


    /// Counts that stand for a fuller shelf than the fixtures list (books finished this year).
    static func headCount(table: String, items: [URLQueryItem]) -> Int? {
        table == "user_books" && items.contains { $0.name == "status" && $0.value == "eq.finished" } ? 27 : nil
    }

    // MARK: Website API

    static func web(path: String, items: [URLQueryItem], method: String) -> Any? {
        switch path {
        case "/api/v1/stats": return stats()
        case "/api/v1/history": return history(items.first { $0.name == "month" }?.value)
        case "/api/v1/whats-new": return ["items": [Any]()]
        case "/api/v1/stacks": return ["names": Showcase.spines ? [s(spineStack): "Hyperion Cantos"] : [:]]
        case "/api/v1/spine-colors": return ["palettes": Showcase.spines ? spinePalettes() : [:], "pending": 0] as [String: Any]
        case "/api/v1/month-wrap": return monthWraps()
        case "/api/v1/books/free": return ["results": freeSearch(items.first { $0.name == "q" }?.value ?? "")]
        case "/api/v1/clubs/\(s(club).lowercased())/library": return method == "POST" ? ["ok": true] : nil
        case "/api/v1/books/search": return ["results": bookSearch(items.first { $0.name == "q" }?.value ?? "")]
        // Library > Discover with nothing to suggest, filtered or not, or `-showcaseHome
        // suggestions` for a few. (Home's quick rows aren't answered.)
        case "/api/v1/discover":
            if items.contains(where: { $0.name == "quick" }) { return nil }
            return ["rows": Showcase.homeState.contains("suggestions") ? suggestionRows() : [Any]()]
        case "/api/v1/numbers":
            return numbers(scope: items.first { $0.name == "scope" }?.value, teaser: items.contains { $0.name == "part" && $0.value == "teaser" })
        case "/api/v1/awards": return ["awards": awardSummaries()]
        case "/api/v1/awards/pulitzer": return awardPage(winners: items.first { $0.name == "view" }?.value == "winners")
        case "/api/v1/authors/search":
            let q = items.first { $0.name == "q" }?.value ?? ""
            return ["results": SearchMatch.best(authors, limit: 8) { SearchMatch.score(q, title: $0.name) }.map(authorJSON)]
        case "/api/v1/series/search": return ["results": seriesSearch(items.first { $0.name == "q" }?.value ?? "")]
        case "/api/v1/series/books": return ["author": "Ines Calder", "books": mapmakerBooks()] as [String: Any]
        case "/api/v1/authors/books":
            // `-showcaseHome noauthor`: the catalog is down.
            if Showcase.homeState.contains("noauthor") { return nil }
            return authorPage(items.first { $0.name == "name" }?.value ?? "")
        // Two favorites with a photo (the drawn one), the others without.
        case "/api/v1/authors/portraits":
            let named = items.filter { $0.name == "name" }.compactMap(\.value)
            let photo: Any = Showcase.covers ? "https://showcase.invalid/showcase-covers/author.jpg" : NSNull()
            return ["portraits": Dictionary(uniqueKeysWithValues: named.map { ($0, ["Mara Lindqvist", "Suri Venkat"].contains($0) ? photo : NSNull()) })]
        case "/api/v1/authors/favorite": return ["favorite": true]
        case "/api/v1/comics/search":
            // `-showcaseHome nocomics`: the comic database isn't answering.
            if Showcase.homeState.contains("nocomics") { return nil }
            let q = items.first { $0.name == "q" }?.value ?? ""
            return ["series": SearchMatch.best(comics, limit: 10) { SearchMatch.score(q, title: $0.name) }.map(comicJSON), "issues": [Any]()] as [String: Any]
        default:
            if path.hasPrefix("/api/v1/comics/series/"), let series = comics.first(where: { path.hasSuffix("/\($0.id)") }) {
                return ["issues": (1 ... min(series.count, 20)).map { comicIssue(series, $0) }, "hasMore": series.count > 20, "inTrades": [String: String]()] as [String: Any]
            }
            if path.hasPrefix("/api/v1/clubs/"), path.hasSuffix("/wishlists") { return clubWishlistPage() }
            // /api/v1/books/<id>/details, /ratings, /copies and /gift, for the book page and "Give to …".
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count == 5, parts[2] == "books" else { return nil }
            if parts[4] == "details" { return bookDetails(parts[3]) }
            if parts[4] == "ratings" { return bookRatings(parts[3]) }
            if parts[4] == "gift" { return ["gift": bookGift()] }
            if parts[4] == "copies" { return ["card": (getACopy() as Any?) ?? NSNull()] }
            return nil
        }
    }

    /// The catalog's answer to a book search: the fixture books plus a few made-up ones, matched
    /// the way the Search tab matches a library. Books on Sam's shelf carry their status.
    static func bookSearch(_ query: String) -> [[String: Any]] {
        SearchMatch.best(catalog, limit: 12) { SearchMatch.score(query, title: $0.title, others: [$0.author]) }.map(candidate)
    }

    /// "Add a free book": the shelf's own books and a few more. With no words, the ones not on it yet.
    static func freeSearch(_ query: String) -> [[String: Any]] {
        let more: [(title: String, author: String, year: Int, ebook: Bool, audiobook: Bool)] = [
            ("The Adventures of Sherlock Holmes", "Arthur Conan Doyle", 1892, true, true), ("Jane Eyre", "Charlotte Brontë", 1847, true, true),
            ("Treasure Island", "Robert Louis Stevenson", 1883, true, true), ("The Secret Garden", "Frances Hodgson Burnett", 1911, false, true),
            ("Little Women", "Louisa May Alcott", 1868, true, true), ("The Picture of Dorian Gray", "Oscar Wilde", 1890, true, false),
        ]
        func row(_ title: String, _ author: String, _ year: Int, _ ebook: Bool, _ audiobook: Bool, _ book: UUID?) -> [String: Any] {
            [
                "bookId": book.map(s) ?? NSNull(), "title": title, "authors": [author], "coverUrl": NSNull(), "publishedYear": year,
                "ebook": ebook, "audiobook": audiobook, "inLibrary": book != nil,
                "candidate": book == nil ? candidate((title, author, year, nil, 0)) as Any : NSNull(),
            ]
        }
        let new = more.map { row($0.title, $0.author, $0.year, $0.ebook, $0.audiobook, nil) }
        if query.isEmpty { return new }
        let all = freeBooks.map { row($0.title, $0.author, $0.year, $0.ebook != nil, $0.audiobook != nil, $0.id) } + new
        return SearchMatch.best(all, limit: 12) { SearchMatch.score(query, title: $0["title"] as? String ?? "", others: [($0["authors"] as? [String])?.first]) }
    }

    typealias CatalogBook = (title: String, author: String, year: Int, shelf: String?, known: Int)

    private static let catalog: [CatalogBook] = {
        let shelved: [UUID: String] = [lantern: "reading", orchard: "reading", rivers: "want_to_read", ember: "want_to_read", pines: "finished", salt: "finished"]
        let mine: [CatalogBook] = books.map { b in
            (b.1, b.2, 2021, shelved[b.0], b.0 == tide ? 2 : 0)
        }
        return mine + [
            ("The Thirteenth Tide", "Noor Haddad", 2019, nil, 0), ("Thistle and Thorn", "Mae Thornton", 2023, nil, 1),
            ("Marrow and Moss", "Mae Thornton", 2020, nil, 0), ("The Mapmaker's Daughter", "Ines Calder", 2017, nil, 3),
            ("Margins", "Theo Vance", 2024, nil, 0), ("Madder Lake", "June Hartley", 2018, nil, 0),
        ]
    }()

    /// The club's wishlists under the overlaps: two that suit Sam, then Priya's list and Leo's.
    private static func clubWishlistPage() -> [String: Any] {
        func wish(_ title: String, reason: String = "", social: String? = nil) -> [String: Any]? {
            catalog.first { $0.title == title }.map {
                [
                    "key": "tx:\(title)", "candidate": candidate($0), "reason": reason, "people": [Any](), "rating": NSNull(),
                    "pages": 320, "moods": [Any](), "genres": ["mystery"], "social": social ?? NSNull(),
                ]
            }
        }
        let privacy = "The club sees what's on it, as they can in your library. Private books never show."
        guard sociable else { return ["rows": [Any](), "note": NSNull(), "privacy": privacy] }
        let calder = "By Ines Calder. You want to read A Map of Quiet Rivers too"
        let tide = "Lighthouses and small towns, like The Lantern Keeper"
        let suits: [[String: Any]?] = [
            wish("The Mapmaker's Daughter", reason: calder, social: "Priya and Leo want to read it"),
            wish("The Thirteenth Tide", reason: tide, social: "Priya wants to read it"),
        ]
        let priyas: [[String: Any]?] = [
            wish("Margins"), wish("The Mapmaker's Daughter", reason: calder, social: "Leo wants it too"),
            wish("The Thirteenth Tide", reason: tide), wish("Thistle and Thorn", social: "Nominated for the next book"),
        ]
        let leos: [[String: Any]?] = [
            wish("Madder Lake"), wish("The Mapmaker's Daughter", reason: calder, social: "Priya wants it too"), wish("Marrow and Moss"),
        ]
        func row(_ id: String, _ title: String, _ note: String?, _ items: [[String: Any]?]) -> [String: Any] {
            ["id": id, "title": title, "note": note ?? NSNull(), "items": items.compactMap { $0 }]
        }
        let rows = [
            row("wishes", "You might like these", "From the others' lists, going by what you've read", suits),
            row("member", "Priya wants to read", "And 2 already in your library", priyas),
            row("member", "Leo wants to read", nil, leos),
        ]
        return ["rows": rows, "note": NSNull(), "privacy": privacy]
    }

    /// Discover's rows: the big cards, then a row of small ones. Books Sam doesn't have.
    private static func suggestionRows() -> [[String: Any]] {
        let unread: [CatalogBook] = catalog.filter { $0.shelf == nil }
        let new = unread.dropLast().map { b -> [String: Any] in
            [
                "key": "tx:\(b.title)", "candidate": candidate(b), "reason": "Because you loved The Lantern Keeper",
                "pages": 412, "moods": ["dark", "tense"], "genres": ["mystery"], "social": "Priya wants to read it",
            ]
        }
        // Sam's own books among them: an award's list leaves nobody out. None is in the rows above
        // as well, since turning one down there leaves it on the award's list.
        var honored: [CatalogBook] = catalog.filter { $0.shelf == "finished" }
        honored += catalog.filter { $0.shelf == "reading" }
        honored += unread.suffix(1)
        return [
            ["id": "picked", "title": "Picked for you", "items": Array(new.prefix(3))],
            ["id": "loved", "title": "Because you loved The Lantern Keeper", "items": Array(new.dropFirst(3))],
            [
                "id": "awards", "title": "Award winners", "note": "The latest winners and nominees",
                "items": honored.enumerated().map { awardBook($1, "\($0 == 0 ? "Won" : "Finalist for") the Pulitzer, 2026") },
            ],
        ]
    }

    /// Made-up winners: the sample library's books are made up too.
    private static func awardBook(_ b: CatalogBook, _ reason: String) -> [String: Any] {
        [
            "key": "tx:\(b.title)", "candidate": candidate(b), "reason": reason, "pages": 320, "genres": ["literary-fiction"],
            "onShelf": b.shelf == "want_to_read", "shelf": b.shelf ?? NSNull(), "whole": true,
            "runnerUp": reason.hasPrefix("Finalist"),
        ]
    }

    private static func awardSummaries() -> [[String: Any]] {
        func award(_ slug: String, _ name: String, _ about: String, _ group: String, _ at: Int, _ read: Int, _ total: Int) -> [String: Any] {
            ["slug": slug, "name": name, "about": about, "group": group, "latest": ["year": 2026, "item": awardBook(catalog[at % catalog.count], "")] as [String: Any], "read": read, "total": total]
        }
        let books = "Fiction and nonfiction", fantasy = "Science fiction, fantasy and horror"
        return [
            award("pulitzer", "Pulitzer Prize", "American writing at its best, chosen every spring since 1917.", books, 4, 3, 98),
            award("national-book-award", "National Book Award", "The best American books of the year, picked by writers since 1950.", books, 7, 0, 160),
            award("booker", "Booker Prize", "The best novel in English published in the UK or Ireland, since 1969.", books, 8, 1, 59),
            award("hugo", "Hugo Award", "The best science fiction or fantasy novel, voted by fans since 1953.", fantasy, 9, 5, 73),
            award("nebula", "Nebula Award", "The best science fiction or fantasy novel, voted by fellow writers since 1965.", fantasy, 10, 0, 60),
        ]
    }

    private static func awardPage(winners: Bool) -> [String: Any] {
        let years = Array(stride(from: 2026, through: 2020, by: -1))
        func year(_ y: Int) -> [String: Any] {
            let books = (0 ..< 4).map { catalog[(2026 - y + $0 * 3) % catalog.count] }
            let gone = y == 2023
            return [
                "id": "award", "title": String(y), "note": gone ? "No prize was given this year" as Any : NSNull(),
                "items": books.enumerated().map { awardBook($1, $0 == 0 && !gone ? "Winner" : "Finalist") },
            ]
        }
        let decade: [String: Any] = ["id": "award", "title": "2020s", "note": NSNull(), "items": years.map { awardBook(catalog[2026 - $0], String($0)) }]
        return [
            "name": "Pulitzer Prize", "about": "American writing at its best, chosen every spring since 1917.", "site": "https://www.pulitzer.org",
            "category": "fiction", "view": winners ? "winners" : "years", "decade": 2020,
            "categories": [["slug": "fiction", "name": "Fiction"], ["slug": "history", "name": "History"], ["slug": "poetry", "name": "Poetry"]],
            "decades": Array(stride(from: 2020, through: 1910, by: -10)), "read": 3, "total": 98,
            "rows": winners ? [decade] : years.map(year),
        ]
    }

    private static func candidate(_ b: CatalogBook) -> [String: Any] {
        [
            "title": b.title, "subtitle": NSNull(), "authors": [b.author], "coverUrl": NSNull(), "publishedYear": b.year,
            "pageCount": 320, "isbn13": NSNull(), "openLibraryId": "OL-\(b.title.hashValue)", "googleBooksId": NSNull(),
            "shelf": b.shelf ?? NSNull(), "knownReaders": b.known,
        ]
    }

    /// The catalog's authors, all made up. Ines Calder has a photo (drawn, with `-showcaseCovers`).
    private static let authors: [(name: String, years: String?, work: String?)] = [
        ("Ines Calder", "1971–", "The Mapmaker's Daughter"), ("Mara Ellison", "1984–", "The Lantern Keeper"),
        ("Theo Vance", "1968–", "The Glass Orchard"), ("Mae Thornton", "1902–1988", "Marrow and Moss"),
        ("Marcus Thorne", "1931–2004", "The Long Orchard"), ("Marguerite Vale", nil, "Salt Hours"),
        ("Noor Haddad", "1979–", "The Tidewater Almanac"), ("June Hartley", nil, "Madder Lake"),
    ]

    private static func authorJSON(_ a: (name: String, years: String?, work: String?)) -> [String: Any] {
        [
            "name": a.name, "openLibraryKey": "OL\(a.name.count)A", "years": a.years ?? NSNull(), "topWork": a.work ?? NSNull(),
            "photoUrl": Showcase.covers && a.name == "Ines Calder" ? "https://showcase.invalid/showcase-covers/author.jpg" as Any : NSNull(),
        ]
    }

    private typealias Comic = (id: String, name: String, publisher: String, began: Int, ended: Int?, count: Int)

    /// The comic database's series, all made up.
    private static let comics: [Comic] = [
        ("901", "Marrowgate", "Lantern Press", 2019, 2022, 24), ("902", "Marooned Sky", "Northlight Comics", 2021, nil, 14),
        ("903", "Marigold & Moth", "Lantern Press", 2016, 2018, 12), ("904", "The Marsh Kings", "Harbor House", 2023, nil, 6),
        ("905", "The Thistle Crown", "Northlight Comics", 2020, 2021, 8),
    ]

    private static func comicJSON(_ c: Comic) -> [String: Any] {
        [
            "metronSeriesId": c.id, "name": c.name, "publisher": c.publisher, "yearBegan": c.began, "yearEnd": c.ended ?? NSNull(),
            "issueCount": c.count, "kind": "issue", "seriesType": NSNull(),
        ]
    }

    private static func comicIssue(_ c: Comic, _ n: Int) -> [String: Any] {
        [
            "metronId": "\(c.id)\(n)", "metronSeriesId": c.id, "seriesName": c.name, "number": String(n), "position": Double(n),
            "title": "\(c.name) #\(n)", "coverUrl": NSNull(), "publishedYear": c.began, "storeDate": NSNull(), "kind": "issue",
        ]
    }

    /// Two months for the monthly wrap's picker: a full one and a quiet one.
    static func monthWraps() -> [String: Any] {
        func line(_ stat: String, _ name: String, _ text: String) -> [String: Any] { ["stat": stat, "name": name, "text": text] }
        return ["months": [
            ["month": "2026-12", "title": "December 2026", "hasCovers": true, "stats": [
                line("books", "Books finished", "4 books finished"),
                line("pages", "Pages read", "1,240 pages read"),
                line("hours", "Time listened", "6h 15m listened"),
                line("days", "Days read", "21 days read"),
                line("streak", "Longest streak", "9 days in a row"),
                line("best_day", "Biggest day", "148 pages on Dec 12"),
                line("top_rated", "Top rated book", "Top rated: The Lantern Keeper"),
            ]] as [String: Any],
            ["month": "2026-10", "title": "October 2026", "hasCovers": false, "stats": [
                line("pages", "Pages read", "212 pages read"),
                line("days", "Days read", "5 days read"),
                line("best_day", "Biggest day", "64 pages on Oct 3"),
            ]] as [String: Any],
        ]]
    }

    /// The books in numbers: the website's own answer for the sample reader (ShowcaseNumbers), for
    /// the year asked for or the newest, with the made-up covers where a book has one. The short
    /// card (`part=teaser`) is the same answer's few lines.
    static func numbers(scope: String?, teaser: Bool) -> Any? {
        guard let text = ShowcaseNumbers.answers[scope ?? ShowcaseNumbers.year] ?? ShowcaseNumbers.answers[ShowcaseNumbers.year],
              var answer = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        if teaser { return ["teaser": answer["teaser"] ?? NSNull(), "datesShown": answer["datesShown"] ?? true] }
        if Showcase.covers, var numbers = answer["numbers"] as? [String: Any], let library = numbers["library"] as? [String: [String: Any]] {
            numbers["library"] = library.mapValues { book -> [String: Any] in
                guard let id = book["id"] as? String, coverArt[id] != nil else { return book }
                return book.merging(["coverUrl": "https://showcase.invalid/showcase-covers/\(id).jpg"]) { _, new in new }
            }
            answer["numbers"] = numbers
        }
        return answer
    }

    static func stats() -> [String: Any] {
        let pages = [32, 18, 41, 0, 27, 35, 22]
        // 18 weeks ending today, with a steady habit and the odd day off.
        let heatmap: [[[String: Any]]] = (0..<18).map { week in
            (0..<7).map { weekday in
                let offset = (week - 17) * 7 + (weekday - 6)
                let seed = (week * 7 + weekday) * 37 % 11
                let level = seed < 2 ? 0 : seed < 5 ? 1 : seed < 8 ? 2 : seed < 10 ? 3 : 4
                return ["date": day(offset), "level": level, "day": NSNull(), "future": false]
            }
        }
        let week = pages.enumerated().map { i, p in
            ["date": day(i - 6), "pages": p, "seconds": i == 3 ? 2400 : 0, "percent": Double(p) / 4] as [String: Any]
        }
        return [
            "timeZone": TimeZone.current.identifier, "today": day(0),
            "streaks": ["current": 12, "longest": 31, "atRisk": false],
            "thisWeek": ["pages": 175, "seconds": 2400, "activeDays": 6],
            "lastSevenDays": week,
            "year": ["year": Calendar.current.component(.year, from: Date()), "pages": 9120, "seconds": 162_000, "activeDays": 214,
                     "booksFinished": isNewYear ? 0 : 27, "issuesFinished": 0, "finishedPages": 8400, "finishedSeconds": 90000,
                     "finishedByMonth": isNewYear ? Array(repeating: 0, count: 12) : [2, 3, 2, 3, 2, 2, 3, 2, 2, 3, 2, 1], "didNotFinish": 1],
            "heatmap": heatmap,
            "allTime": ["pages": 41_200, "seconds": 520_000, "activeDays": 812, "booksFinished": 133, "issuesFinished": 0],
            "hasActivity": true,
            // `goal` is the books goal alone, as servers from before goals had units send it.
            "goal": Showcase.goalUnit == .books && !asksForGoal ? yearGoal as Any : NSNull(),
            "yearGoal": asksForGoal ? NSNull() : yearGoal as Any,
            // `-showcaseHome newyear`: no goal yet, so Home asks for one. Once set, it stops.
            "goalPrompt": asksForGoal ? (UpcomingGoal.year(on: day(0)) ?? Calendar.current.component(.year, from: Date())) as Any : NSNull(),
            "finishedLastYear": isNewYear ? 18 as Any : NSNull(),
            // As the server sends it: next year's goal on offer in December, none set yet.
            "upcomingGoal": UpcomingGoal.year(on: day(0)).map { ["year": $0, "goal": NSNull()] as [String: Any] } as Any? ?? NSNull(),
            "weekDaysGoal": 5,
            "estimates": [
                s(eLantern): ["remaining": "4 h 10 min", "percentPerDay": 4.2, "daysLeft": 14, "finishDate": day(14)],
                s(eOrchard): ["remaining": "4 h 12 min", "percentPerDay": 5.0, "daysLeft": 8, "finishDate": day(8)],
            ],
            "rings": [
                ["key": "today", "label": "Today", "value": 22, "target": 30, "fraction": 0.73, "closed": false, "caption": "22 of 30 pages"],
                ["key": "week", "label": "This week", "value": 6, "target": 5, "fraction": 1.0, "closed": true, "caption": "6 days"],
                ["key": "streak", "label": "Streak", "value": 12, "target": 14, "fraction": 0.86, "closed": false, "caption": "12 days"],
            ],
            "dailyGoal": 30,
            // Your own date, and the audiobook's from the club's schedule.
            "finishGoals": [
                ["userBookId": s(eOrchard), "bookId": s(orchard), "finishBy": day(8), "remind": false, "club": ["id": s(club), "name": "Thursday Night Readers"]],
                ["userBookId": s(eLantern), "bookId": s(lantern), "finishBy": day(17), "remind": true, "club": NSNull()],
            ],
            "shelfGoals": [["shelfId": s(id(902)), "finishBy": day(60)]],
            "paceGoal": ["unit": "pages", "from": 18, "target": 22, "endsOn": day(38)],
            "weekAverages": [
                ["endsOn": day(-21), "pages": 15, "minutes": 18], ["endsOn": day(-14), "pages": 17, "minutes": 22],
                ["endsOn": day(-7), "pages": 19, "minutes": 24], ["endsOn": day(0), "pages": 21, "minutes": 25],
            ],
            "dailyAverage": ["pages": 21, "minutes": 25],
        ]
    }

    /// Log entries deleted on the reading history this run: a reload leaves them out, as the website's would.
    nonisolated(unsafe) static var deletedEntries: Set<Int> = []

    /// A month of the reading history as /api/v1/history sends it (`asked` is YYYY-MM or a day
    /// in it): a steady habit with the odd day off, a second book on the bigger days, today's
    /// two sittings (the entries on The Lantern Keeper's own log) and a day marked as read.
    static func history(_ asked: String?) -> [String: Any] {
        let today = day(0)
        let thisMonth = String(today.prefix(7))
        let month = asked.map { String($0.prefix(7)) }.flatMap { $0.count == 7 && $0 <= thisMonth ? $0 : nil } ?? thisMonth
        func at(_ date: String, _ hour: Int, _ minute: Int) -> String {
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian)
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm"
            return iso(f.date(from: String(format: "%@ %02d:%02d", date, hour, minute)) ?? Date())
        }
        func entry(_ n: Int, _ date: String, _ hour: Int, _ minute: Int, page: Int? = nil, previous: Int? = nil, seconds: Int? = nil,
                   percent: Double, chapter: String? = nil, note: String? = nil, timeRead: Int? = nil) -> [String: Any]? {
            deletedEntries.contains(n) ? nil : [
                "id": n, "format": seconds == nil ? "ebook" : "audiobook", "percent": percent, "page": page ?? NSNull(),
                "position_seconds": seconds ?? NSNull(), "chapter_label": chapter ?? NSNull(), "note": note ?? NSNull(),
                "created_at": at(date, hour, minute), "minutes": timeRead ?? NSNull(), "previous_page": previous ?? NSNull(),
            ]
        }
        func read(_ entryId: UUID, _ bookId: UUID, _ summary: String, _ entries: [[String: Any]?]) -> [String: Any]? {
            let kept = entries.compactMap { $0 }
            guard !kept.isEmpty, let book = books.first(where: { $0.0 == bookId }) else { return nil }
            return [
                "userBookId": s(entryId), "bookId": s(bookId), "title": book.1, "summary": summary, "entries": kept,
                "coverUrl": Showcase.covers ? "https://showcase.invalid/showcase-covers/\(s(bookId)).jpg" as Any : NSNull(),
            ]
        }
        var days: [[String: Any]] = []
        var pages = 0, listened = 0, active = 0
        for date in HistoryCalendar.weeks(of: month).joined().compactMap({ $0 }) where date <= today {
            let n = Int(date.suffix(2)) ?? 1
            let seed = (n * 37 + (Int(month.suffix(2)) ?? 0) * 5) % 11
            if date == today {
                // 22 pages of the book you're reading and a short listen: Stats' "22 of 30 pages" today.
                let found = [
                    read(eLantern, lantern, "22 pages · 35m read", [
                        entry(9101, date, 21, 2, page: 161, previous: 139, percent: 42, chapter: "Chapter 12", note: "The harbor master again.", timeRead: 35),
                    ]),
                    read(eOrchard, orchard, "18m listened", [entry(9151, date, 8, 52, seconds: 25_200, percent: 70, chapter: "Chapter 18")]),
                ].compactMap { $0 }
                days.append(["date": date, "level": 2, "fixed": false, "summary": "22 pages · 18m listened · 35m read", "books": found])
                pages += 22; listened += 18 * 60; active += 1
            } else if date == day(-2) {
                days.append(["date": date, "level": 0, "fixed": true, "summary": "Marked as read to keep your streak", "books": [Any]()])
            } else if seed >= 2 {
                let count = [8, 14, 22, 27, 34, 41, 48, 64, 72][seed - 2]
                let page = 40 + n * 3
                let listens = seed >= 8
                // What is left counts again after a delete, as on the website.
                let countedPages = deletedEntries.contains(9500 + n * 2) ? 0 : count
                let countedSeconds = !listens || deletedEntries.contains(9501 + n * 2) ? 0 : 25 * 60
                guard countedPages + countedSeconds > 0 else { continue }
                let found = [
                    read(eLantern, lantern, "\(count) pages", [
                        entry(9500 + n * 2, date, 21, 10 + n, page: page, previous: page - count, percent: Double(page) / 3.84, chapter: "Chapter \(1 + n / 3)"),
                    ]),
                    listens ? read(eOrchard, orchard, "25m listened", [entry(9501 + n * 2, date, 7, 40, seconds: 3600 + n * 900, percent: Double(10 + n * 2))]) : nil,
                ].compactMap { $0 }
                let level = countedPages < 10 ? 1 : countedPages < 30 ? 2 : countedPages < 60 ? 3 : 4
                days.append(["date": date, "level": level, "fixed": false, "summary": DateFormatting.amount(pages: countedPages, seconds: countedSeconds), "books": found])
                pages += countedPages; listened += countedSeconds; active += 1
            }
        }
        return [
            "month": month, "today": today, "firstMonth": HistoryCalendar.add(months: -3, to: thisMonth),
            "readingDays": active == 0 ? "Nothing logged this month" : "\(active) reading \(active == 1 ? "day" : "days")",
            "summary": DateFormatting.amount(pages: pages, seconds: listened),
            "days": days,
        ]
    }

    /// `-showcaseHome newyear`, until a goal is set.
    static var asksForGoal: Bool { Showcase.homeState.contains("newyear") && goalSet == nil }
    nonisolated(unsafe) static var goalSet: (unit: String, target: Int)?
    /// The first days of January: nothing finished yet.
    static var isNewYear: Bool { Showcase.homeState.contains("newyear") }

    /// The year's goal as /api/v1/stats sends it, in the unit `-showcaseGoal` picks.
    static var yearGoal: [String: Any] {
        if let goalSet {
            return ["unit": goalSet.unit, "target": goalSet.target, "finished": 0, "percent": 0, "delta": 0, "status": "on_track",
                    "perMonthNeeded": 2, "daysLeft": 363]
        }
        switch Showcase.goalUnit {
        case .books:
            return ["unit": "books", "target": 30, "finished": 27, "percent": 90, "delta": 1, "status": "ahead", "perMonthNeeded": 3, "daysLeft": 19]
        case .pages:
            return ["unit": "pages", "target": 10000, "finished": 9120, "percent": 91, "delta": -400, "status": "behind", "perMonthNeeded": 880, "daysLeft": 19]
        case .hours:
            return ["unit": "hours", "target": 40, "finished": 45, "percent": 100, "delta": 7, "status": "done", "perMonthNeeded": 0, "daysLeft": 19]
        }
    }

    static func shelfEntry(_ entryId: UUID, moods: [String] = []) -> ShelfEntry? {
        guard var row = tables()["user_books"]?.first(where: { ($0["id"] as? String) == s(entryId) }) else { return nil }
        if !moods.isEmpty { row["moods"] = moods }
        guard let data = try? JSONSerialization.data(withJSONObject: row) else { return nil }
        return try? JSONDecoder().decode(ShelfEntry.self, from: data)
    }

    // MARK: Routes

    @MainActor
    static func route(for screen: String) -> DeepLinks.Route? {
        switch screen {
        case "stats": return .stats
        case "goals": return .goals
        // Your books in numbers, on the newest year.
        case "numbers": return .notification("stats/numbers")
        // The reading history, on today; `-showcaseDay -3` opens it three days back.
        case "history": return .history(Showcase.historyDay.map(day))
        case "reader": return .book(lantern)
        // The book page: a club read in progress, a finished book, one not in the library, and one on Want to read.
        case "book": return .notification("books/\(s(lantern))")
        case "book-finished": return .notification("books/\(s(pines))")
        // A friend's review with the replies under it.
        case "review": return .notification("reviews/\(s(id(214)))")
        // A friend's shared shelf as a friend sees it, and one of Sam's own with its Sharing card.
        case "shelf": return .notification("shelves/\(s(rainyShelf))")
        case "shelf-own": return .notification("shelves/\(s(cozyShelf))")
        case "book-new": return .notification("books/\(s(tide))")
        case "book-want": return .notification("books/\(s(ember))")
        case "library": return .shelf
        // The Search tab, searching for `-showcaseSearch <words>` ("ma" without it; "none" = before typing).
        case "search": return .search(Showcase.searchWords)
        // An author with a book in the library and more in the catalog, or any other by name.
        case "author": return .author(AuthorRoute(name: Showcase.authorName))
        // A series with some of its books in the library (`-showcaseCovers -showcaseBooks 24`), or one read.
        case "series": return .series(SeriesRoute(name: "The Mapmaker Books", author: "Ines Calder"))
        // The Social tab on each half, and the You tab.
        case "social": return .clubs
        case "friends": return .friends
        case "messages": return .messages
        case "chat": return .chat(.conversation(ShowcaseChats.club))
        case "chat-friend": return .chat(.friend("anareyes"))
        case "you": return .you
        case "club": return .notification("clubs/\(s(club))")
        // A link shared from another club's vote: the join sheet with its books.
        case "join": return .join("NEXTBOOK27")
        case "discussion": return .notification("clubs/\(s(club))/books/\(s(cbLantern))")
        // A book the club has met about, with its finish times.
        case "discussion-finished": return .notification("clubs/\(s(club))/books/\(s(cbPines))")
        case "profile": return .notification("people/samlee")
        case "friend": return .notification("people/leomartins")
        case "league": return .notification("friends/league")
        case "awards": return .notification("shelf/discover/awards")
        case "award": return .notification("shelf/discover/awards/pulitzer")
        // `-showcaseHome suggestions` for something in it.
        case "discover": return .discover
        case "lending": return .notification("friends/lending")
        // These two need `-showcaseHome lending`: a friend's book you have, and your Lending shelf.
        case "book-borrowed": return .notification("books/\(s(rivers))")
        case "my-lending": return .notification("shelf?shelf=lending")
        case "borrow": return .notification("friends/lending/\(s(id(1602)))")
        case "club-books", "club-people", "club-polls", "club-goal", "club-vote", "club-wishlists", "club-library":
            return .notification("clubs/\(s(club))/\(screen.dropFirst("club-".count))")
        default: return nil
        }
    }

    // MARK: Lending

    /// `-showcaseHome lending`: Sam lends one book to Leo, is asked for another, and has one of
    /// Priya's to give back in two days. Friends' own copies are on their shelf either way.
    static var lends: Bool { Showcase.homeState.contains("lending") }

    /// Friends' copies, or only the ones of one book. A book's page shows an offer only with
    /// `-showcaseHome lending`, so its other pictures stay as they were.
    static func friendsLending(book asked: String?) -> [Any] {
        guard asked == nil || lends else { return [] }
        func copy(_ n: Int, _ owner: UUID, _ b: UUID, _ more: [String: Any] = [:]) -> [String: Any] {
            [
                "user_book_id": s(id(n)), "owner": person(owner), "book": book(b), "state": "home", "remind_days": 28, "due_on": NSNull(),
                "with_me": false, "holder": NSNull(), "percent": NSNull(), "waiting": [Any](), "my_request": NSNull(), "not_now": false,
            ].merging(more) { $1 }
        }
        let copies = [
            copy(1601, ana, ember),
            copy(1603, leo, tide, ["remind_days": 14]),
            copy(1604, priya, orchard, ["remind_days": NSNull()]),
            copy(1602, priya, lantern, [
                "state": "out", "due_on": day(16), "holder": person(ana), "percent": 34,
                "waiting": [["person": person(leo), "me": false, "asked_at": ago(minutes: 60 * 24 * 2)]],
            ]),
            copy(1605, ana, salt, ["state": "kept"]),
        ]
        return copies.filter { asked == nil || ($0["book"] as? [String: Any])?["id"] as? String == asked }
    }

    /// The ids in `eq.<id>` or `in.(<id>,<id>)`.
    private static func named(_ filter: String) -> [String] {
        let list = filter.hasPrefix("in.(") ? String(filter.dropFirst(4).dropLast()) : filter.replacingOccurrences(of: "eq.", with: "")
        return list.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased() }
    }

    /// Books stacked together, kept while the app runs. Answers with the stack.
    static func stackBooks(_ params: [String: Any], store: inout [String: [[String: Any]]]) -> String {
        let stack = (params["p_stack"] as? String)?.lowercased() ?? s(UUID())
        if store["book_stacks"]?.contains(where: { $0["id"] as? String == stack }) != true {
            store["book_stacks", default: []].append(["id": stack, "user_id": s(me), "name": params["p_name"] as? String ?? "Stack"])
        }
        let ids = (params["p_entries"] as? [String] ?? []).map { $0.lowercased() }
        for i in (store["user_books"] ?? []).indices where ids.contains((store["user_books"]![i]["id"] as? String ?? "").lowercased()) {
            store["user_books"]![i]["stack_id"] = stack
        }
        dropLoneStacks(&store)
        return stack
    }

    /// Your own order, saved: in a Library section, on the one Read shelf and inside a stack, so a
    /// book stays where it was dropped when the shelf loads again.
    private static let placeColumns = ["reorder_library": "library_position", "reorder_read_shelf": "read_position", "reorder_stack": "stack_position"]

    /// Numbers the books 1, 2, 3… as those rpcs do. False for any other rpc.
    static func reorder(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) -> Bool {
        guard let column = placeColumns[name] else { return false }
        let ids = (params["p_entries"] as? [String] ?? []).map { $0.lowercased() }
        for i in (store["user_books"] ?? []).indices {
            guard let id = store["user_books"]![i]["id"] as? String, let at = ids.firstIndex(of: id.lowercased()) else { continue }
            store["user_books"]![i][column] = at + 1
        }
        return true
    }

    /// A stack left with one book comes apart, as the database does it.
    private static func dropLoneStacks(_ store: inout [String: [[String: Any]]]) {
        for stack in (store["book_stacks"] ?? []).compactMap({ $0["id"] as? String }) {
            let books = (store["user_books"] ?? []).indices.filter { store["user_books"]![$0]["stack_id"] as? String == stack }
            guard books.count < 2 else { continue }
            for i in books { store["user_books"]![i]["stack_id"] = NSNull() }
            store["book_stacks"]?.removeAll { $0["id"] as? String == stack }
        }
    }

    /// my_lending and set_lending: your copies on the lending shelf, kept as you put them there and take them off.
    static func lending(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) -> [[String: Any]] {
        var rows = store["my_lending"] ?? (lends ? myLending : [])
        guard name == "set_lending", let copy = (params["p_user_book"] as? String)?.lowercased(),
              let mine = store["user_books"]?.first(where: { ($0["id"] as? String)?.lowercased() == copy }) else { return rows }
        let known = rows.first { $0["user_book_id"] as? String == copy }
        rows.removeAll { $0["user_book_id"] as? String == copy }
        let on = params["p_on"] as? Bool ?? false
        if on || known?["loan"] is [String: Any] {
            let new: [String: Any] = ["user_book_id": copy, "book": mine["book"] ?? NSNull(), "kept": false, "loan": NSNull(), "waiting": [Any]()]
            let choices: [String: Any] = ["on": on, "remind_days": params["p_remind_days"] ?? NSNull(), "note": params["p_note"] ?? NSNull()]
            rows.append((known ?? new).merging(choices) { $1 })
        }
        store["my_lending"] = rows
        return rows
    }

    /// An invite declined or a request answered "Not now", and Undo for both. `-showcaseHome
    /// invited`: a club invite waits.
    static func answer(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) -> Any? {
        switch name {
        // The club's next book starts, and the one it was reading ends.
        case "start_club_book":
            let next = (params["p_club_book"] as? String)?.lowercased()
            store["club_books"] = (store["club_books"] ?? []).map { row in
                if row["id"] as? String == next {
                    return row.merging(["status": "current", "started_at": ago(minutes: 0), "finish_by": params["p_finish_by"] ?? NSNull()]) { $1 }
                }
                return row["status"] as? String == "current" ? row.merging(["status": "finished"]) { $1 }.merging(readNow) { $1 } : row
            }
            return NSNull()
        // Books the club read before Book Worms go on its shelf.
        case "add_past_club_books":
            let had = Set((store["club_books"] ?? []).compactMap { ($0["book_id"] as? String)?.lowercased() })
            let row = store["clubs"]?.first ?? [:]
            let past = (params["p_books"] as? [[String: Any]] ?? []).filter { !had.contains(($0["book_id"] as? String ?? "").lowercased()) }
            store["club_books", default: []] += past.compactMap { one in
                let wanted = (one["book_id"] as? String)?.lowercased()
                guard let known = store["books"]?.first(where: { ($0["id"] as? String)?.lowercased() == wanted }) else { return nil }
                return pastBook(UUID(), known, year: one["year"] as? Int, month: one["month"] as? Int, favorite: false, club: row)
            }
            return past.count
        case "set_club_favorite":
            let chosen = (params["p_club_book"] as? String)?.lowercased(), on = params["p_on"] as? Bool == true
            store["club_books"] = (store["club_books"] ?? []).map { row in row.merging(["is_favorite": on && row["id"] as? String == chosen]) { $1 } }
            return NSNull()
        // Shelves worth sharing (ShowcaseShelves).
        case "shelf_page", "shelf_feed", "add_shelf_to_list", "save_shelf_copy", "decide_shelf_suggestion", "reorder_collection_books":
            return sharedShelves(name, params: params, store: &store)
        // A review with its replies: the sample's, the ones Sam wrote since, less the ones taken down.
        case "review_thread":
            let copy = (params["p_user_book"] as? String)?.lowercased()
            guard var review = reviewCards.first(where: { $0["id"] as? String == copy }) else { return NSNull() }
            let gone = Set((store["review_replies_gone"] ?? []).compactMap { $0["id"] as? String })
            let written = (store["review_replies"] ?? []).filter { $0["user_book_id"] as? String == copy }
            let all: [[String: Any]] = (copy == s(id(214)) ? reviewReplies : []) + written
            let replies = all.filter { !gone.contains($0["id"] as? String ?? "") }
            review["reply_count"] = replies.count
            return ["review": review, "replies": replies] as [String: Any]
        case "my_club_invites":
            return Showcase.homeState.contains("invited") && store["invite_declined"] == nil ? [[
                "id": s(id(1710)), "club_id": s(id(1711)), "club_name": "The Paper Boats", "club_description": "Short books, long walks.", "member_count": 5,
                "current_book_title": "Hollow Pines", "current_book_cover": NSNull(), "inviter_name": "Priya", "inviter_username": "priya",
            ] as [String: Any]] : [[String: Any]]()
        case "respond_to_club_invite" where params["p_accept"] as? Bool == false:
            store["invite_declined"] = [[:]]
            return s(id(1711))
        case "undo_decline_club_invite":
            store["invite_declined"] = nil
            return NSNull()
        case "answer_loan_request" where params["p_lend"] as? Bool == false:
            let loan = (params["p_loan"] as? String)?.lowercased()
            let rows = store["my_lending"] ?? (lends ? myLending : [])
            store["my_lending_before"] = rows
            store["my_lending"] = rows.map { row in
                row.merging(["waiting": (row["waiting"] as? [[String: Any]] ?? []).filter { $0["id"] as? String != loan }]) { $1 }
            }
            return NSNull()
        case "undo_loan_not_now":
            store["my_lending"] = store["my_lending_before"]
            return NSNull()
        default: return nil
        }
    }

    static var myLending: [[String: Any]] {
        [
            [
                "user_book_id": s(ePines), "book": book(pines), "on": true, "remind_days": 28, "note": "Signed, please keep the jacket on", "kept": false,
                "loan": ["id": s(id(1701)), "person": person(leo), "due_on": day(9), "asked_back": false, "percent": 62] as [String: Any],
                "waiting": [["id": s(id(1702)), "person": person(dana), "asked_at": ago(minutes: 60 * 30), "message": NSNull()]],
            ] as [String: Any],
            [
                "user_book_id": s(eSalt), "book": book(salt), "on": true, "remind_days": 14, "note": NSNull(), "kept": false, "loan": NSNull(),
                "waiting": [["id": s(id(1703)), "person": person(ana), "asked_at": ago(minutes: 60 * 5), "message": "No rush, any time after the holidays"]],
            ],
        ]
    }

    static var myBorrowing: [Any] {
        [[
            "id": s(id(1704)), "status": "lent", "user_book_id": s(id(1606)), "owner": person(priya), "book": book(rivers), "my_book_id": s(rivers),
            "due_on": day(2), "asked_back": false, "ask_back_note": NSNull(), "note": "Mind the loose page near the end",
        ] as [String: Any]]
    }

    // MARK: The club's shelf

    static var thisYear: Int { Calendar.current.component(.year, from: Date()) }

    /// When the database says the club read a book it finishes now.
    static var readNow: [String: Any] { ["read_year": thisYear, "read_month": Calendar.current.component(.month, from: Date()), "is_favorite": false] }

    static func pastBook(_ id: UUID, _ book: [String: Any], year: Int?, month: Int?, favorite: Bool, club row: [String: Any]) -> [String: Any] {
        ["id": s(id), "club_id": s(club), "status": "finished", "book_id": book["id"] ?? NSNull(), "started_at": NSNull(), "finish_by": NSNull(),
         "read_year": year as Any? ?? NSNull(), "read_month": month as Any? ?? NSNull(), "is_favorite": favorite,
         "cover_url": NSNull(), "created_at": ago(minutes: 60 * 24 * 30), "book": book, "club": row]
    }

    // MARK: Writes

    /// Finds the book by title, or adds it: the id the database would give it.
    static func upsertBook(_ title: String, authors: [String], store: inout [String: [[String: Any]]]) -> String {
        if let known = store["books"]?.first(where: { $0["title"] as? String == title })?["id"] as? String { return known }
        let new = s(UUID())
        store["books", default: []].append(["id": new, "title": title, "authors": authors, "cover_url": NSNull()])
        return new
    }

    /// shelf_undo_point and undo_shelf_move: how one of your books stood, and back to it.
    static func shelfUndo(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) -> [String: Any]? {
        guard let entry = (params["p_user_book"] as? String)?.lowercased(),
              let i = store["user_books"]?.firstIndex(where: { ($0["id"] as? String)?.lowercased() == entry }) else { return nil }
        guard let point = params["p_point"] as? [String: Any] else {
            return (store["user_books"]?[i] ?? [:]).filter { ["status", "progress_percent", "finished_on", "updated_at"].contains($0.key) }
        }
        store["user_books"]![i].merge(point) { _, was in was }
        return nil
    }

    /// move_books: each of your books to a status, answered with how it stood.
    static func moveBooks(_ params: [String: Any], store: inout [String: [[String: Any]]]) -> [[String: Any]] {
        let status = params["p_status"] as? String ?? "reading"
        return (params["p_user_books"] as? [String] ?? []).compactMap { entry -> [String: Any]? in
            guard let point = shelfUndo("shelf_undo_point", params: ["p_user_book": entry], store: &store) else { return nil }
            var change: [String: Any] = ["status": status, "updated_at": ago(minutes: 0)]
            if status == "finished" || status == "want_to_read" { change["finished_on"] = NSNull() }
            _ = shelfUndo("undo_shelf_move", params: ["p_user_book": entry, "p_point": change], store: &store)
            return ["id": entry, "point": point]
        }
    }

    /// undo_move_books: last moved, first back.
    static func undoMoves(_ params: [String: Any], store: inout [String: [[String: Any]]]) {
        for move in (params["p_moves"] as? [[String: Any]] ?? []).reversed() {
            _ = shelfUndo("undo_shelf_move", params: ["p_user_book": move["id"] ?? "", "p_point": move["point"] ?? [String: Any]()], store: &store)
        }
    }

    /// A round with your ballot and your own nominations inside it, as the club page asks for it.
    static func withMyPart(_ round: [String: Any], store: [String: [[String: Any]]]) -> [String: Any] {
        func inside(_ table: String) -> [[String: Any]] { (store[table] ?? []).filter { ($0["round_id"] as? String)?.lowercased() == (round["id"] as? String)?.lowercased() } }
        return round.merging([
            "ballots": inside("round_ballots"),
            "nominations": inside("round_nominations").filter { $0["nominated_by"] as? String == s(me) },
        ]) { _, new in new }
    }

    /// A round with every book that was in it, as the club page asks for the last one.
    static func withNominations(_ round: [String: Any], store: [String: [[String: Any]]]) -> [String: Any] {
        let books = (store["round_nominations"] ?? []).filter { ($0["round_id"] as? String)?.lowercased() == (round["id"] as? String)?.lowercased() }
        return round.merging(["nominations": books.map { ["id": $0["id"] ?? NSNull()] }]) { $1 }
    }

    /// start_, pause_ and resume_reading_timer, on the one row of `reading_timers`.
    static func timer(_ name: String, params: [String: Any], store: inout [String: [[String: Any]]]) {
        if name == "start_reading_timer" {
            guard let entry = (params["p_user_book"] as? String)?.lowercased(),
                  let shelf = store["user_books"]?.first(where: { ($0["id"] as? String)?.lowercased() == entry }) else { return }
            store["reading_timers"] = [[
                "user_id": s(me), "user_book_id": entry, "started_at": ago(minutes: 0), "paused_at": NSNull(), "paused_seconds": 0,
                "user_book": ["book_id": shelf["book_id"] ?? NSNull(), "book": shelf["book"] ?? NSNull()],
            ]]
            return
        }
        guard var row = store["reading_timers"]?.first else { return }
        let paused = (row["paused_at"] as? String).flatMap(Timestamp.date)
        if name == "pause_reading_timer", paused == nil {
            row["paused_at"] = ago(minutes: 0)
        } else if name == "resume_reading_timer", let paused {
            row["paused_seconds"] = (row["paused_seconds"] as? Int ?? 0) + Int(Date().timeIntervalSince(paused))
            row["paused_at"] = NSNull()
        }
        store["reading_timers"] = [row]
    }

    static func apply(method: String, table: String, filters: [URLQueryItem], body: Any?, store: inout [String: [[String: Any]]]) -> [[String: Any]] {
        // Replies, suggestions and notes on a shelf's own page (ShowcaseShelves).
        if let rows = shelfWrites(method: method, table: table, filters: filters, body: body, store: &store) { return rows }
        if table == "progress_events", method == "POST", let row = (body as? [String: Any]) ?? (body as? [[String: Any]])?.first,
           let entryId = row["user_book_id"] as? String, let percent = row["percent"] as? Double {
            // The database's trigger moves the shelf entry along with each logged event.
            if let i = store["user_books"]?.firstIndex(where: { ($0["id"] as? String)?.lowercased() == entryId.lowercased() }) {
                store["user_books"]![i]["progress_percent"] = percent
                store["user_books"]![i]["updated_at"] = ago(minutes: 0)
                if percent >= 100 {
                    store["user_books"]![i]["status"] = "finished"
                    store["user_books"]![i]["finished_on"] = day(0)
                }
            }
            var saved = row
            saved["id"] = Int.random(in: 1000 ... 9999)
            saved["created_at"] = ago(minutes: 0)
            return [saved]
        }
        if table == "progress_events", method == "DELETE" {
            // The reading history's next reload leaves the entry out.
            for id in filters.filter({ $0.name == "id" }).compactMap({ $0.value?.replacingOccurrences(of: "eq.", with: "") }).compactMap(Int.init) {
                deletedEntries.insert(id)
            }
            return []
        }
        if table == "club_library_books", method == "DELETE" {
            let book = filters.first { $0.name == "book_id" }?.value?.replacingOccurrences(of: "eq.", with: "").lowercased()
            store["club_library_books"]?.removeAll { ($0["book_id"] as? String)?.lowercased() == book }
            return []
        }
        if table == "reading_timers", method == "DELETE" {
            store["reading_timers"] = []
            return []
        }
        if table == "book_tags" {
            // A tag added or taken off on the book's page shows when the tags reload.
            func filter(_ name: String) -> String {
                (filters.first { $0.name == name }?.value ?? "").replacingOccurrences(of: "eq.", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased()
            }
            if method == "POST", let row = body as? [String: Any] { store["book_tags", default: []].append(row) }
            if method == "DELETE" {
                store["book_tags"]?.removeAll {
                    ($0["user_book_id"] as? String ?? "").lowercased() == filter("user_book_id") && ($0["tag"] as? String ?? "").lowercased() == filter("tag")
                }
            }
            return []
        }
        // A new book goes into the library, and one put on a shelf or taken off it shows there.
        if table == "user_books", method == "POST", let row = (body as? [String: Any]) ?? (body as? [[String: Any]])?.first,
           let bookId = (row["book_id"] as? String)?.lowercased(),
           let new = store["books"]?.first(where: { ($0["id"] as? String)?.lowercased() == bookId }) {
            let has = store["user_books"]?.contains { ($0["user_id"] as? String) == s(me) && ($0["book_id"] as? String)?.lowercased() == bookId } == true
            if !has {
                var copy = entry(UUID(), book: lantern, status: row["status"] as? String ?? "want_to_read", format: "physical", percent: 0, updated: 0)
                copy["book_id"] = bookId
                copy["book"] = book(lantern).merging(new) { _, its in its }
                store["user_books", default: []].insert(copy, at: 0)
            }
            return []
        }
        if table == "collection_books" {
            func filter(_ name: String) -> String { (filters.first { $0.name == name }?.value ?? "").replacingOccurrences(of: "eq.", with: "").lowercased() }
            let row = (body as? [String: Any]) ?? (body as? [[String: Any]])?.first
            let shelf = (row?["collection_id"] as? String)?.lowercased() ?? filter("collection_id")
            let copy = (row?["user_book_id"] as? String)?.lowercased() ?? filter("user_book_id")
            guard let i = store["collections"]?.firstIndex(where: { ($0["id"] as? String)?.lowercased() == shelf }) else { return [] }
            var held = store["collections"]![i]["books"] as? [[String: Any]] ?? []
            let gone = held.filter { ($0["user_book_id"] as? String)?.lowercased() == copy }
            held.removeAll { ($0["user_book_id"] as? String)?.lowercased() == copy }
            if method == "POST" { held.append(shelfLink(copy, row: row ?? [:], position: held.count)) }
            store["collections"]![i]["books"] = held
            // A book taken off answers with the place it had, for Undo.
            return gone.map { $0.merging(["suggested_by": ($0["suggested_by"] as? [String: Any])?["id"] ?? NSNull(), "note": $0["note"] ?? NSNull()]) { _, new in new } }
        }
        // What Sam posts in a discussion and how Sam votes, there when the page reloads.
        if table == "comments", method == "POST", var row = body as? [String: Any] {
            row.merge([
                "id": s(UUID()), "author_id": s(me), "created_at": ago(minutes: 0), "edited_at": NSNull(), "deleted_at": NSNull(), "hidden_at": NSNull(),
                "author": ["display_name": "Sam Lee", "username": "samlee", "avatar_url": NSNull()], "reactions": [Any](),
            ]) { _, new in new }
            for key in ["parent_id", "passage_id", "anchor_label"] where row[key] == nil { row[key] = NSNull() }
            store["comments", default: []].append(row)
            return []
        }
        // A shelf Sam makes (what goes on it: above). The app asks for the new shelf's id back.
        if table == "collections", method == "POST", let row = body as? [String: Any] {
            let made = row.merging([
                "id": s(UUID()), "user_id": s(me), "description": NSNull(), "position": store["collections"]?.count ?? 0,
                "created_at": ago(minutes: 0), "books": [Any](),
            ] as [String: Any]) { sent, _ in sent }
            store["collections", default: []].append(made)
            return [made]
        }
        if table == "round_ballots", method == "POST", var row = body as? [String: Any] {
            row["user_id"] = s(me)
            store["round_ballots"] = [row]
            return []
        }
        // A reply Sam writes under a review, there when the page reloads, and one taken down, gone.
        if table == "review_replies", method == "POST", let row = body as? [String: Any] {
            store["review_replies", default: []].append([
                "id": s(UUID()), "user_book_id": (row["user_book_id"] as? String ?? "").lowercased(), "author": person(me),
                "body": row["body"] as? String ?? "", "created_at": ago(minutes: 0),
            ])
            return []
        }
        if table == "review_replies", method == "DELETE" {
            let ids = filters.filter { $0.name == "id" }.compactMap(\.value).flatMap(named)
            store["review_replies_gone", default: []] += ids.map { ["id": $0] }
            return ids.map { ["id": $0] }
        }
        // Cheers you give, kept apart from the ones you got: they have no sender or event to show.
        if table == "cheers", method == "POST", let row = body as? [String: Any] { store["cheers_given", default: []].append(row) }
        if method == "PATCH" {
            let changes = body as? [String: Any] ?? [:]
            let ids = filters.filter { $0.name == "id" }.compactMap(\.value).flatMap(named)
            for i in (store[table] ?? []).indices where ids.contains((store[table]![i]["id"] as? String ?? "").lowercased()) {
                store[table]![i].merge(changes) { _, new in new }
            }
            if table == "user_books" { dropLoneStacks(&store) }
            // A club's settings ask for the changed row back; no row means "you may not".
            // So does a shelf's own page, for who can see it, its numbers and "Share with friends".
            if table == "clubs" || table == "collections" { return (store[table] ?? []).filter { ids.contains(($0["id"] as? String ?? "").lowercased()) } }
        }
        return []
    }
}
// `-showcaseSpines`: the Library and profiles hold well-known books with their Open Library
// covers, and the website's spine colors for them (the same sample as /design/spines on the
// website, src/app/design/spines/sample.ts), for screenshots of the Spines view.
extension ShowcaseFixtures {
    /// (status, Open Library cover id, title, author, pages, genre, base, accent, ink)
    static let spineSample: [(String, Int, String, String, Int, String, String, String, String)] = [
        ("reading", 15258912, "The Butcher’s Masquerade", "Matt Dinniman", 720, "fantasy", "#040603", "#26f307", "#26f307"),
        ("reading", 15248706, "Wizard and Glass", "Stephen King", 718, "fantasy", "#37200f", "#e5ca25", "#e5ca25"),
        ("finished", 14641706, "Incidents Around the House", "Josh Malerman", 384, "thriller", "#151c26", "#c81322", "#f4ebdd"),
        ("finished", 14373773, "In the Tall Grass", "Stephen King", 31, "horror", "#040402", "#bb202f", "#f4ebdd"),
        ("finished", 8185003, "Red Rising", "Pierce Brown", 442, "fantasy", "#171313", "#ca3635", "#f4ebdd"),
        ("finished", 15128767, "The Outsider", "Stephen King", 576, "thriller", "#151412", "#bfbfbf", "#bfbfbf"),
        ("finished", 8093841, "Roadside Picnic", "Arkady Strugatsky", 170, "science-fiction", "#819986", "#0a0d0e", "#0a0d0e"),
        ("finished", 400387, "The Waste Lands", "Stephen King", 566, "fantasy", "#0b0b0e", "#951f31", "#f4ebdd"),
        ("finished", 15225419, "Animal Farm", "George Orwell", 128, "politics", "#382726", "#a38b66", "#f4ebdd"),
        ("finished", 13012357, "A Short Stay in Hell", "Steven L. Peck", 104, "fantasy", "#ae9b84", "#4e4139", "#1b1a1f"),
        ("finished", 10138259, "The Ballad of Black Tom", "Victor D. LaValle", 154, "fantasy", "#221925", "#a09192", "#a09192"),
        ("finished", 12588892, "The Time Machine", "H. G. Wells", 120, "science-fiction", "#3498ac", "#213639", "#1b1a1f"),
        ("finished", 15142854, "Dungeon Crawler Carl", "Matt Dinniman", 465, "fantasy", "#040202", "#f9c334", "#f9c334"),
        ("finished", 15258910, "The Dungeon Anarchist’s Cookbook", "Matt Dinniman", 544, "fantasy", "#1c100e", "#e1ca10", "#e1ca10"),
        ("finished", 15255001, "Carl’s Doomsday Scenario", "Matt Dinniman", 384, "fantasy", "#14070b", "#fe01dc", "#fe01dc"),
        ("finished", 15258911, "The Gate of the Feral Gods", "Matt Dinniman", 600, "fantasy", "#010101", "#f1f703", "#f1f703"),
        ("finished", 369137, "The Fall of Hyperion", "Dan Simmons", 561, "science-fiction", "#110f0f", "#c78f1f", "#c78f1f"),
        ("finished", 369091, "Hyperion", "Dan Simmons", 489, "science-fiction", "#281c16", "#e7bb99", "#e7bb99"),
        ("finished", 14849629, "There Is No Antimemetics Division", "qntm", 272, "dystopian", "#3b2e25", "#b59e60", "#b59e60"),
        ("finished", 12900600, "Annihilation", "Jeff Vandermeer", 195, "thriller", "#fbeec9", "#0d0908", "#0d0908"),
        ("finished", 10226290, "Piranesi", "Susanna Clarke", 272, "fantasy", "#010206", "#865026", "#f4ebdd"),
        ("finished", 10327331, "The Fisherman", "John Langan", 304, "horror", "#222323", "#baa881", "#baa881"),
        ("finished", 8546991, "Doctor Sleep", "Stephen King", 560, "horror", "#261313", "#b9a19f", "#b9a19f"),
        ("finished", 14432997, "The Drawing of the Three", "Stephen King", 455, "fantasy", "#25181d", "#e9dee0", "#e9dee0"),
        ("finished", 9037571, "'Salem’s Lot", "Stephen King", 509, "horror", "#090a0c", "#86948e", "#86948e"),
        ("finished", 14432996, "The Gunslinger", "Stephen King", 255, "fantasy", "#39190e", "#d57f2b", "#d57f2b"),
        ("finished", 15122390, "The Hitchhiker's Guide to the Galaxy", "Douglas Adams", 216, "humor", "#251b47", "#c9dade", "#c9dade"),
        ("finished", 14654084, "The 5th Wave", "Rick Yancey", 457, "dystopian", "#0b0505", "#ecdb79", "#ecdb79"),
        ("finished", 15090298, "The Lightning Thief", "Rick Riordan", 377, "fantasy", "#212a21", "#b8cdae", "#b8cdae"),
        ("finished", 15279181, "1984", "George Orwell", 368, "dystopian", "#ce0101", "#e5b9b3", "#f4ebdd"),
        ("finished", 15153357, "To Kill a Mockingbird", "Harper Lee", 323, "classics", "#1f0e0f", "#676e5d", "#f4ebdd"),
        ("finished", 8292369, "11/22/63", "Stephen King", 849, "fantasy", "#c7b38e", "#cf292d", "#1b1a1f"),
        ("finished", 15255797, "The Stand", "Stephen King", 1153, "horror", "#3a342c", "#bf9c52", "#bf9c52"),
        ("finished", 14652285, "It", "Stephen King", 1184, "horror", "#e1e1dc", "#82130b", "#82130b"),
        ("finished", 12455001, "Project Hail Mary", "Andy Weir", 496, "science-fiction", "#030302", "#cfb545", "#cfb545"),
        ("finished", 9261044, "The Hobbit", "J.R.R. Tolkien", 310, "fantasy", "#8f8370", "#f6eddb", "#1b1a1f"),
        ("finished", 8747497, "The Dark Forest", "Liu Cixin", 513, "science-fiction", "#201a1f", "#cf9014", "#cf9014"),
        ("finished", 15282926, "The Three-Body Problem", "Liu Cixin", 472, "science-fiction", "#1d3e7b", "#92b143", "#f4ebdd"),
        ("finished", 10246599, "Death's End", "Cixin Liu", 726, "science-fiction", "#180e0f", "#a2d6de", "#a2d6de"),
        ("finished", 14817043, "The Shining", "Stephen King", 497, "horror", "#406f66", "#fafae7", "#f4ebdd"),
        ("finished", 14811162, "The Great Gatsby", "F. Scott Fitzgerald", 180, "classics", "#2e4b7f", "#e5b670", "#e5b670"),
        ("finished", 10654711, "Of Mice and Men", "John Steinbeck", 107, "literary-fiction", "#f1e6c7", "#3d3c3a", "#3d3c3a"),
        ("want_to_read", 8152006, "Fahrenheit 451", "Ray Bradbury", 249, "science-fiction", "#614541", "#eac32d", "#eac32d"),
        ("want_to_read", 228503, "House of Leaves", "Mark Z. Danielewski", 736, "thriller", "#2e2f34", "#3c3d3c", "#f4ebdd"),
        ("want_to_read", 8478857, "All Systems Red", "Martha Wells", 158, "science-fiction", "#373f3b", "#b6bbb4", "#b6bbb4"),
        ("want_to_read", 15283052, "Neuromancer", "William Gibson", 317, "science-fiction", "#02ea02", "#b5b8b6", "#1b1a1f"),
        ("want_to_read", 15351550, "Golden Son", "Pierce Brown", 464, "science-fiction", "#020202", "#c09849", "#c09849"),
        ("want_to_read", 15287739, "Morning Star", "Pierce Brown", 672, "science-fiction", "#01000e", "#91b6bc", "#91b6bc"),
        ("want_to_read", 7436634, "Dark Matter", "Blake Crouch", 342, "thriller", "#fb4044", "#1d2323", "#1b1a1f"),
        ("want_to_read", 14818006, "A Game of Thrones", "George R. R. Martin", 801, "fantasy", "#065882", "#a2b7bf", "#f4ebdd"),
        ("want_to_read", 12836959, "Foundation", "Isaac Asimov", 244, "science-fiction", "#0b0504", "#8f7b73", "#8f7b73"),
        ("want_to_read", 14641755, "The Martian", "Andy Weir", 369, "science-fiction", "#fc9750", "#2e0607", "#2e0607"),
    ]

    /// The series some of them are in and their number there, as on the website: a series' spines match.
    static let spineSeries: [String: (String, Double)] = [
        "Dungeon Crawler Carl": ("Dungeon Crawler Carl", 1), "Carl’s Doomsday Scenario": ("Dungeon Crawler Carl", 2),
        "The Dungeon Anarchist’s Cookbook": ("Dungeon Crawler Carl", 3), "The Gate of the Feral Gods": ("Dungeon Crawler Carl", 4),
        "The Butcher’s Masquerade": ("Dungeon Crawler Carl", 5), "Hyperion": ("Hyperion Cantos", 1), "The Fall of Hyperion": ("Hyperion Cantos", 2),
        "The Gunslinger": ("The Dark Tower", 1), "The Drawing of the Three": ("The Dark Tower", 2), "The Waste Lands": ("The Dark Tower", 3),
        "Wizard and Glass": ("The Dark Tower", 4), "The Three-Body Problem": ("Remembrance of Earth’s Past", 1),
        "The Dark Forest": ("Remembrance of Earth’s Past", 2), "Death's End": ("Remembrance of Earth’s Past", 3),
        "Red Rising": ("Red Rising Saga", 1), "Golden Son": ("Red Rising Saga", 2), "Morning Star": ("Red Rising Saga", 3),
    ]

    static func spineCover(_ id: Int) -> String { "https://covers.openlibrary.org/b/id/\(id)-L.jpg" }

    /// Two of them share a stack, and every fourth has no stars yet, for the shelf's labels.
    static let spineStack = id(45_000)

    static func spineEntries() -> [[String: Any]] {
        spineSample.enumerated().map { i, b in
            let bookId = s(id(30_000 + i))
            let finished = b.0 == "finished" ? day(-(20 + i * 23)) as Any : NSNull()
            let rating: Any = b.0 == "finished" && i % 4 != 3 ? (6 + i % 5) as Any : NSNull()
            let stack: Any = b.2.contains("Hyperion") ? s(spineStack) as Any : NSNull()
            let series = spineSeries[b.2]
            let book: [String: Any] = [
                "id": bookId, "title": b.2, "authors": [b.3], "cover_url": spineCover(b.1), "isbn13": NSNull(), "subtitle": NSNull(),
                "series_name": series.map { $0.0 as Any } ?? NSNull(), "series_position": series.map { $0.1 as Any } ?? NSNull(), "series_count": NSNull(),
                "hardcover_series_id": series?.0 == spineGapSeries ? "1" as Any : NSNull(),
                "comic_kind": NSNull(), "page_count": b.4, "subjects": [b.5], "subjects_checked_at": NSNull(),
            ]
            return [
                "id": s(id(40_000 + i)), "user_id": s(me), "book_id": bookId, "status": b.0, "format": "physical",
                "progress_percent": b.0 == "reading" ? Double(20 + (i * 37) % 60) : b.0 == "finished" ? 100.0 : 0.0,
                "total_pages": b.4, "total_seconds": NSNull(), "rating": rating,
                "review": NSNull(), "review_has_spoilers": false, "moods": [String](), "pace": NSNull(), "finished_on": finished,
                "spoiler_shield": true, "updated_at": ago(minutes: Double(i) * 600), "cover_url": NSNull(), "own_series_name": NSNull(),
                "own_series_position": NSNull(), "book": book, "started_on": NSNull(), "stack_id": stack,
            ] as [String: Any]
        }
    }

    /// The rest of one series, which Sam doesn't have: the slots with "+ Add" when grouped by series.
    private static let spineGapSeries = "Hyperion Cantos"

    private static func spineGaps() -> [[String: Any]] {
        [("Endymion", 3.0), ("The Rise of Endymion", 4.0)].enumerated().map { i, b in
            [
                "id": s(id(46_000 + i)), "title": b.0, "authors": ["Dan Simmons"], "cover_url": NSNull(), "isbn13": NSNull(), "subtitle": NSNull(),
                "series_name": spineGapSeries, "series_position": b.1, "series_count": NSNull(), "hardcover_series_id": "1",
            ] as [String: Any]
        }
    }

    static func spinePalettes() -> [String: [String: String]] {
        Dictionary(uniqueKeysWithValues: spineSample.map { (spineCover($0.1), ["base": $0.6, "accent": $0.7, "ink": $0.8]) })
    }
}

#endif
