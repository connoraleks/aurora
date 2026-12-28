import Foundation

/// Ratings, moods and pace, mirroring `src/domain/reviews.ts` and the reviews migration.
enum Review {
    static let moods = [
        "adventurous", "challenging", "dark", "emotional", "funny", "hopeful", "informative",
        "inspiring", "lighthearted", "mysterious", "reflective", "relaxing", "sad", "tense",
    ]
    static let maxMoods = 5
    /// Once that many are picked, so a tap on another isn't left unanswered. Same words as the website.
    static let moodsFull = "That's \(maxMoods). Take one off to pick another."
    static let paces = ["slow", "medium", "fast"]
    static let maxReviewLength = 5000

    /// Ratings are stored 1–10 (half stars); shown as 0.5–5.
    static func toStars(_ rating: Int) -> Double { Double(rating) / 2 }

    static func formatStars(_ rating: Int) -> String {
        let stars = toStars(rating)
        let text = stars == stars.rounded() ? String(Int(stars)) : String(format: "%.1f", stars)
        return "\(text) \(stars == 1 ? "star" : "stars")"
    }

    /// Average of 1–10 ratings in stars, to one decimal, or nil with none.
    static func averageStars(_ ratings: [Int?]) -> Double? {
        let rated = ratings.compactMap { $0 }
        guard !rated.isEmpty else { return nil }
        let avg = Double(rated.reduce(0, +)) / Double(rated.count) / 2
        return (avg * 10).rounded() / 10
    }

    /// The moods mentioned most across reviews, most common first.
    static func topMoods(_ lists: [[String]], limit: Int = 3) -> [String] {
        var counts: [String: Int] = [:]
        for list in lists {
            for mood in list where moods.contains(mood) { counts[mood, default: 0] += 1 }
        }
        return counts.keys
            .sorted { a, b in
                counts[a]! != counts[b]! ? counts[a]! > counts[b]! : moods.firstIndex(of: a)! < moods.firstIndex(of: b)!
            }
            .prefix(limit)
            .map { $0 }
    }
}
