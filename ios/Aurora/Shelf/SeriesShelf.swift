import SwiftUI

/// "Sort by Series" in the Library: which series each book belongs to, one shelf per series in
/// reading order, and the "2 of 5 read · Next up" line. Mirrors src/domain/series-shelf.ts and
/// the series helpers in src/domain/discovery.ts, so the app and the website group the same way.
///
/// Where a book's series comes from, first match wins: the reader's own fix for their copy
/// ("" = not in a series), the catalog (a Hardcover import), then the title ("Mistborn #2").
///
/// One more, worked out across a whole library (SeriesShelf.titleSeries): a book named after a
/// series the reader has other books of ("The Three-Body Problem") is that series' first book,
/// even when the catalog doesn't say so, and brings along the books filed under another name for
/// the same series. Only the reader's own fix outranks it.
struct SeriesSource: Equatable {
    var ownName: String? = nil
    var ownPosition: Double? = nil
    /// The series it's named after (SeriesShelf.titleSeries), set for a whole library.
    var named: TitleSeries? = nil
    var title: String
    var subtitle: String? = nil
    var catalogName: String? = nil
    var catalogPosition: Double? = nil
    var catalogCount: Int? = nil
}

extension BookcaseItem {
    /// Without series details, only the title can say which series a book is in.
    var bookcaseSeries: SeriesSource { SeriesSource(title: bookcaseTitle) }
}

/// The series a book joins because it carries the series' name (see SeriesShelf.titleSeries).
struct TitleSeries: Hashable {
    let name: String
    let position: Double?
    /// How many books the catalog gives the series under its other name.
    var count: Int? = nil
}

struct SeriesPlacement: Equatable {
    let key: String
    let name: String
    let position: Double?
    let count: Int?
    /// From the reader or the catalog rather than a title guess.
    let confirmed: Bool
}

/// A book of the series in the catalog that isn't in the reader's library.
struct MissingSeriesBook: Identifiable, Hashable {
    let id: UUID
    let title: String
    let coverUrl: String?
    let position: Double?
}

/// A series number as people write it: 3, 2.5.
func seriesNumber(_ n: Double) -> String {
    n.rounded() == n ? String(Int(n)) : String(n)
}

enum SeriesShelf {
    private static let wordNumbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10,
    ]

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0 ..< m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }

    private static func number(_ s: String) -> Int? {
        if let n = Int(s) { return n }
        return wordNumbers[s.lowercased()]
    }

    /// Series and number from a title or subtitle, when they say so. Same rules as seriesHint on the web.
    static func hint(title: String, subtitle: String?) -> (name: String?, position: Int)? {
        for text in [title, subtitle ?? ""] where !text.isEmpty {
            if let m = match(#"\(([^()]+?),?\s*#\s*(\d{1,3})(?:\.\d+)?\)"#, text), let n = Int(m[2]) {
                return (m[1].trimmingCharacters(in: .whitespaces), n)
            }
            if let m = match(#"(?:^|[,:(]\s*)([^,:()]+?),?\s+(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\b"#, text), let n = number(m[2]) {
                let name = m[1].trimmingCharacters(in: .whitespaces)
                return (name.isEmpty ? nil : name, n)
            }
            if let m = match(#"\b(?:book|volume|vol\.?|part)\s+(\d{1,3}|[a-z]+)\s+(?:of|in)\s+(?:the\s+)?([^,:()]+)"#, text), let n = number(m[1]) {
                let name = m[2].trimmingCharacters(in: .whitespaces)
                return (name.isEmpty ? nil : name, n)
            }
            if let m = match(#"^([^#]+?)\s+#\s*(\d{1,3})\b"#, text), let n = Int(m[2]) {
                return (m[1].trimmingCharacters(in: .whitespaces), n)
            }
        }
        return nil
    }

    /// "The Stormlight Archive Series" -> "stormlightarchive", for matching series names.
    static func key(_ name: String) -> String {
        var s = name.lowercased()
        s = s.replacingOccurrences(of: #"^(the|a|an)\s+"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\b(series|saga|trilogy|cycle|chronicles?|sequence|duology|quartet)\b"#, with: "", options: .regularExpression)
        return String(s.unicodeScalars.filter { CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) }.map(Character.init))
    }

    static func placement(_ s: SeriesSource) -> SeriesPlacement? {
        if s.ownName == nil, let named = s.named {
            let k = key(named.name)
            if !k.isEmpty { return SeriesPlacement(key: k, name: named.name, position: named.position, count: named.count, confirmed: false) }
        }
        return stated(s)
    }

    /// The series a copy would show without the reader's own fix.
    static func bookPlacement(_ s: SeriesSource) -> SeriesPlacement? {
        var own = s
        own.ownName = nil
        own.ownPosition = nil
        return placement(own)
    }

    /// What saving Edit details does to the copy's series.
    enum Edit: Equatable {
        case unchanged
        /// As setSeries takes it: nil follows the book, "" is not in a series.
        case save(name: String?, position: Double?)
        case problem(String)
    }

    /// Only a series that was changed is written, so saving a genre never turns a guess from
    /// the title into the reader's own pick; typing the book's own series back in goes back to
    /// following it. Mirrors seriesEdit in src/domain/series-shelf.ts.
    static func edit(_ source: SeriesSource, name: String, number: String) -> Edit {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let number = number.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "").replacingOccurrences(of: ",", with: ".")
        func matches(_ p: SeriesPlacement?) -> Bool {
            name == (p?.name ?? "") && number == (p?.position.map(seriesNumber) ?? "")
        }
        if matches(placement(source)) { return .unchanged }
        if matches(bookPlacement(source)) { return .save(name: nil, position: nil) }
        if name.isEmpty {
            return number.isEmpty ? .save(name: "", position: nil) : .problem("Give the series a name, or clear its number too.")
        }
        guard name.count <= 120 else { return .problem("Keep the series name under 120 characters.") }
        guard !number.isEmpty else { return .save(name: name, position: nil) }
        guard let n = Double(number), n > 0, n < 10000 else { return .problem("The number should be like 1, 2 or 2.5.") }
        return .save(name: name, position: (n * 100).rounded() / 100)
    }

    /// The series a book says it's in by itself: the reader's fix, the catalog, then its title's hint.
    private static func stated(_ s: SeriesSource) -> SeriesPlacement? {
        let catalog = s.catalogName?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        if let own = s.ownName {
            let name = own.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            let k = key(name)
            guard !k.isEmpty else { return nil }
            let same = catalog.map { key($0) == k } ?? false
            return SeriesPlacement(key: k, name: name, position: positive(s.ownPosition) ?? (same ? positive(s.catalogPosition) : nil),
                                   count: same ? s.catalogCount : nil, confirmed: true)
        }
        if let catalog {
            let k = key(catalog)
            if !k.isEmpty { return SeriesPlacement(key: k, name: catalog, position: positive(s.catalogPosition), count: s.catalogCount, confirmed: true) }
        }
        if let h = hint(title: s.title, subtitle: s.subtitle), let name = h.name {
            let k = key(name)
            if !k.isEmpty { return SeriesPlacement(key: k, name: name, position: Double(h.position), count: nil, confirmed: false) }
        }
        return nil
    }

    /// Books that belong to a series because they carry its name: "The Three-Body Problem" next
    /// to "The Dark Forest (The Three-Body Problem Series, 2)". A series is usually named after
    /// its first book, and catalogs often leave that book without a series (or file it under
    /// another name, "Remembrance of Earth's Past"), so it went missing from the series' shelf.
    ///
    /// A book joins when its title is the name of a series the library has other books of, one
    /// of them by the same author, unless the reader fixed its series themselves. It becomes book
    /// 1 if nothing else is. When it already sits in another series with more of the reader's
    /// books, the two are one series under two names if it is book 1 there and no number is taken
    /// twice: all of those books join. Otherwise the catalog's series stands. By entry id. Mirrors titleSeries in src/domain/series-shelf.ts.
    static func titleSeries<T: BookcaseItem>(_ entries: [T]) -> [UUID: TitleSeries] {
        let placed = entries.map { (entry: $0, source: $0.bookcaseSeries, placement: stated($0.bookcaseSeries)) }
        var groups: [String: [(entry: T, placement: SeriesPlacement)]] = [:]
        for item in placed {
            if let p = item.placement { groups[p.key, default: []].append((item.entry, p)) }
        }
        func authors(_ e: T) -> [String] {
            e.bookcaseAuthors.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        }
        var found: [UUID: TitleSeries] = [:]
        for item in placed where item.source.ownName == nil {
            let k = key(item.entry.bookcaseTitle)
            guard !k.isEmpty, item.placement?.key != k, let members = groups[k] else { continue }
            let mine = authors(item.entry)
            guard members.contains(where: { m in authors(m.entry).contains { mine.contains($0) } }) else { continue }
            let name = (members.first { $0.placement.confirmed } ?? members[0]).placement.name
            if let p = item.placement, let filed = groups[p.key], filed.count > 1 {
                // Whether the series it's filed in is this one under another name: this book is its
                // first, every book in it has a number of its own, none of them taken in the other,
                // and the reader hasn't put a copy in it themselves.
                let numbers = (filed + members).compactMap(\.placement.position)
                guard p.position == 1, Set(numbers).count == numbers.count,
                      filed.allSatisfy({ $0.placement.position != nil && $0.entry.bookcaseSeries.ownName == nil }) else { continue }
                let count = filed.compactMap(\.placement.count).max()
                for f in filed { found[f.entry.id] = TitleSeries(name: name, position: f.placement.position, count: count) }
                continue
            }
            found[item.entry.id] = TitleSeries(name: name, position: members.contains { $0.placement.position == 1 } ? nil : 1)
        }
        return found
    }

    /// Your library with each book marked with the series it's named after (see titleSeries).
    static func withTitleSeries(_ entries: [ShelfEntry]) -> [ShelfEntry] {
        let named = titleSeries(entries)
        return entries.map { var e = $0; e.titleSeries = named[e.id]; return e }
    }

    /// The same for a friend's bookcase.
    static func withTitleSeries(_ entries: [FriendShelfEntry]) -> [FriendShelfEntry] {
        let named = titleSeries(entries)
        return entries.map { var e = $0; e.titleSeries = named[e.id]; return e }
    }

    /// The genre each series' spines follow, by series key: the one most of the reader's books in it
    /// have (the first by name when tied). Catalogs often file one book of a series differently, and
    /// a series' spines match. Mirrors seriesGenres in src/domain/series-shelf.ts.
    static func seriesGenres<T: BookcaseItem>(_ entries: [T]) -> [String: String] {
        var counts: [String: [String: Int]] = [:]
        for entry in entries {
            guard let genre = entry.bookcaseGenre, let key = placement(entry.bookcaseSeries)?.key else { continue }
            counts[key, default: [:]][genre, default: 0] += 1
        }
        return counts.compactMapValues { seen in
            seen.min { a, b in a.value != b.value ? a.value > b.value : a.key < b.key }?.key
        }
    }

    private static func positive(_ n: Double?) -> Double? {
        guard let n, n > 0 else { return nil }
        return n
    }

    private static func titleKey(_ t: String) -> String {
        t.replacingOccurrences(of: #"(?i)^(the|a|an)\s+"#, with: "", options: .regularExpression).lowercased()
    }

    struct Shelf<T: BookcaseItem> {
        let key: String
        /// Every key its books go by, its own first: more than one when the catalog has two names for it.
        let keys: [String]
        let name: String
        let entries: [T]
        let missing: [MissingSeriesBook]
        let summary: String
    }

    /// "2 of 5 read · Next up: #3 Oathbringer". Same wording as seriesSummary on the web.
    static func summary<T: BookcaseItem>(_ items: [(entry: T, position: Double?)], missing: [MissingSeriesBook], count: Int?) -> String {
        let read = items.filter { $0.entry.status == "finished" }.count
        let highest = (items.map { $0.position ?? 0 } + missing.map { $0.position ?? 0 }).max() ?? 0
        let total = max(count ?? 0, Int(highest.rounded(.down)), items.count + missing.count)
        let head = "\(read) of \(total) read"
        if read >= total { return "\(head) · All caught up" }

        let slots = (items.map { SeriesSlot(position: $0.position, title: $0.entry.bookcaseTitle, status: $0.entry.status, percent: $0.entry.progressPercent) }
            + missing.map { SeriesSlot(position: $0.position, title: $0.title, status: nil, percent: 0) })
            .sorted { a, b in
                let pa = a.position ?? 1e9, pb = b.position ?? 1e9
                return pa != pb ? pa < pb : titleKey(a.title) < titleKey(b.title)
            }
        if let reading = slots.first(where: { $0.status == "reading" }) {
            let pct = Percent.whole(reading.percent)
            return "\(head) · Reading \(reading.title)\(pct > 0 ? " (\(pct)%)" : "")"
        }
        if let next = slots.first(where: { $0.status == nil || $0.status == "want_to_read" }) {
            return "\(head) · Next up: \(next.position.map { "#\(seriesNumber($0)) " } ?? "")\(next.title)"
        }
        return head
    }

    /// One shelf per series (a series being read first, then the most recently touched) plus
    /// the books outside any series. `missing` is keyed by series key.
    static func shelves<T: BookcaseItem>(_ entries: [T], missing: [String: [MissingSeriesBook]] = [:]) -> (series: [Shelf<T>], standalone: [T]) {
        var groups: [String: SeriesBucket<T>] = [:]
        var order: [String] = []
        var standalone: [T] = []
        for entry in entries {
            guard let p = placement(entry.bookcaseSeries) else { standalone.append(entry); continue }
            if groups[p.key] == nil { order.append(p.key) }
            var g = groups[p.key] ?? SeriesBucket<T>()
            g.names.append((p.name, p.confirmed))
            for key in [p.key, stated(entry.bookcaseSeries)?.key ?? p.key] where !g.keys.contains(key) { g.keys.append(key) }
            let c = max(g.count ?? 0, p.count ?? 0)
            g.count = c > 0 ? c : nil
            g.items.append((entry, p.position))
            groups[p.key] = g
        }
        var built: [(shelf: Shelf<T>, reading: Bool, latest: String)] = order.compactMap { key in
            guard let g = groups[key] else { return nil }
            let items = g.items.sorted { a, b in
                let pa = a.position ?? 1e9, pb = b.position ?? 1e9
                return pa != pb ? pa < pb : titleKey(a.entry.bookcaseTitle) < titleKey(b.entry.bookcaseTitle)
            }
            let owned = Set(items.compactMap { $0.position })
            let ownedTitles = Set(items.map { $0.entry.bookcaseTitle.lowercased() })
            let gaps = g.keys.flatMap { missing[$0] ?? [] }
                .filter { m in !(m.position.map(owned.contains) ?? false) && !ownedTitles.contains(m.title.lowercased()) }
                .sorted { a, b in
                    let pa = a.position ?? 1e9, pb = b.position ?? 1e9
                    return pa != pb ? pa < pb : titleKey(a.title) < titleKey(b.title)
                }
            let name = (g.names.first { $0.1 } ?? g.names[0]).0
            return (Shelf(key: key, keys: g.keys, name: name, entries: items.map { $0.entry }, missing: gaps, summary: summary(items, missing: gaps, count: g.count)),
                    items.contains { $0.entry.status == "reading" },
                    items.map { $0.entry.updatedAt }.max() ?? "")
        }
        built.sort { a, b in
            if a.reading != b.reading { return a.reading }
            if a.latest != b.latest { return a.latest > b.latest }
            return titleKey(a.shelf.name) < titleKey(b.shelf.name)
        }
        return (built.map { $0.shelf }, standalone.sorted { $0.updatedAt > $1.updatedAt })
    }
}

private struct SeriesSlot {
    let position: Double?
    let title: String
    let status: String?
    let percent: Double
}

private struct SeriesBucket<T: BookcaseItem> {
    var names: [(String, Bool)] = []
    var keys: [String] = []
    var count: Int?
    var items: [(entry: T, position: Double?)] = []
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Data

/// Decodes an id the database keeps as text but older rows may send as a number.
struct LooseID: Codable, Hashable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s } else { value = String(try c.decode(Int.self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

extension AuroraAPI {
    /// Catalog books of the reader's series that aren't in their library, by series key, for
    /// the "+ Add" slots when sorting by series. Same as getMySeriesGaps on the web.
    func seriesGaps(for entries: [ShelfEntry]) async throws -> [String: [MissingSeriesBook]] {
        let ids = Array(Set(entries.compactMap { $0.book.hardcoverSeriesId?.value })).prefix(200)
        guard !ids.isEmpty else { return [:] }
        struct Row: Decodable {
            let id: UUID
            let title: String
            let cover_url: String?
            let series_name: String?
            let series_position: Double?
        }
        let rows: [Row] = try await client
            .from("books")
            .select(Reads.seriesBookColumns)
            .in("hardcover_series_id", values: Array(ids))
            .order("series_position", ascending: true, nullsFirst: false)
            .limit(1000)
            .execute()
            .value
        let owned = Set(entries.map(\.bookId))
        var gaps: [String: [MissingSeriesBook]] = [:]
        for r in rows where !owned.contains(r.id) {
            guard let name = r.series_name else { continue }
            gaps[SeriesShelf.key(name), default: []].append(MissingSeriesBook(id: r.id, title: r.title, coverUrl: r.cover_url, position: r.series_position))
        }
        return gaps
    }

    /// The reader's series fix for their copy: a name and number, "" for not in a series, or
    /// nil for the book's own details. Never changes the book for anyone else.
    func setSeries(shelfEntryId: UUID, name: String?, position: Double?) async throws {
        struct Update: Encodable {
            let name: String?
            let position: Double?
            enum CodingKeys: String, CodingKey { case own_series_name, own_series_position }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(name, forKey: .own_series_name)
                try c.encode(position, forKey: .own_series_position)
            }
        }
        try await client
            .from("user_books")
            .update(Update(name: name, position: position))
            .eq("id", value: shelfEntryId.uuidString)
            .execute()
    }
}

// MARK: - Views

/// "+ Add" on a book of a series you don't have yet: it goes on Want to read at once. The rest of
/// its slot opens the book's page, and holding it offers Start reading too.
struct AddMissingBook<Label: View>: View {
    let book: MissingSeriesBook
    @ViewBuilder let label: Label
    @Environment(BookActions.self) private var actions
    @State private var asked = false

    var body: some View {
        Button {
            asked = true
            actions.add(bookId: book.id, status: "want_to_read")
        } label: {
            label.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(asked)
        .accessibilityLabel("Add \(book.title)")
        .accessibilityHint("Puts it on Want to read")
        // It couldn't be added: the button works again.
        .onChange(of: actions.error) { _, error in if error != nil { asked = false } }
    }
}

/// A book of the series you don't have yet: a faint slot that opens its page, with "+ Add" to put
/// it in your library from here.
struct MissingSeriesTile: View {
    let book: MissingSeriesBook
    @Environment(\.shelfFace) private var face
    /// On a shelf with a back it's filled in, with light text, so it reads whatever the back is.
    @Environment(\.shelfBackPaint) private var back

    var body: some View {
        NavigationLink(value: BookRoute(bookId: book.id)) { slot }
            .buttonStyle(.plain)
            // Over the link, not in it: at the foot of the slot, whatever is written under it.
            .overlay(alignment: .top) {
                Color.clear.aspectRatio(2 / 3, contentMode: .fit).overlay(alignment: .bottom) {
                    AddMissingBook(book: book) {
                        Text("+ Add").font(.caption.weight(.semibold)).foregroundStyle(back == nil ? Theme.ink : ShelfBackPaint.ink)
                    }
                }
            }
    }

    private var slot: some View {
        VStack(alignment: .leading, spacing: face?.edge == .labels ? 0 : 8) {
            VStack(spacing: 4) {
                if let p = book.position { Text("#\(seriesNumber(p))").font(.caption2).foregroundStyle(back == nil ? Theme.inkFaint : ShelfBackPaint.ink(AppTheme.shelfBackFaint)) }
                Text(book.title).font(.caption).foregroundStyle(back == nil ? Theme.inkMuted : ShelfBackPaint.ink(0.88)).multilineTextAlignment(.center).lineLimit(3)
            }
            .padding(6)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
            .aspectRatio(2 / 3, contentMode: .fit)
            .background { if let back { RoundedRectangle(cornerRadius: 6).fill(back.from) } }
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(back == nil ? Theme.line : ShelfBackPaint.ink(0.62), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .stands(on: face)
            if let face, face.edge == .labels {
                ShelfEdgeLabel(label: .missing(book.title, position: book.position), face: face)
            } else if face?.edge == .names {
                ThinName(number: book.position.map { "#\(seriesNumber($0))" }, title: book.title)
            } else if face == nil {
                Text("Not in your library").font(.caption2).foregroundStyle(Theme.inkFaint)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.title)\(book.position.map { ", book \(seriesNumber($0))" } ?? ""), not in your library")
        .accessibilityHint("Opens its page")
        .accessibilityAddTraits(.isButton)
    }
}
