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
        let stats = shelf.stats
        var books: [WidgetSnapshot.Book] = []
        for entry in shelf.reading.prefix(6) {
            let estimate = stats?.estimate(for: entry.id)
            let local = library.books.first { $0.shelfEntryId == entry.id }
            let cover = await storeCover(for: entry, local: local, library: library)
            books.append(.init(
                id: entry.id,
                bookId: entry.bookId,
                title: entry.book.title,
                authors: entry.book.authors,
                percent: entry.progressPercent,
                remaining: estimate?.remaining,
                finishText: stats.flatMap { estimate?.finishText(today: $0.today) },
                coverFile: cover
            ))
        }
        let goal = stats?.goal.map {
            WidgetSnapshot.Goal(year: stats?.year.year ?? Calendar.current.component(.year, from: Date()), target: $0.target, finished: $0.finished, paceText: $0.description)
        }
        let streak = stats.map { WidgetSnapshot.Streak(current: $0.streaks.current, atRisk: $0.streaks.atRisk, day: $0.today) }
        let snapshot = WidgetSnapshot(reading: books, goal: goal, streak: streak, updatedAt: Date())
        if WidgetStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        pruneCovers(keeping: Set(books.compactMap(\.coverFile)))
    }

    /// Saves a downsized cover for the book into the App Group, once. Returns its file name.
    private static func storeCover(for entry: ShelfEntry, local: LocalBook?, library: LibraryStore) async -> String? {
        guard let dir = WidgetStore.coversDirectory else { return nil }
        let name = "\(entry.bookId.uuidString.lowercased()).jpg"
        let url = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) { return name }
        var image = local.flatMap { library.coverImage(for: $0) }
        if image == nil, let remote = entry.book.coverUrl.flatMap(URL.init) {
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
