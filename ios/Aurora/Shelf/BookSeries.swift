import SwiftUI

/// Series info for a book (filled in by a Hardcover import), mirroring the web book page.
struct BookSeriesInfo: Decodable, Equatable {
    let seriesName: String?
    let seriesSlug: String?
    let seriesPosition: Double?
    let seriesCount: Int?
    let hardcoverSeriesId: LooseID?

    enum CodingKeys: String, CodingKey {
        case seriesName = "series_name", seriesSlug = "series_slug", seriesPosition = "series_position"
        case seriesCount = "series_count", hardcoverSeriesId = "hardcover_series_id"
    }

    /// "Book 3 of 9 in Sherlock Holmes", "Book 2.5 in Discworld", or nil. Same rules as describeSeries on the web.
    var label: String? {
        guard let name = seriesName, !name.isEmpty else { return nil }
        guard let position = seriesPosition, position > 0 else { return "Part of \(name)" }
        let isWhole = position.rounded() == position
        let n = isWhole ? String(Int(position)) : String(position)
        if let count = seriesCount, isWhole, Int(position) <= count {
            return "Book \(n) of \(count) in \(name)"
        }
        return "Book \(n) in \(name)"
    }

    var hardcoverURL: URL? {
        guard let slug = seriesSlug, slug.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://hardcover.app/series/\(slug)")
    }
}

struct SeriesSibling: Decodable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let seriesPosition: Double?

    enum CodingKeys: String, CodingKey { case id, title, seriesPosition = "series_position" }
}

extension AuroraAPI {
    func bookSeries(_ bookId: UUID) async throws -> (BookSeriesInfo, [SeriesSibling])? {
        let rows: [BookSeriesInfo] = try await client
            .from("books")
            .select("series_name, series_slug, series_position, series_count, hardcover_series_id")
            .eq("id", value: bookId.uuidString)
            .limit(1)
            .execute()
            .value
        guard let info = rows.first, info.label != nil else { return nil }
        guard let seriesId = info.hardcoverSeriesId else { return (info, []) }
        let siblings: [SeriesSibling] = try await client
            .from("books")
            .select("id, title, series_position")
            .eq("hardcover_series_id", value: seriesId.value)
            .neq("id", value: bookId.uuidString)
            .order("series_position", ascending: true, nullsFirst: false)
            .limit(12)
            .execute()
            .value
        return (info, siblings)
    }
}

/// "Book 3 of 9 in …", a Hardcover link, and the other books of the series in the catalog.
/// Shows nothing for books that aren't part of a known series.
struct SeriesLineView: View {
    let api: AuroraAPI
    let bookId: UUID
    /// Centered under a title, or leading inside a card.
    var alignment: HorizontalAlignment = .center
    @State private var info: BookSeriesInfo?
    @State private var siblings: [SeriesSibling] = []

    var body: some View {
        VStack(alignment: alignment, spacing: 8) {
            if let info, let label = info.label {
                HStack(spacing: 6) {
                    Text(label)
                    if let url = info.hardcoverURL {
                        Text("·")
                        Link("Hardcover", destination: url).underline()
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(alignment == .leading ? .leading : .center)
                if !siblings.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(siblings) { book in
                                NavigationLink {
                                    BookRouteView(api: api, bookId: book.id)
                                } label: {
                                    Chip(text: Self.siblingLabel(book))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
            }
        }
        .task(id: bookId) {
            if let found = try? await api.bookSeries(bookId) {
                info = found.0
                siblings = found.1
            }
        }
    }

    static func siblingLabel(_ book: SeriesSibling) -> String {
        guard let p = book.seriesPosition else { return book.title }
        let n = p.rounded() == p ? String(Int(p)) : String(p)
        return "#\(n) \(book.title)"
    }
}
