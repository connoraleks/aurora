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

    /// "Ana 71%, You 42%": the line for VoiceOver, furthest ahead first.
    static func spoken(_ rows: [RaceRow], me: UUID?, name: (UUID) -> String) -> String {
        spots(rows, me: me).flatMap { spot in
            spot.userIds.map { "\(name($0)) \(spot.position >= 100 ? "finished" : Percent.text(spot.position))" }
        }.joined(separator: ", ")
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

    /// One person's photo on the line, or several people standing behind one "+4".
    struct Spot: Identifiable, Equatable {
        let userIds: [UUID]
        /// 0...100, their real place in the book.
        let position: Double
        var id: UUID { userIds[0] }
    }

    /// This many at the same place all get a photo; more than that and only the first three do.
    private static let together = 4

    /// Who stands on the line, furthest ahead first (`raceSpots` on the website). When a crowd is
    /// at the same place, three of them show and the rest are one "+4". You come first among
    /// people at your place.
    static func spots(_ rows: [RaceRow], me: UUID?) -> [Spot] {
        let places = Dictionary(grouping: rows) { Percent.whole($0.position) }
        return places.keys.sorted(by: >).flatMap { place -> [Spot] in
            let ahead = places[place, default: []].sorted { $0.position > $1.position }
            let here = ahead.filter { $0.userId == me } + ahead.filter { $0.userId != me }
            let shown = here.count > together ? 3 : here.count
            let rest = here.dropFirst(shown)
            return here.prefix(shown).map { Spot(userIds: [$0.userId], position: $0.position) }
                + (rest.last.map { [Spot(userIds: rest.map(\.userId), position: $0.position)] } ?? [])
        }
    }

    /// How far along a line this long each photo's middle goes (`raceLeft` on the website). The one
    /// ahead keeps their real place and whoever is close behind steps back until the photos stand
    /// side by side; at the start of the line, where there is no room behind, people line up
    /// forward instead. Only a club too big for the width squeezes them closer than `gap`.
    static func places(_ spots: [Spot], width: CGFloat, gap: CGFloat) -> [CGFloat] {
        let gap = min(gap, width / CGFloat(max(1, spots.count - 1)))
        var ahead = CGFloat.infinity
        return spots.enumerated().map { index, spot in
            ahead = min(CGFloat(spot.position / 100) * width, ahead - gap)
            return max(CGFloat(spots.count - 1 - index) * gap, ahead)
        }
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

/// The line and everyone's photo on it, for the club's screens and a book's page. Photos never
/// cover each other: people close together stand side by side, all of them on the line.
struct RaceTrack<Face: View>: View {
    let rows: [RaceRow]
    let me: UUID?
    /// How wide one face is, its ring included.
    let photo: CGFloat
    /// Colors the line up to you.
    var filled = false
    var track: Color = Theme.surfaceSunken
    let name: (UUID) -> String
    @ViewBuilder let face: (UUID) -> Face

    var body: some View {
        let spots = RaceRow.spots(rows, me: me)
        let mine = filled ? spots.first { $0.id == me }?.position ?? 0 : 0
        GeometryReader { geo in
            let usable = max(1, geo.size.width - photo)
            let places = RaceRow.places(spots, width: usable, gap: photo + 2)
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                    .frame(height: 5)
                    .overlay(alignment: .leading) {
                        if mine > 0 {
                            Capsule().fill(.pageAccent).frame(width: photo / 2 + CGFloat(mine / 100) * usable)
                        }
                    }
                    .padding(.horizontal, filled ? 0 : photo / 2)
                ForEach(Array(zip(spots, places)), id: \.0.id) { spot, place in
                    Group {
                        if spot.userIds.count > 1 { more(spot.userIds.count) } else { face(spot.id) }
                    }
                    .frame(width: photo, height: photo)
                    // Solid underneath: the tint behind an initial is see-through, and the line would show.
                    .background(Circle().fill(Theme.bg))
                    .offset(x: place)
                    .zIndex(spot.id == me ? 101 : spot.position)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityElement()
        .accessibilityLabel(RaceRow.spoken(rows, me: me, name: name))
    }

    private func more(_ count: Int) -> some View {
        Text("+\(Words.formatCount(count))")
            .font(.system(size: photo * 0.38, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(2)
            .frame(width: photo, height: photo)
            .background(Circle().fill(Theme.surfaceRaised))
            .overlay(Circle().strokeBorder(Theme.lineStrong, lineWidth: 1))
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

    var body: some View {
        let passed = RaceRow.passedYou(rows, me: me)
        VStack(alignment: .leading, spacing: 10) {
            // The flag stands after the line, clear of whoever has finished.
            HStack(spacing: 4) {
                RaceTrack(rows: rows, me: me, photo: photo + 4, filled: filled, name: { name($0) }) { avatar(for: $0) }
                if !filled { Text("🏁").font(.footnote).accessibilityHidden(true) }
            }
            .frame(height: 44)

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
