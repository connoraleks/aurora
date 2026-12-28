import Foundation
import Supabase
import UIKit
import WidgetKit

/// Keeps the Home Screen and Lock Screen widgets current: after the shelf or stats load,
/// writes a `WidgetSnapshot` (plus small cover JPEGs) to the App Group and asks WidgetKit
/// to reload. Does nothing when the build has no App Group (free Personal Team).
@MainActor
enum WidgetSync {
    /// The Cover widget fills a whole tile with the art (the Duo's tall tile is ~329x544pt, so
    /// ~1600px tall at 3x), so covers are kept at up to 1100px wide. Each widget decodes them
    /// at the size it draws (`WidgetStore.coverImage(_:maxPixels:)`).
    private nonisolated static let coverWidth: CGFloat = 1100
    /// Longest side fetched for a widget cover (2:3 art at 1100 wide is 1650 tall).
    private static let fullPixels = 1700

    static func update(shelf: ShelfModel, library: LibraryStore) async {
        let missingColors = await write(shelf: shelf, library: library)
        if missingColors, let api {
            // Some spines' colors weren't known: ask for them, and draw the shelf again if any came.
            let known = SpineColors.shared.palettes.count
            await SpineColors.shared.load(api: api, user: nil)
            if SpineColors.shared.palettes.count > known, !Task.isCancelled { _ = await write(shelf: shelf, library: library) }
        }
        await storeShelfCovers(shelf: shelf, library: library)
    }

    /// Writes the snapshot. Returns whether a spine on one of the shelves is still waiting for
    /// its cover's colors.
    private static func write(shelf: ShelfModel, library: LibraryStore) async -> Bool {
        guard WidgetStore.isAvailable, shelf.loadedAt != nil else { return false }
        var palettes = SpinePalettes()
        // A series' spines match, so they share a genre, as in the Library.
        let genres = SeriesShelf.seriesGenres(shelf.entries)
        await WidgetActions.flush()
        let stats = shelf.stats
        var books: [WidgetSnapshot.Book] = []
        for entry in shelf.reading.prefix(6) {
            let estimate = stats?.estimate(for: entry.id)
            let local = library.readable(for: entry.id)
            let source = coverSource(own: entry.ownCoverUrl, localFile: library.entryCoverFile(for: entry), book: entry.book.coverUrl)
            let cover = await storeCover(for: entry, source: source, local: local, library: library)
            let tint = await tint(for: entry, source: source, coverFile: cover)
            let spineTint = await spineTint(for: entry, source: source, coverFile: cover)
            let series = SeriesShelf.placement(entry.bookcaseSeries)
            let marks = await chapterMarks(for: entry)
            books.append(.init(
                id: entry.id,
                bookId: entry.bookId,
                title: entry.book.title,
                authors: entry.book.authors,
                percent: entry.progressPercent,
                remaining: estimate?.remaining,
                finishText: stats.flatMap { estimate?.finishText(today: $0.today) },
                coverFile: cover,
                format: entry.format,
                totalPages: entry.totalPages,
                totalSeconds: entry.totalSeconds,
                pageCount: entry.totalPages ?? entry.book.pageCount,
                tint: tint,
                spineTint: spineTint,
                genre: series.flatMap { genres[$0.key] } ?? entry.bookcaseGenre,
                // The colors belong to the cover's address, so not when the book file's own cover shows.
                spinePalette: source == entry.coverUrl ? palettes.of(source) : nil,
                series: series.map { WidgetSnapshot.Book.seriesLine(name: $0.name, position: $0.position) },
                seriesKey: series?.key,
                chapters: marks?.marks,
                audioSeconds: marks?.audioSeconds
            ))
        }
        let goal = stats?.currentGoal.map {
            WidgetSnapshot.Goal(
                year: stats?.year.year ?? Calendar.current.component(.year, from: Date()), target: $0.target, finished: $0.finished,
                paceText: $0.description, unit: $0.goalUnit.rawValue
            )
        }
        let streak = stats.map { WidgetSnapshot.Streak(current: $0.streaks.current, atRisk: $0.streaks.atRisk, day: $0.today, longest: $0.streaks.longest) }
        let rings = stats?.rings?.map {
            WidgetSnapshot.Ring(key: $0.key, label: $0.label, value: $0.value, target: $0.target, caption: $0.caption, unit: $0.unit)
        }
        var finished: [WidgetSnapshot.Spine] = []
        let year = String(stats?.year.year ?? Calendar.current.component(.year, from: Date()))
        let finishedThisYear = shelf.finished
            .filter { $0.finishedOn?.hasPrefix(year) ?? false }
            .sorted { ($0.finishedOn ?? "") < ($1.finishedOn ?? "") }
            .suffix(60)
        for entry in finishedThisYear {
            let palette = palettes.of(entry.coverUrl)
            // Until its colors are known, the cover's main color stands in.
            let tint = palette == nil ? await spineTint(for: entry, source: entry.coverUrl, coverFile: nil) : nil
            finished.append(spine(for: entry, tint: tint, palette: palette, genres: genres, library: library))
        }
        let standing = Self.shelves(of: shelf)
        var shelfBooks: [WidgetSnapshot.Spine] = []
        var places: [UUID: Int] = [:]
        /// A book's place among the shelf books, each kept once however many shelves it's on.
        func place(_ id: UUID, _ make: () -> WidgetSnapshot.Spine) -> Int {
            if let known = places[id] { return known }
            shelfBooks.append(make())
            places[id] = shelfBooks.count - 1
            return shelfBooks.count - 1
        }
        var kept = standing.map { stood in
            WidgetSnapshot.Shelf(id: stood.id, name: stood.name, count: stood.count, books: stood.entries.map { entry in
                place(entry.id) { spine(for: entry, tint: nil, palette: palettes.of(entry.coverUrl), genres: genres, library: library) }
            })
        }
        // The reader's own shelves haven't loaded (offline, say): keep the ones the widgets had.
        if !shelf.collectionsLoaded, let old = WidgetStore.read(), let oldBooks = old.shelfBooks {
            kept += (old.shelves ?? []).filter { WidgetSnapshot.ShelfID.name($0.id) == nil }.map { stood in
                WidgetSnapshot.Shelf(id: stood.id, name: stood.name, count: stood.count, books: stood.books.compactMap { i in
                    guard oldBooks.indices.contains(i), let id = oldBooks[i].id else { return nil }
                    return place(id) { oldBooks[i] }
                })
            }
        }
        palettes.save()
        var snapshot = WidgetSnapshot(reading: books, goal: goal, streak: streak, updatedAt: Date(), rings: rings, finished: finished,
                                      shelves: kept, shelfBooks: shelfBooks)
        snapshot.days = stats.map(days(of:))
        // Keep a recent widget log's Undo on the widget.
        if let last = WidgetStore.read()?.lastLog, Date().timeIntervalSince(last.at) < WidgetActions.undoWindow {
            snapshot.lastLog = last
        }
        // Logs made from a widget that haven't reached the server yet stay visible.
        for log in WidgetStore.readPending() {
            if let i = snapshot.reading.firstIndex(where: { $0.id == log.shelfEntryId }), snapshot.reading[i].percent < log.percent {
                snapshot.reading[i].percent = log.percent
            }
        }
        if WidgetStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        pruneCovers(keeping: Set(books.compactMap(\.coverFile) + (finished + shelfBooks).compactMap(\.coverFile)))
        return palettes.missing
    }

    /// The last seven days as the widgets draw them, a day fixed on Stats included.
    nonisolated static func days(of stats: ReadingStats) -> [WidgetSnapshot.Day] {
        let fixed = Set((stats.streakFix?.days ?? []).filter { $0.state == .fixed }.map(\.date))
        return stats.lastSevenDays.map {
            .init(date: $0.date, pages: $0.pages, seconds: $0.seconds, percent: $0.percent, listenedPages: $0.listenedPages,
                  fixed: fixed.contains($0.date) ? true : nil)
        }
    }

    // MARK: The bookshelf widget's shelves

    /// The shelves a bookshelf widget can show besides this year's, with the books that have a
    /// chance of fitting (the latest finished, or the first in the reader's order).
    private static func shelves(of shelf: ShelfModel) -> [(id: String, name: String, count: Int, entries: [ShelfEntry])] {
        typealias ID = WidgetSnapshot.ShelfID
        let limit = WidgetSnapshot.shelfLimit
        // Oldest first; books finished on the same day (or on no known day) by their last change.
        let read = shelf.finished.sorted { a, b in
            let fa = a.finishedOn ?? "", fb = b.finishedOn ?? ""
            return fa != fb ? fa < fb : a.updatedAt < b.updatedAt
        }
        // Four and a half or five stars.
        let favorites = read.filter { ($0.rating ?? 0) >= 9 }
        let want = Bookcase.inLibraryOrder(Bookcase.sort(shelf.upNext, by: .recent), shelf.libraryOrder)
        let reading = shelf.reading
        var all: [(id: String, name: String, count: Int, entries: [ShelfEntry])] = [
            (ID.read, "", read.count, Array(read.suffix(limit))),
            (ID.favorites, "", favorites.count, Array(favorites.suffix(limit))),
            // The first one leans at the end of the shelf (the snapshot's `reading`).
            (ID.reading, "", reading.count, Array(reading.dropFirst().prefix(limit))),
            (ID.wantToRead, "", want.count, Array(want.prefix(limit))),
        ]
        let byId = Dictionary(shelf.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for collection in shelf.collections {
            let entries = collection.entryIds.compactMap { byId[$0] }
            all.append((collection.id.uuidString.lowercased(), collection.name, entries.count, Array(entries.prefix(limit))))
        }
        return all
    }

    private static func spine(for entry: ShelfEntry, tint: String?, palette: Spines.Palette?, genres: [String: String],
                              library: LibraryStore) -> WidgetSnapshot.Spine {
        let series = SeriesShelf.placement(entry.bookcaseSeries)
        return WidgetSnapshot.Spine(title: entry.book.title, tint: tint, author: entry.book.authors.first, pages: entry.bookcasePages,
                                    genre: series.flatMap { genres[$0.key] } ?? entry.bookcaseGenre, palette: palette, id: entry.id, coverFile: shelfCoverFile(for: entry, library: library),
                                    finishedOn: entry.finishedOn, series: series?.key, seriesPlace: series?.position)
    }

    /// Big enough for a cover on the bookshelf widget (up to ~85pt wide at 3x).
    private static let shelfCoverWidth: CGFloat = 260

    /// The file a book's small cover goes in, whether or not it has been saved yet.
    private static func shelfCoverFile(for entry: ShelfEntry, library: LibraryStore) -> String? {
        coverSource(own: entry.ownCoverUrl, localFile: library.entryCoverFile(for: entry), book: entry.book.coverUrl)
            .map { coverKey(bookId: entry.bookId, source: $0) + "-260.jpg" }
    }

    /// Saves the small covers the bookshelf widget is missing, after the snapshot so nothing waits
    /// for them, then redraws it. Each is saved once, so a stopped run carries on next time.
    private static func storeShelfCovers(shelf: ShelfModel, library: LibraryStore) async {
        guard let dir = WidgetStore.coversDirectory, shelf.loadedAt != nil, let snapshot = WidgetStore.read() else { return }
        let byId = Dictionary(shelf.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // This year's first: it's what a new widget shows.
        var asked = Set<String>()
        var added = 0
        for book in (snapshot.finished ?? []).reversed() + (snapshot.shelfBooks ?? []) {
            guard !Task.isCancelled else { break }
            guard let name = book.coverFile, asked.insert(name).inserted, let entry = book.id.flatMap({ byId[$0] }) else { continue }
            let url = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) { continue }
            let pixels = Int(shelfCoverWidth * 1.6)
            let source = coverSource(own: entry.ownCoverUrl, localFile: library.entryCoverFile(for: entry), book: entry.book.coverUrl)
            var image: UIImage?
            if source?.hasPrefix("file:") == true, let local = library.readable(for: entry.id) {
                image = await library.fullCoverImage(for: local, maxPixels: pixels)
            }
            if image == nil, let remote = entry.coverUrl.flatMap(URL.init) {
                image = await CoverImages.image(for: remote, maxPixels: pixels, upscale: false, detail: .catalog)
            }
            guard let image, let data = downsized(image, width: shelfCoverWidth).jpegData(compressionQuality: 0.85) else { continue }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? data.write(to: url, options: .atomic)) != nil { added += 1 }
        }
        if added > 0 { WidgetCenter.shared.reloadTimelines(ofKind: "YearShelf") }
    }

    /// The spine colors the Library draws with (SpineColors), remembered between launches so the
    /// shelf doesn't change color each time the app starts and asks for them again.
    private struct SpinePalettes {
        private static let key = "widgetSpinePalettes"
        private let remembered: [String: Spines.Palette]
        private var used: [String: Spines.Palette] = [:]
        /// A cover was asked for whose colors aren't known.
        private(set) var missing = false

        init() {
            remembered = UserDefaults.standard.data(forKey: Self.key)
                .flatMap { try? JSONDecoder().decode([String: Spines.Palette].self, from: $0) } ?? [:]
        }

        @MainActor mutating func of(_ address: String?) -> Spines.Palette? {
            guard let address, !address.isEmpty else { return nil }
            guard let palette = SpineColors.shared.palettes[address] ?? remembered[address] else {
                missing = true
                return nil
            }
            used[address] = palette
            return palette
        }

        /// Keeps only the colors on the widgets now.
        func save() {
            guard used != remembered, let data = try? JSONEncoder().encode(used) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// Lets widget logs reach the server: the app's flush asks the signed-in client for a fresh
    /// token, and the token is shared with the widget extension (see `WidgetAuth`).
    static func connect(api: AuroraAPI) {
        self.api = api
        WidgetActions.freshAuth = {
            guard let session = try? await api.client.auth.session else { return nil }
            return await MainActor.run { storeAuth(session) }
        }
    }

    /// Shares the session's access token with the widgets; nil (signed out) removes it.
    @discardableResult
    static func storeAuth(_ session: Session?) -> WidgetAuth? {
        guard WidgetStore.isAvailable else { return nil }
        guard let session, let url = AppConfig.supabaseURL, let key = AppConfig.supabaseKey else {
            WidgetStore.writeAuth(nil)
            return nil
        }
        let auth = WidgetAuth(url: url, key: key, token: session.accessToken, expiresAt: Date(timeIntervalSince1970: session.expiresAt))
        WidgetStore.writeAuth(auth)
        return auth
    }

    // MARK: Chapters

    private static var api: AuroraAPI?
    /// Chapter lists by book, kept for a few hours: they rarely change, and the widgets are
    /// rewritten after every sync and whenever the app goes to the background.
    private static var chapterCache: [UUID: (at: Date, marks: Marks)] = [:]

    private struct Marks {
        var marks: [WidgetSnapshot.ChapterMark]
        /// The narration's length, when the marks carry its audio times.
        var audioSeconds: Int?
    }

    /// The book's chapters as shares of the book, with audio times when the reader's
    /// narration is the one the list was made from. Nil when there's no list (or no network).
    private static func chapterMarks(for entry: ShelfEntry) async -> Marks? {
        if let cached = chapterCache[entry.bookId], Date().timeIntervalSince(cached.at) < 6 * 3600 {
            return cached.marks.marks.isEmpty ? nil : cached.marks
        }
        guard let api, let loaded = try? await api.chapterLists(bookId: entry.bookId) else {
            return chapterCache[entry.bookId].flatMap { $0.marks.marks.isEmpty ? nil : $0.marks }
        }
        let merged = Chapters.merge(loaded.lists)
        let sameNarration = Chapters.sameAudioEdition(book: loaded.lists.audioSeconds, listener: entry.totalSeconds)
        let all = merged.map {
            WidgetSnapshot.ChapterMark(title: $0.title, start: $0.startPercent, end: $0.endPercent,
                                       audioStart: sameNarration ? $0.audioStart : nil, audioEnd: sameNarration ? $0.audioEnd : nil)
        }
        let marks = Marks(marks: all, audioSeconds: sameNarration && all.contains { $0.audioStart != nil } ? loaded.lists.audioSeconds : nil)
        chapterCache[entry.bookId] = (Date(), marks)
        return all.isEmpty ? nil : marks
    }

    // MARK: Cover tints

    private static let tintsKey = "widgetCoverTints"

    /// The cover's average colour as "#RRGGBB" (for glows), worked out once per cover and remembered.
    private static func tint(for entry: ShelfEntry, source: String?, coverFile: String?) async -> String? {
        await colour(for: entry, source: source, coverFile: coverFile, cacheKey: tintsKey, from: averageHex)
    }

    private static let spineTintsKey = "widgetSpineTints"

    /// The cover's main colour as "#RRGGBB" (for its spine on the bookshelf), remembered the same way.
    private static func spineTint(for entry: ShelfEntry, source: String?, coverFile: String?) async -> String? {
        await colour(for: entry, source: source, coverFile: coverFile, cacheKey: spineTintsKey, from: spineHex)
    }

    /// Remembered per book AND per picture, so choosing other cover art recolours its spine and glow.
    private static func colour(for entry: ShelfEntry, source: String?, coverFile: String?, cacheKey: String, from: (UIImage) -> String?) async -> String? {
        guard let source else { return nil }
        let key = coverKey(bookId: entry.bookId, source: source)
        var cache = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: String] ?? [:]
        if let hex = cache[key] { return hex }
        var image = WidgetStore.coverImage(coverFile)
        if image == nil, let remote = entry.coverUrl.flatMap(URL.init) {
            image = await CoverLoader.image(for: remote)
        }
        guard let image, let hex = from(image) else { return nil }
        cache[key] = hex
        if cache.count > 400 { cache = [key: hex] }
        UserDefaults.standard.set(cache, forKey: cacheKey)
        return hex
    }

    /// The colour the cover reads as (its biggest patch of one colour; see `SpineColour.dominant`).
    /// The average would do for one book, but a shelf of averages is all the same muddy brown.
    static func spineHex(_ image: UIImage) -> String? {
        guard let cg = image.cgImage else { return nil }
        let width = 24, height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            // R, G, B, A bytes in that order.
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? SpineColour.dominant(rgba: pixels) : nil
    }

    static func averageHex(_ image: UIImage) -> String? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let tiny = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        guard let cg = tiny.cgImage, let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
              CFDataGetLength(data) >= 3 else { return nil }
        let info = cg.bitmapInfo
        let alphaFirst = [CGImageAlphaInfo.premultipliedFirst, .first, .noneSkipFirst].contains(cg.alphaInfo)
        let little = info.contains(.byteOrder32Little)
        // BGRA (little-endian, alpha first) is the common case on iOS.
        let (r, g, b): (UInt8, UInt8, UInt8)
        if little && alphaFirst {
            (r, g, b) = (bytes[2], bytes[1], bytes[0])
        } else if alphaFirst {
            (r, g, b) = (bytes[1], bytes[2], bytes[3])
        } else {
            (r, g, b) = (bytes[0], bytes[1], bytes[2])
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Which picture a copy's cover is, as the app shows it: the reader's own pick first, then the
    /// book file's cover where that is what shows (`LibraryStore.entryCoverFile`), then the
    /// book's. Nil when there's none.
    nonisolated static func coverSource(own: String?, localFile: String?, book: String?) -> String? {
        if let own, !own.isEmpty { return own }
        if let localFile, !localFile.isEmpty { return "file:" + localFile }
        if let book, !book.isEmpty { return book }
        return nil
    }

    /// A name for one book's one picture: a new picture (other cover art chosen, or a cover fixed
    /// on the server) gets a new name, so the widgets never keep showing the old one.
    nonisolated static func coverKey(bookId: UUID, source: String) -> String {
        // FNV-1a: short, and the same on every launch (Swift's own hashValue isn't).
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in source.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return "\(bookId.uuidString.lowercased())-\(String(hash, radix: 16))"
    }

    /// Saves a downsized copy of the cover into the App Group, once per picture. Returns its file name.
    private static func storeCover(for entry: ShelfEntry, source: String?, local: LocalBook?, library: LibraryStore) async -> String? {
        guard let dir = WidgetStore.coversDirectory, let source else { return nil }
        // "-1100d": older saves were 600px or smaller, came before full-size art and upscaling
        // (PR 214), or held Apple Books' copy of the art, which Apple's Search API terms keep
        // for pages that promote the book. This name makes new ones; the old files are pruned.
        let name = coverKey(bookId: entry.bookId, source: source) + "-1100d.jpg"
        let url = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return name }
        var image: UIImage?
        // Full resolution (the cached app copies are decoded at 900px tall, too soft for a tile).
        if source.hasPrefix("file:"), let local { image = await library.fullCoverImage(for: local, maxPixels: fullPixels) }
        if image == nil, let remote = (source.hasPrefix("file:") ? entry.book.coverUrl : source).flatMap(URL.init) {
            // Full-size art for the same cover, but no upscaling yet: real art below wins.
            image = await CoverImages.image(for: remote, maxPixels: fullPixels, upscale: false)
        }
        // An imported book file often has the same art bigger than Open Library's (~500px tall).
        if !source.hasPrefix("file:"), let small = image, let local,
           let fileCover = await library.fullCoverImage(for: local, maxPixels: fullPixels),
           SamePicture.isSame(fileCover, as: small) {
            image = fileCover
        }
        // Still small with no real art anywhere bigger: sharpen it on the phone (iOS 26+).
        if let small = image, let cg = small.cgImage, CoverUpscaler.shouldUpscale(pixelHeight: cg.height, maxPixels: fullPixels),
           let big = await CoverUpscaler.upscale(small) {
            image = big
        }
        guard let image, let data = downsized(image).jpegData(compressionQuality: 0.9) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        return name
    }

    private static func downsized(_ image: UIImage, width: CGFloat = coverWidth) -> UIImage {
        guard image.size.width > width else { return image }
        let size = CGSize(width: width, height: (image.size.height * width / image.size.width).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func pruneCovers(keeping: Set<String>) {
        guard let dir = WidgetStore.coversDirectory,
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for file in files where !keeping.contains(file) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
        }
    }
}
