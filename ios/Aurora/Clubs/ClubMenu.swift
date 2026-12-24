import SwiftUI

/// What holding a club's card offers: everywhere the card can take you, then logging the club's
/// book without leaving the screen. Same choices in the same order as the website's club menu
/// (clubMenuLinks and clubMenuReading in src/domain/club-cards.ts, src/components/club-menu.tsx).
enum ClubMenu {
    struct Place: Hashable {
        enum Destination: Hashable { case club(ClubRoute), book(BookRoute) }
        let label: String
        let icon: String
        let destination: Destination
    }

    /// What you can do about the club's book: log it, or start it when it isn't in your library.
    enum Reading { case log, start }

    /// Only what the card itself is showing, the club first.
    static func places(clubId: UUID, card: ClubCard?) -> [Place] {
        var places = [Place(label: "View club", icon: "person.3", destination: .club(.club(clubId)))]
        if let bookId = card?.bookId {
            places.append(Place(label: "View book", icon: "book.closed", destination: .book(BookRoute(bookId: bookId))))
        }
        if let clubBookId = card?.clubBookId {
            places.append(Place(label: "Discussion", icon: "bubble.left.and.bubble.right",
                                destination: .club(.discussion(clubId: clubId, clubBookId: clubBookId))))
        }
        if let round = card?.openRound {
            // Not a checkmark: in a menu that says the choice is already picked, to VoiceOver too.
            places.append(Place(label: ClubCardCopy.roundAction(voting: round.voting), icon: "hand.raised",
                                destination: .club(.vote(clubId))))
        }
        if let meetingId = card?.meetingId {
            places.append(Place(label: "Next meeting", icon: "calendar",
                                destination: .club(.meeting(clubId: clubId, meetingId: meetingId))))
        }
        return places
    }

    /// `percent`: where you are in the club's book, nil when it isn't in your library.
    static func reading(bookId: UUID?, percent: Double?) -> Reading? {
        guard bookId != nil else { return nil }
        guard let percent else { return .start }
        return percent >= 100 ? nil : .log
    }
}

struct ClubMenuItems: View {
    let club: ClubSummary
    let card: ClubCard?
    /// Where you are in the club's book, as the card shows it.
    let percent: Double?
    @Binding var path: NavigationPath
    // Optional: a screen with no host for book menus still gets the rest.
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(BookActions.self) private var actions: BookActions?

    var body: some View {
        ForEach(ClubMenu.places(clubId: club.id, card: card), id: \.self) { place in
            Button(place.label, systemImage: place.icon) {
                switch place.destination {
                case .club(let route): path.append(route)
                case .book(let route): path.append(route)
                }
            }
        }
        Divider()
        if let actions, let bookId = card?.bookId {
            switch ClubMenu.reading(bookId: bookId, percent: percent) {
            case .log:
                // Nothing to log on until your library is in.
                if let entry = shelf?.entry(bookId: bookId) {
                    Button("Log progress", systemImage: "plus.circle") { actions.sheet = .log(entry) }
                }
            case .start:
                Button("Start reading", systemImage: "book") { actions.add(bookId: bookId, status: "reading") }
            case nil:
                EmptyView()
            }
        }
        if club.role.isAdmin {
            Button("Invite people", systemImage: "person.badge.plus") { path.append(ClubRoute.invite(club.id)) }
        }
    }
}
