import SwiftUI

/// The club's titles for its last 90 days, in the People card of the club's page. The
/// website's is `ClubSuperlativesCard` (src/components/club-superlatives.tsx).
struct ClubSuperlativesView: View {
    let state: ClubSuperlatives
    let club: AuroraAPI.ClubDetail
    let me: UUID?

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
        let names = ClubSuperlatives.names(holders.map { $0.userId == me ? "You" : $0.name })
        return HStack(alignment: .center, spacing: 12) {
            HStack(spacing: -10) {
                ForEach(holders) { m in
                    AvatarImage(url: m.profile?.avatarUrl, name: m.name)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title.key.title).font(Theme.display(17)).foregroundStyle(Theme.ink)
                Text(names).font(.subheadline).foregroundStyle(Theme.ink)
                Text(title.reason).font(.caption).foregroundStyle(Theme.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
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
