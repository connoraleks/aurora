import SwiftUI

/// The club's titles for its last 90 days, in the People card of the club's page. The
/// website's is `ClubSuperlativesCard` (src/components/club-superlatives.tsx).
struct ClubSuperlativesView: View {
    let state: ClubSuperlatives
    let club: AuroraAPI.ClubDetail
    let me: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A title with its holders' profiles; a holder whose profile is gone is left out with
    /// their title.
    private var rows: [(title: ClubSuperlatives.Title, holders: [ClubMember])] {
        state.titles.compactMap { title in
            let holders = title.holders.compactMap { id in club.members.first { $0.userId == id && $0.profile != nil } }
            return holders.count == title.holders.count ? (title, holders) : nil
        }
    }

    var body: some View {
        let rows = self.rows
        var shown = state
        shown.titles = rows.map(\.title)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Superlatives · last \(ClubSuperlatives.days) days").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            if let note = shown.note {
                Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(rows, id: \.title.id) { row in titleRow(row.title, row.holders) }
                }
            }
        }
    }

    private func titleRow(_ title: ClubSuperlatives.Title, _ holders: [ClubMember]) -> some View {
        let photos = HStack(spacing: -10) {
            ForEach(holders) { m in
                PersonLink(username: m.profile?.username, reach: 4) {
                    AvatarImage(url: m.profile?.avatarUrl, name: m.name)
                        .frame(width: 36, height: 36)
                        // A ring only where two photos overlap, so one doesn't run into the other.
                        .overlay(Circle().stroke(Theme.bg, lineWidth: holders.count > 1 ? 2 : 0))
                }
            }
        }
        .accessibilityHidden(true)
        // The words stop growing at the third accessibility size: past it "Conversation" alone
        // is wider than the card and breaks in the middle.
        let words = VStack(alignment: .leading, spacing: 1) {
            Text(title.key.title)
                .font(Theme.display(17, design: AppThemeStore.shared.headingDesign, upTo: .accessibilityExtraLarge))
                .foregroundStyle(Theme.ink)
            // "Ana and Ben", each name its own link; one under the other when they don't fit.
            ViewThatFits(in: .horizontal) {
                // Room to tap over the title and the reason, which aren't links.
                HStack(spacing: 4) { names(holders, reach: 13) }
                VStack(alignment: .leading, spacing: 1) { names(holders) }
            }
            .font(.subheadline).foregroundStyle(Theme.ink)
            Text(title.reason).font(.caption).foregroundStyle(Theme.inkMuted)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .fixedSize(horizontal: false, vertical: true)
        return Group {
            if typeSize.isAccessibilitySize {
                // Very large text needs the whole width, or a title breaks in the middle of a word.
                VStack(alignment: .leading, spacing: 6) {
                    photos
                    words
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    // Room for two photos in every row, so the words line up down the card.
                    photos.frame(width: ClubSuperlativesView.photosWidth, alignment: .leading)
                    words
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func names(_ holders: [ClubMember], reach: CGFloat = 0) -> some View {
        ForEach(Array(holders.enumerated()), id: \.element.id) { i, m in
            PersonLink(username: m.profile?.username, reach: reach) {
                Text((i > 0 ? "and " : "") + (m.userId == me ? "You" : m.name)).multilineTextAlignment(.leading)
            }
            .accessibilityLabel(m.userId == me ? "You" : m.name)
        }
    }

    /// Two 36 pt photos overlapping by 10.
    static let photosWidth: CGFloat = 62
}

/// What the owner and admins see while superlatives are off: what they are, and the way to
/// the switch in club settings.
struct ClubSuperlativesOffer: View {
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Superlatives are off. They hand out a few friendly titles, like \(ClubSuperlatives.Key.talker.title) and \(ClubSuperlatives.Key.pageTurner.title).")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Turn on superlatives", action: open)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
    }
}
