import SwiftUI

/// One club, with what it is reading, where you and the club are, and what's new.
/// Tapping the card opens the club; the button goes straight to the discussion or the vote.
/// Holding it offers those, the book and logging it (ClubMenu.swift).
struct ClubCardView: View {
    let club: ClubSummary
    let card: ClubCard?
    @Binding var path: NavigationPath
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var members: String { "\(club.memberCount) \(club.memberCount == 1 ? "member" : "members")" }

    private var meeting: String {
        if let start = card?.meetingStart { return "Next meeting \(MeetingTime.text(start))" }
        return "No meeting scheduled"
    }

    /// Where you are in the club's book: your library's own answer once it is in, so a log from
    /// the card's menu moves the bar at once. Nil when the book isn't in your library.
    private var myPercent: Double? {
        guard let bookId = card?.bookId, let shelf, shelf.loadedAt != nil else { return card?.myPercent }
        return shelf.entry(bookId: bookId).map { $0.status == "finished" ? 100 : $0.progressPercent }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { path.append(ClubRoute.club(club.id)) } label: {
                VStack(alignment: .leading, spacing: 14) {
                    if let card, card.clubBookId != nil, let title = card.bookTitle {
                        reading(card, title: title)
                    } else {
                        noBook
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            footer
        }
        .glassPanel(cornerRadius: 24, padding: 18)
        .heldMenu(corner: 24, margin: 0) { ClubMenuItems(club: club, card: card, percent: myPercent, path: $path) }
    }

    @Environment(\.dynamicTypeSize) private var nameTypeSize
    /// The emblem grows with the text beside it, up to 40pt.
    @ScaledMetric(relativeTo: .title3) private var emblemSize: CGFloat = 28

    /// At accessibility sizes the role badge goes under the name, so neither is cut ("App Revie…", "Own-er").
    private var name: some View {
        let stacked = nameTypeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            // The club's emblem, small: the name beside it says whose it is.
            HStack(alignment: .center, spacing: 8) {
                ClubEmblemView(look: club.look, size: min(emblemSize, 40), decorative: true)
                Text(club.name).font(Theme.display(20)).foregroundStyle(Theme.ink)
                    .lineLimit(stacked ? 4 : 2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !stacked { Spacer(minLength: 0) }
            if club.role != .member { TagBadge(text: club.role.rawValue.capitalized, accent: club.role == .owner) }
        }
    }

    private func reading(_ card: ClubCard, title: String) -> some View {
        // At accessibility sizes the cover goes above, so the meeting line gets the full
        // width, and "You 41%" sits over "Club average 51%" instead of beside it.
        let stacked = typeSize.isAccessibilitySize
        let top = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        let figures = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return Group {
            top {
                BookCoverView(title: title, author: card.bookAuthors?.first, url: card.coverURL, width: 56)
                VStack(alignment: .leading, spacing: 4) {
                    name
                    Text("Reading \(title)").font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading)
                    Text(meeting).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                figures {
                    Text(ClubCardCopy.myProgress(myPercent)).font(.footnote.weight(.medium)).foregroundStyle(Theme.ink)
                    if !stacked { Spacer(minLength: 8) }
                    if let average = ClubCardCopy.clubProgress(average: card.averagePercent, readers: card.readers) {
                        Text(average).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                }
                AuroraProgressBar(fraction: (myPercent ?? 0) / 100, height: 5)
            }
        }
    }

    private var noBook: some View {
        VStack(alignment: .leading, spacing: 6) {
            Overline("No book yet")
            name
            Text(card?.openRound.map { ClubCardCopy.roundLine(voting: $0.voting, nominations: $0.nominations) } ?? "Nothing picked yet. \(members).")
                .font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
            Text(meeting).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }

    @ViewBuilder private var footer: some View {
        if let card, let clubBookId = card.clubBookId, card.bookTitle != nil {
            // At accessibility sizes the button goes under the line, so "No new comments"
            // gets the full width instead of breaking mid-word beside it.
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if card.newComments > 0 {
                    HStack(spacing: 7) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(ClubCardCopy.newComments(card.newComments)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                } else {
                    Text(ClubCardCopy.newComments(0)).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                if !stacked { Spacer(minLength: 8) }
                Button("Discussion") { path.append(ClubRoute.discussion(clubId: club.id, clubBookId: clubBookId)) }
                    .buttonStyle(.smallPill)
            }
        } else if let round = card?.openRound {
            HStack {
                Spacer(minLength: 0)
                Button(ClubCardCopy.roundAction(voting: round.voting)) { path.append(ClubRoute.vote(club.id)) }
                    .buttonStyle(.smallPill(selected: true))
            }
        }
    }
}
