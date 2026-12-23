import SwiftUI

/// Anything that stands for a person (their photo, their name, a row about them) opens their
/// profile. Someone whose profile is gone keeps the same look without the link. The website's
/// is src/components/person-link.tsx.
struct PersonLink<Label: View>: View {
    let username: String?
    /// Extra room to tap above and below that takes up no space on the page, for a line of
    /// text. Half the gap to the next row at most, or the two would overlap.
    var reach: CGFloat = 0
    /// The same below, where there is more room on one side than the other. `reach` when nil.
    var reachBelow: CGFloat? = nil
    @ViewBuilder var label: () -> Label

    var body: some View {
        if let username {
            NavigationLink(value: PersonRoute(username: username)) {
                label().padding(.top, reach).padding(.bottom, reachBelow ?? reach).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, -reach)
            .padding(.bottom, -(reachBelow ?? reach))
            .accessibilityHint("Opens their profile")
        } else {
            label()
        }
    }
}

/// The small capitals over a club screen's heading: the club's name, which opens the club.
/// Screens reached from a notification have no club page behind them, so this is the way there.
struct ClubNameLink: View {
    let clubId: UUID
    let name: String

    var body: some View {
        NavigationLink(value: ClubRoute.club(clubId)) {
            HStack(spacing: 5) {
                Overline(name)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The 44 pt tap area takes up the room of the line it is drawn as.
        .padding(.vertical, -14)
        .accessibilityLabel(name)
        .accessibilityHint("Opens the club")
    }
}
