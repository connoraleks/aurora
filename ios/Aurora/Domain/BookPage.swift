import Foundation

// Words and small rules for the book page. Mirrors src/domain/book-page.ts; the same cases
// are tested in src/domain/book-page.test.ts and AuroraTests/BookPageTests.swift.

/// What the website knows about a book beyond its title (GET /api/v1/books/:id/details).
struct BookDetails: Decodable, Equatable {
    struct Genre: Decodable, Equatable, Identifiable {
        let slug: String
        let label: String
        var id: String { slug }
    }

    let description: String?
    /// "open_library" or "google_books": who the description is from.
    let descriptionSource: String?
    /// The book's page at that catalog, for the credit link.
    var descriptionUrl: String? = nil
    let genres: [Genre]
    let publishedYear: Int?
    let pageCount: Int?
    let audioSeconds: Int?
    /// "41 chapters": credits and part headings left out (chapterCount in src/domain/chapters.ts).
    /// Missing from older website versions.
    var chapterCount: Int?

    var sourceLabel: String? {
        switch descriptionSource {
        case "open_library": "Open Library"
        case "google_books": "Google Books"
        default: nil
        }
    }

    /// "From Open Library", with the catalog's name linking to the book there. It sits on
    /// the "Read more" line, so it stays short.
    var descriptionCredit: AttributedString? {
        guard description?.isEmpty == false, let sourceLabel else { return nil }
        var name = AttributedString(sourceLabel)
        if let url = descriptionUrl.flatMap(URL.init(string:)), url.scheme == "https" {
            name.link = url
            name.underlineStyle = .single
        }
        return AttributedString("From ") + name
    }
}

/// A friend or clubmate who has the book (`book_people`). One row per person.
struct BookPerson: Decodable, Identifiable, Equatable {
    let userId: UUID
    let username: String
    let displayName: String
    let avatarUrl: String?
    let status: String
    let progressPercent: Double
    let format: String?
    /// 1–10 (half stars), or nil.
    let rating: Int?
    let isFriend: Bool
    let updatedAt: String

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case username
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case status
        case progressPercent = "progress_percent"
        case format, rating
        case isFriend = "is_friend"
        case updatedAt = "updated_at"
    }

    init(userId: UUID, username: String, displayName: String, avatarUrl: String? = nil, status: String,
         progressPercent: Double = 0, format: String? = "physical", rating: Int? = nil, isFriend: Bool = true,
         updatedAt: String = "2026-12-01T00:00:00Z") {
        self.userId = userId
        self.username = username
        self.displayName = displayName
        self.avatarUrl = avatarUrl
        self.status = status
        self.progressPercent = progressPercent
        self.format = format
        self.rating = rating
        self.isFriend = isFriend
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = try c.decode(UUID.self, forKey: .userId)
        username = try c.decode(String.self, forKey: .username)
        displayName = try c.decode(String.self, forKey: .displayName)
        avatarUrl = try c.decodeIfPresent(String.self, forKey: .avatarUrl)
        status = try c.decode(String.self, forKey: .status)
        // numeric arrives as a number or a string, depending on the client.
        if let d = try? c.decode(Double.self, forKey: .progressPercent) {
            progressPercent = d
        } else {
            progressPercent = Double((try? c.decode(String.self, forKey: .progressPercent)) ?? "") ?? 0
        }
        format = try c.decodeIfPresent(String.self, forKey: .format)
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
        isFriend = (try? c.decode(Bool.self, forKey: .isFriend)) ?? false
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? ""
    }
}

enum BookPageCopy {
    /// 950 → "950", 12431 → "12.4k", 1250000 → "1.3M".
    static func compactCount(_ n: Int) -> String {
        if n < 1000 { return String(max(0, n)) }
        if n < 999_950 {
            let k = Double(n) / 1000
            if k < 100 {
                let tenths = (k * 10).rounded() / 10
                return tenths == tenths.rounded() ? "\(Int(tenths))k" : String(format: "%.1fk", tenths)
            }
            return "\(Int(k.rounded()))k"
        }
        let m = (Double(n) / 100_000).rounded() / 10
        return m == m.rounded() ? "\(Int(m))M" : String(format: "%.1fM", m)
    }

    struct Headline: Equatable {
        let average: Double
        let count: Int
        let source: String
    }

    /// The one rating shown beside the title: the outside source with the most ratings, or
    /// Book Worms readers' own when no outside source knows the book.
    static func headlineRating(_ r: BookRatings) -> Headline? {
        var outside: [Headline] = []
        if let ol = r.openLibrary, ol.count > 0 { outside.append(Headline(average: ol.average, count: ol.count, source: "Open Library")) }
        if let g = r.google, g.count > 0 { outside.append(Headline(average: g.average, count: g.count, source: "Google Books")) }
        if let best = outside.max(by: { $0.count < $1.count }) { return best }
        if let bw = r.bookWorms, let average = bw.average { return Headline(average: average, count: bw.ratingsCount, source: "Book Worms") }
        return nil
    }

    private static let statusOrder = ["reading": 0, "finished": 1, "want_to_read": 2, "did_not_finish": 3]

    /// Reading now first (furthest along first), then finished (rated first), want to read,
    /// didn't finish. Friends before clubmates within each.
    static func sortPeople(_ people: [BookPerson]) -> [BookPerson] {
        people.sorted { a, b in
            let oa = statusOrder[a.status] ?? 9, ob = statusOrder[b.status] ?? 9
            if oa != ob { return oa < ob }
            if a.status == "reading", a.progressPercent != b.progressPercent { return a.progressPercent > b.progressPercent }
            if a.status == "finished", (a.rating != nil) != (b.rating != nil) { return a.rating != nil }
            if a.isFriend != b.isFriend { return a.isFriend }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            return a.userId.uuidString < b.userId.uuidString
        }
    }

    /// What a person is doing with the book, after their name: "is 62% through", "finished it".
    static func personLine(status: String, percent: Double) -> String {
        switch status {
        case "reading": percent >= 1 ? "is \(Percent.whole(percent))% through" : "just started"
        case "finished": "finished it"
        case "did_not_finish": "didn't finish it"
        default: "wants to read it"
        }
    }

    /// The small line under a person who is reading: "Reading · audiobook".
    static func personNote(status: String, format: String?) -> String? {
        guard status == "reading" else { return nil }
        switch format {
        case "ebook": return "Reading · ebook"
        case "audiobook": return "Reading · audiobook"
        default: return "Reading · on paper"
        }
    }

    /// "3 friends", "1 friend", "2 clubmates", "2 friends and 1 clubmate"; nil with nobody.
    static func peopleSummary(_ people: [BookPerson]) -> String? {
        let friends = people.filter(\.isFriend).count
        let mates = people.count - friends
        let f = friends > 0 ? "\(friends) \(friends == 1 ? "friend" : "friends")" : nil
        let m = mates > 0 ? "\(mates) \(mates == 1 ? "clubmate" : "clubmates")" : nil
        if let f, let m { return "\(f) and \(m)" }
        return f ?? m
    }

    /// Everyone folded into one line of "With your people", by first name, three at most:
    /// "Ana, Priya and Leo are reading it", "Ana, Priya and 2 more have it"; nil with nobody.
    static func peopleFoldLine(_ people: [(name: String, status: String)]) -> String? {
        guard !people.isEmpty else { return nil }
        let names = people.map { person -> String in
            person.name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? person.name
        }
        let one = names.count == 1
        let who: String
        switch names.count {
        case 1, 2: who = names.joined(separator: " and ")
        case 3: who = "\(names[0]), \(names[1]) and \(names[2])"
        default: who = "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
        func all(_ status: String) -> Bool { people.allSatisfy { $0.status == status } }
        if all("reading") { return "\(who) \(one ? "is" : "are") reading it" }
        if all("finished") { return "\(who) \(one ? "has" : "have") read it" }
        if all("want_to_read") { return "\(who) \(one ? "wants" : "want") to read it" }
        return "\(who) \(one ? "has" : "have") it"
    }

    struct RatingChip: Equatable, Identifiable {
        let value: String
        let source: String
        var id: String { source }
    }

    /// The one line of ratings in "About this book": Book Worms readers, then Open Library;
    /// Google Books only when it is the only one with stars. Empty when nobody has rated it.
    static func ratingChips(_ r: BookRatings) -> [RatingChip] {
        var chips: [RatingChip] = []
        if let average = r.bookWorms?.average { chips.append(RatingChip(value: String(format: "%.1f", average), source: "Book Worms")) }
        if let ol = r.openLibrary, ol.count > 0 { chips.append(RatingChip(value: String(format: "%.1f", ol.average), source: "Open Library")) }
        if chips.isEmpty, let g = r.google { chips.append(RatingChip(value: String(format: "%.1f", g.average), source: "Google Books")) }
        return chips
    }

    /// "Read in 11 days · 6 sittings" for a finished book. Days come from the start and finish
    /// dates (both needed); sittings are the distinct days with a log entry.
    static func readingSpan(startedOn: String?, finishedOn: String?, eventDays: [String]) -> String? {
        var parts: [String] = []
        if let startedOn, let finishedOn,
           let start = DateFormatting.day.date(from: startedOn), let end = DateFormatting.day.date(from: finishedOn) {
            let days = Int((end.timeIntervalSince(start) / 86_400).rounded()) + 1
            if days >= 1, days < 3650 { parts.append(days == 1 ? "Read in a day" : "Read in \(days) days") }
        }
        let sittings = Set(eventDays).count
        if sittings > 1 { parts.append("\(sittings) sittings") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "+22 pages" between a log entry and the one before it; nil when this one has no page.
    static func pagesDelta(page: Int?, previousPage: Int?) -> String? {
        guard let page else { return nil }
        let delta = page - (previousPage ?? 0)
        return delta > 0 ? "+\(delta) \(delta == 1 ? "page" : "pages")" : nil
    }

    /// What follows the numbers on a log entry: its chapter and the time read
    /// ("Chapter 12 · 25 min"), in the website's order. Nil when the entry has neither.
    static func logRest(chapter: String?, minutes: Int?) -> String? {
        let time = minutes.flatMap { $0 > 0 ? ReadingTimer.minutesText($0) : nil }
        let parts = [chapter ?? "", time ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Dec 13", with the year only when it isn't this one. Both are YYYY-MM-DD.
    static func shortDay(_ day: String, today: String) -> String {
        guard let date = DateFormatting.day.date(from: day) else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = day.prefix(4) == today.prefix(4) ? "MMM d" : "MMM d, yyyy"
        return f.string(from: date)
    }

    /// "you'll be about 80% in" by a club meeting, at the reader's pace; nil with no pace yet.
    /// `today` is YYYY-MM-DD in the reader's time zone.
    static func meetingNote(percentPerDay: Double?, percent: Double, today: String, meeting: Date, timeZone: TimeZone) -> String? {
        guard let percentPerDay, let start = DateFormatting.day.date(from: today) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: meeting)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        guard let end = DateFormatting.day.date(from: day) else { return nil }
        let days = max(0, Int((end.timeIntervalSince(start) / 86_400).rounded()))
        let at = min(100, Int((percent + percentPerDay * Double(days)).rounded()))
        return at >= 100 ? "you'll have finished by then" : "you'll be about \(at)% in"
    }

    /// "is reading this", "read this", "has this lined up": a club and this book.
    static func clubLine(status: String) -> String {
        switch status {
        case "current": "is reading this"
        case "finished": "read this"
        default: "has this lined up"
        }
    }
}
