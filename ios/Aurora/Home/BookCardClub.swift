import Foundation
import Supabase
import SwiftUI

/// The club that is reading the book on Home's Continue reading card: where everyone is, and the
/// day it is heading for. The website's is `src/components/continue-reading-club.tsx`.
struct BookCardClub {
    let clubId: UUID
    let clubBookId: UUID
    let bookId: UUID
    /// "Your club meets Sun, Jan 10" (`ClubCardCopy.bookCardLine`).
    let line: String
    var race: [RaceRow] = []
    var faces: [UUID: BookRaceLine.Face] = [:]
    var me: UUID?

    /// Everyone's place, with yours as the card itself shows it: a log moves you at once.
    func rows(myPercent: Double) -> [RaceRow] {
        race.map { row in
            guard row.userId == me, !row.finished else { return row }
            return RaceRow(userId: row.userId, progressPercent: myPercent, status: row.status, weekAgoPercent: row.weekAgoPercent)
        }
    }
}

extension AuroraAPI {
    /// The club for the card. Positions and faces are left out when they don't load; the line
    /// under them still tells the reader their club is on this book.
    func bookCardClub(_ card: ClubCard, clubName: String, myName: String?, myPhoto: String?) async -> BookCardClub? {
        guard let clubBookId = card.clubBookId, let bookId = card.bookId else { return nil }
        async let raceLoad = clubRace(clubBookId: clubBookId)
        async let peopleLoad = bookPeople(bookId: bookId)
        async let viewerLoad = currentUserId()
        // Only a club without a meeting goes by its finish date.
        async let finishLoad = clubFinishDay(clubBookId: clubBookId, needed: card.meetingStart == nil)
        let race = (try? await raceLoad) ?? []
        let people = (try? await peopleLoad) ?? []
        let viewer = try? await viewerLoad
        let finishBy = await finishLoad
        var club = BookCardClub(
            clubId: card.clubId, clubBookId: clubBookId, bookId: bookId,
            line: ClubCardCopy.bookCardLine(clubName: clubName, meeting: card.meetingStart, finishBy: finishBy)
        )
        club.race = race
        club.me = viewer
        for person in people { club.faces[person.userId] = .init(name: person.displayName, avatarUrl: person.avatarUrl) }
        if let viewer { club.faces[viewer] = .init(name: myName ?? "You", avatarUrl: myPhoto) }
        return club
    }

    private func clubFinishDay(clubBookId: UUID, needed: Bool) async -> String? {
        guard needed else { return nil }
        struct Row: Decodable { let finish_by: String? }
        let rows: [Row]? = try? await client.from("club_books").select("finish_by").eq("id", value: clubBookId.uuidString).limit(1).execute().value
        return rows?.first?.finish_by
    }
}

/// The club's faces at their places with its next date under them; a tap opens the club.
struct BookCardClubView: View {
    enum Shows { case all, faces, line }

    let club: BookCardClub
    let myPercent: Double
    /// A long title leaves room for less: the date goes first, then the faces.
    var shows: Shows = .all
    /// The line is your progress bar too: it runs the card's full width, colored up to you.
    var filled = false
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Makes the faces or the line alone a 44pt target without taking more room on the card.
    private var reach: CGFloat { hasFaces ? (hasLine ? 0 : 7) : 13 }
    private var rows: [RaceRow] { club.rows(myPercent: myPercent) }
    private var hasFaces: Bool { shows != .line && club.race.count > 1 }
    private var hasLine: Bool { shows != .faces || !hasFaces }

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 4) {
                if hasFaces { BookRaceLine(rows: rows, faces: club.faces, me: club.me, showsPassed: false, filled: filled) }
                if hasLine {
                    Text(club.line)
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                        .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.85)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, reach)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -reach)
        // Who is where, and the date also where there is no room to show it.
        .accessibilityLabel(spoken)
        .accessibilityHint("Opens the club")
    }

    private var spoken: String {
        guard hasFaces else { return club.line }
        return RaceRow.spoken(rows, me: club.me) { BookRaceLine.name($0, faces: club.faces, me: club.me) } + ". " + club.line
    }
}
