import SwiftUI

// The club race line and leaderboard. Mirrors src/domain/race.ts and
// src/components/race-line.tsx. Positions only, never anything from the book.

/// One member's place in the club read (`club_race`).
struct RaceRow: Decodable, Identifiable {
    let userId: UUID
    let progressPercent: Double
    let status: String
    let weekAgoPercent: Double

    var id: UUID { userId }
    var finished: Bool { status == "finished" }
    /// Where to draw them, 0...100.
    var position: Double { finished ? 100 : min(100, max(0, progressPercent)) }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case progressPercent = "progress_percent"
        case status
        case weekAgoPercent = "week_ago_percent"
    }

    /// Clubmates who moved from behind you to ahead of you in the last week.
    static func passedYou(_ rows: [RaceRow], me: UUID?) -> [UUID] {
        guard let mine = rows.first(where: { $0.userId == me }),
              !mine.finished, mine.progressPercent > 0, mine.progressPercent < 100 else { return [] }
        return rows
            .filter { $0.userId != me && $0.progressPercent > mine.progressPercent && $0.weekAgoPercent < mine.progressPercent }
            .sorted { $0.progressPercent > $1.progressPercent }
            .map(\.userId)
    }

    struct Marker: Identifiable {
        let row: RaceRow
        let stack: Int
        var id: UUID { row.userId }
    }

    /// People within `gap` percent of each other stack upwards; the cluster's leader sits on the line.
    static func markers(_ rows: [RaceRow], gap: Double = 6) -> [Marker] {
        var result: [Marker] = []
        var anchor = Double.infinity
        var stack = 0
        for row in rows.sorted(by: { $0.position > $1.position }) {
            if anchor - row.position < gap {
                stack += 1
            } else {
                anchor = row.position
                stack = 0
            }
            result.append(Marker(row: row, stack: stack))
        }
        return result
    }
}

/// One member's line on the leaderboard (`club_leaderboard`).
struct BoardRow: Decodable, Identifiable {
    let userId: UUID
    let daysThisWeek: Int
    let booksThisYear: Int
    let streak: Int

    var id: UUID { userId }

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case daysThisWeek = "days_this_week"
        case booksThisYear = "books_this_year"
        case streak
    }

    /// Most days read this week first, then longest streak, then books this year.
    static func ranked(_ rows: [BoardRow]) -> [BoardRow] {
        rows.sorted {
            if $0.daysThisWeek != $1.daysThisWeek { return $0.daysThisWeek > $1.daysThisWeek }
            if $0.streak != $1.streak { return $0.streak > $1.streak }
            return $0.booksThisYear > $1.booksThisYear
        }
    }
}

extension AuroraAPI {
    func clubRace(clubBookId: UUID) async throws -> [RaceRow] {
        struct Params: Encodable { let p_club_book: UUID }
        return try await client.rpc("club_race", params: Params(p_club_book: clubBookId)).execute().value
    }

    func clubLeaderboard(clubId: UUID) async throws -> [BoardRow] {
        struct Params: Encodable { let p_club: UUID; let p_tz: String }
        let rows: [BoardRow] = try await client
            .rpc("club_leaderboard", params: Params(p_club: clubId, p_tz: TimeZone.current.identifier))
            .execute()
            .value
        return BoardRow.ranked(rows)
    }
}

/// Everyone in the club on one line, photos at their place, 🏁 at the end. `filled` colors the
/// line up to you and leaves the flag off: the club's room, where it stands right under the book.
struct RaceLineView: View {
    let rows: [RaceRow]
    let club: AuroraAPI.ClubDetail
    let me: UUID?
    var readingIds: Set<UUID> = []
    var filled = false

    private let photo: CGFloat = 28
    private let step: CGFloat = 30

    var body: some View {
        let markers = RaceRow.markers(rows)
        let tallest = CGFloat(markers.map { $0.stack }.max() ?? 0)
        let passed = RaceRow.passedYou(rows, me: me)
        let mine = filled ? markers.first { $0.row.userId == me }?.row.position ?? 0 : 0
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let usable = max(1, geo.size.width - photo)
                ZStack(alignment: .bottomLeading) {
                    Capsule().fill(Theme.surfaceSunken)
                        .frame(height: 5)
                        .overlay(alignment: .leading) {
                            if mine > 0 {
                                Capsule().fill(.pageAccent).frame(width: photo / 2 + CGFloat(mine / 100) * usable)
                            }
                        }
                        .padding(.horizontal, filled ? 0 : photo / 2)
                        // Photos sit 4 up, so their middle is 4 + photo / 2: the line runs through it.
                        .padding(.bottom, 4 + photo / 2 - 2.5)
                    ForEach(markers) { m in
                        avatar(for: m.row.userId)
                            .offset(x: CGFloat(m.row.position / 100) * usable, y: -(4 + CGFloat(m.stack) * step))
                            .zIndex(m.row.userId == me ? 10 : Double(5 - m.stack))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(height: 44 + tallest * step)
            .overlay(alignment: .bottomTrailing) {
                if !filled { Text("🏁").font(.footnote).offset(x: 14, y: -(4 + photo / 2 - 9)) }
            }
            .padding(.trailing, filled ? 0 : 14)
            .accessibilityElement()
            .accessibilityLabel(markers.map { "\(name($0.row.userId)) \($0.row.finished ? "finished" : Percent.text($0.row.position))" }.joined(separator: ", "))

            if let first = passed.first {
                Text(passed.count == 1
                    ? "🏃 \(firstName(first)) passed you this week."
                    : "🏃 \(firstName(first)) and \(passed.count - 1) other\(passed.count > 2 ? "s" : "") passed you this week.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
    }

    @ViewBuilder
    private func avatar(for userId: UUID) -> some View {
        let member = club.members.first { $0.userId == userId }
        let ring = userId == me ? Theme.accent : readingIds.contains(userId) ? Theme.success : Theme.lineStrong
        let image = AvatarImage(url: member?.profile?.avatarUrl, name: member?.name ?? "?")
            .frame(width: photo, height: photo)
            .font(.system(size: 11))
            .padding(2)
            .overlay(Circle().strokeBorder(ring, lineWidth: userId == me || readingIds.contains(userId) ? 2 : 1))
        if let username = member?.profile?.username {
            NavigationLink(value: PersonRoute(username: username)) { image }.buttonStyle(.plain)
        } else {
            image
        }
    }

    private func name(_ id: UUID) -> String { id == me ? "You" : club.name(of: id) }
    private func firstName(_ id: UUID) -> String { Words.firstName(club.name(of: id)) }
}

/// Days read this week, current streak and books this year, best first.
struct LeaderboardView: View {
    let rows: [BoardRow]
    let club: AuroraAPI.ClubDetail
    let me: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At accessibility sizes the numbers take the whole line, which cut every name to "…",
    /// so the name gets a line of its own with its numbers underneath.
    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        if rows.isEmpty {
            Text("Nobody has logged any reading yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
        } else {
            // Rows of one line each, not a Grid: the name takes the spare width and the three
            // number columns keep theirs, so the numbers end on the card's edge at every width.
            // (In a Grid they stopped about 70 points short of it, whatever was made flexible.)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("Reader").frame(maxWidth: .infinity, alignment: .leading)
                    // Column labels stay whole ("Day/s" and "Boo/ks" at large sizes).
                    column(.days) { Text("Days") }
                    column(.streak) { Text("Streak") }
                    column(.books) { Text("Books") }
                }
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    rowLayout {
                        HStack(spacing: 8) {
                            Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint).frame(width: 16, alignment: .leading)
                            let member = club.members.first { $0.userId == row.userId }
                            PersonLink(username: member?.profile?.username, reach: 5) {
                                HStack(spacing: 8) {
                                    AvatarImage(url: member?.profile?.avatarUrl, name: member?.name ?? "?")
                                        .frame(width: 24, height: 24)
                                        .font(.system(size: 10))
                                    Text(row.userId == me ? "You" : Words.firstName(club.name(of: row.userId)))
                                        .lineLimit(1)
                                }
                                // With the reach and the gap between rows, each is a 44 pt tap.
                                .frame(minHeight: 34)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 12) {
                            column(.days) { Text("\(row.daysThisWeek)/7") }
                            // The flame stays put and the number is right-aligned in a two-digit slot, so the
                            // flames line up down the column whatever the streak.
                            column(.streak) {
                                HStack(spacing: 4) {
                                    Text(row.streak > 0 ? "🔥" : " ").font(.footnote)
                                    ZStack(alignment: .trailing) {
                                        Text("00").hidden()
                                        Text(row.streak > 0 ? "\(row.streak)" : "–")
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(row.streak > 0 ? "\(row.streak)-day streak" : "No streak")
                            }
                            column(.books) { Text("\(row.booksThisYear)") }
                        }
                    }
                    .font(.subheadline.monospacedDigit().weight(row.userId == me ? .semibold : .regular))
                    .foregroundStyle(Theme.ink)
                }
            }
            // A four-column table: past the first accessibility size it was wider than the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    private enum Column {
        case days, streak, books

        var heading: String {
            switch self {
            case .days: "Days"
            case .streak: "Streak"
            case .books: "Books"
            }
        }

        /// The widest thing a row puts in this column.
        var widest: String {
            switch self {
            case .days: "7/7"
            case .streak: "🔥 000"
            case .books: "000"
            }
        }
    }

    /// One cell of a number column, right-aligned. Every cell of a column is as wide as its
    /// heading or its widest value, whichever is wider, so the column lines up down the rows
    /// without a Grid to size it.
    private func column<Content: View>(_ kind: Column, @ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .trailing) {
            Text(kind.heading).font(.caption).hidden()
            Text(kind.widest).font(.subheadline.monospacedDigit().weight(.semibold)).hidden()
            content()
        }
        .fixedSize()
    }
}
