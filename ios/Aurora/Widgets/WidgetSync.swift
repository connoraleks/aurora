import Foundation
import UIKit
import WidgetKit

/// Keeps the Home Screen and Lock Screen widgets current: after the shelf or stats load,
/// writes a `WidgetSnapshot` (plus small cover JPEGs) to the App Group and asks WidgetKit
/// to reload. Does nothing when the build has no App Group (free Personal Team).
@MainActor
enum WidgetSync {
    /// Covers are drawn at most ~120pt wide in a widget; 360px covers @3x.
    private static let coverWidth: CGFloat = 360

    static func update(shelf: ShelfModel, library: LibraryStore) async {
        guard WidgetStore.isAvailable, shelf.loadedAt != nil else { return }
        await WidgetActions.flush()
        let stats = shelf.stats
        var books: [WidgetSnapshot.Book] = []
        for entry in shelf.reading.prefix(6) {
            let estimate = stats?.estimate(for: entry.id)
            let local = library.books.first { $0.shelfEntryId == entry.id }
            let cover = await storeCover(for: entry, local: local, library: library)
            let tint = await tint(for: entry, coverFile: cover)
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
                tint: tint
            ))
        }
        let goal = stats?.goal.map {
            WidgetSnapshot.Goal(year: stats?.year.year ?? Calendar.current.component(.year, from: Date()), target: $0.target, finished: $0.finished, paceText: $0.description)
        }
        let streak = stats.map { WidgetSnapshot.Streak(current: $0.streaks.current, atRisk: $0.streaks.atRisk, day: $0.today) }
        let rings = stats?.rings?.map {
            WidgetSnapshot.Ring(key: $0.key, label: $0.label, value: $0.value, target: $0.target, caption: $0.caption)
        }
        var finished: [WidgetSnapshot.Spine] = []
        let year = String(stats?.year.year ?? Calendar.current.component(.year, from: Date()))
        let finishedThisYear = shelf.finished
            .filter { $0.finishedOn?.hasPrefix(year) ?? false }
            .sorted { ($0.finishedOn ?? "") < ($1.finishedOn ?? "") }
            .suffix(60)
        for entry in finishedThisYear {
            finished.append(.init(title: entry.book.title, tint: await tint(for: entry, coverFile: nil)))
        }
        var snapshot = WidgetSnapshot(reading: books, goal: goal, streak: streak, updatedAt: Date(), rings: rings, finished: finished)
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
        pruneCovers(keeping: Set(books.compactMap(\.coverFile)))
    }

    /// Saves widget logs with the signed-in client. Called once the user is signed in.
    static func connect(api: AuroraAPI) {
        WidgetActions.send = { log in try await api.logFromWidget(log) }
        WidgetActions.remove = { id in try await api.deleteProgressEvent(id) }
    }

    // MARK: Cover tints

    private static let tintsKey = "widgetCoverTints"

    /// The cover's average colour as "#RRGGBB", worked out once per book and remembered.
    private static func tint(for entry: ShelfEntry, coverFile: String?) async -> String? {
        let key = entry.bookId.uuidString.lowercased()
        var cache = UserDefaults.standard.dictionary(forKey: tintsKey) as? [String: String] ?? [:]
        if let hex = cache[key] { return hex }
        var image = WidgetStore.coverImage(coverFile)
        if image == nil, let remote = entry.coverUrl.flatMap(URL.init) {
            image = await CoverLoader.image(for: remote)
        }
        guard let image, let hex = averageHex(image) else { return nil }
        cache[key] = hex
        if cache.count > 400 { cache = [key: hex] }
        UserDefaults.standard.set(cache, forKey: tintsKey)
        return hex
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

    /// Saves a downsized cover for the book into the App Group, once. Returns its file name.
    private static func storeCover(for entry: ShelfEntry, local: LocalBook?, library: LibraryStore) async -> String? {
        guard let dir = WidgetStore.coversDirectory else { return nil }
        let name = "\(entry.bookId.uuidString.lowercased()).jpg"
        let url = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return name }
        var image = local.flatMap { library.coverImage(for: $0) }
        if image == nil, let remote = entry.coverUrl.flatMap(URL.init) {
            image = await CoverLoader.image(for: remote)
        }
        guard let image, let data = downsized(image).jpegData(compressionQuality: 0.82) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        return name
    }

    private static func downsized(_ image: UIImage) -> UIImage {
        guard image.size.width > coverWidth else { return image }
        let size = CGSize(width: coverWidth, height: (image.size.height * coverWidth / image.size.width).rounded())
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

extension AuroraAPI {
    /// Saves a log made from a widget's + button, as if it was logged by hand.
    /// Returns the new row's id, so the widget's Undo can delete it.
    func logFromWidget(_ log: WidgetLog) async throws -> Int? {
        struct Event: Encodable {
            let user_book_id: UUID
            let format: String
            let percent: Double
            let page: Int?
            let position_seconds: Int?
            let source: String
            let created_at: Date
        }
        struct Row: Decodable { let id: Int }
        let row: Row = try await client
            .from("progress_events")
            .insert(Event(
                user_book_id: log.shelfEntryId, format: log.format, percent: min(100, max(0, log.percent)),
                page: log.page, position_seconds: log.positionSeconds, source: "manual", created_at: log.createdAt
            ))
            .select("id")
            .single()
            .execute()
            .value
        return row.id
    }
}
