import Foundation

/// Navigation values for the book awards pages, so any stack can push them.
struct AwardsRoute: Hashable, Codable {}

struct AwardRoute: Hashable, Codable {
    /// "pulitzer" (src/domain/awards.ts).
    let slug: String
    var name = ""
    /// The prize and the decade it opens on (an award on a book's page).
    var category: String? = nil
    var decade: Int? = nil
}

/// What an award's page shows. Nil = the website's first choice.
struct AwardQuery: Hashable {
    enum Show: String, Hashable, CaseIterable {
        case years, winners
        var label: String { self == .years ? "Year by year" : "All winners" }
    }

    let slug: String
    var category: String?
    var view = Show.years
    var decade: Int?
}

/// One award on the list of them.
struct AwardSummary: Decodable, Identifiable, Hashable {
    struct Latest: Decodable, Hashable {
        let year: Int
        let item: Suggestion
    }

    let slug: String
    let name: String
    let about: String
    /// The heading it goes under: "Fiction and nonfiction".
    let group: String
    let latest: Latest?
    let read: Int
    let total: Int
    var id: String { slug }
}

/// One award: a decade of winners and nominees year by year, or every winner by decade.
struct AwardPage: Decodable {
    struct Category: Decodable, Identifiable, Hashable {
        let slug: String
        let name: String
        var id: String { slug }
    }

    let name: String
    let about: String
    let site: String
    let category: String
    let decade: Int
    let categories: [Category]
    let decades: [Int]
    let read: Int
    let total: Int
    let rows: [SuggestionRow]
}

enum Awards {
    /// "You've read 12 of 98 winners" (readLine in src/domain/awards.ts).
    static func readLine(_ read: Int, of total: Int) -> String {
        "You've read \(read) of \(Words.counted(total, "winner"))"
    }
}

extension AuroraAPI {
    func awards() async throws -> [AwardSummary] {
        struct Response: Decodable { let awards: [AwardSummary] }
        return try JSONDecoder().decode(Response.self, from: await webRequest("api/v1/awards")).awards
    }

    func award(_ q: AwardQuery) async throws -> AwardPage {
        var query = [URLQueryItem(name: "view", value: q.view.rawValue)]
        if let category = q.category { query.append(URLQueryItem(name: "category", value: category)) }
        if let decade = q.decade { query.append(URLQueryItem(name: "decade", value: String(decade))) }
        return try JSONDecoder().decode(AwardPage.self, from: await webRequest("api/v1/awards/\(q.slug)", query: query))
    }
}
