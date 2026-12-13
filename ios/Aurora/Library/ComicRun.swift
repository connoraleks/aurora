import Foundation

/// Comic files on this phone as runs of a series: which issue comes after which, and
/// what to read next.
enum ComicRun {
    /// Where a comic sits in its series: by issue number, or by volume for collected
    /// editions. Issues and volumes of the same series are separate runs.
    struct Place: Equatable {
        let series: String
        let isVolume: Bool
        let value: Double
    }

    static func place(of book: LocalBook) -> Place? {
        guard let comic = book.comic, let series = comic.series else { return nil }
        // "Spider-Man" and "Spider Man" are the same series.
        let key = String(series.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
        guard !key.isEmpty else { return nil }
        if let number = comic.number, let value = Double(number) {
            return Place(series: key, isVolume: false, value: value)
        }
        if let volume = comic.volume {
            return Place(series: key, isVolume: true, value: Double(volume))
        }
        return nil
    }

    /// The rest of `book`'s run on this phone, in reading order.
    private static func run(of place: Place, in books: [LocalBook]) -> [(book: LocalBook, value: Double)] {
        books
            .compactMap { other -> (book: LocalBook, value: Double)? in
                guard let theirs = Self.place(of: other), theirs.series == place.series, theirs.isVolume == place.isVolume else { return nil }
                return (other, theirs.value)
            }
            .sorted { ($0.value, $0.book.addedAt) < ($1.value, $1.book.addedAt) }
    }

    /// The issue (or volume) after `book` that's on this phone: #13 after #12, or the
    /// nearest later one when the run has gaps.
    static func next(after book: LocalBook, in books: [LocalBook]) -> LocalBook? {
        guard let place = place(of: book) else { return nil }
        return run(of: place, in: books).first { $0.value > place.value && $0.book.id != book.id }?.book
    }

    static func isFinished(_ book: LocalBook) -> Bool { book.percent >= 99.5 }

    /// What to pick up next: for each run with a finished issue, the one after the latest
    /// finished, unless it's finished too. Most recently read runs first.
    static func upNext(in books: [LocalBook]) -> [LocalBook] {
        var seen: [Place] = []
        var found: [(book: LocalBook, readAt: Date)] = []
        for book in books {
            guard let place = place(of: book) else { continue }
            let runKey = Place(series: place.series, isVolume: place.isVolume, value: 0)
            guard !seen.contains(runKey) else { continue }
            seen.append(runKey)
            let issues = run(of: place, in: books)
            guard let lastFinished = issues.last(where: { isFinished($0.book) }),
                  let next = issues.first(where: { $0.value > lastFinished.value }),
                  !isFinished(next.book) else { continue }
            found.append((next.book, lastFinished.book.lastOpenedAt ?? lastFinished.book.addedAt))
        }
        return found.sorted { $0.readAt > $1.readAt }.map(\.book)
    }
}
