import SwiftUI

/// Where the vote is: Nominate, Vote, Winner. The one that shows is lit, and the ones the round has
/// reached can be tapped: what was nominated, how you voted. `looking` is the step looked back at;
/// nil shows the one the round is at.
struct VoteSteps: View {
    let status: String
    @Binding var looking: Int?

    var body: some View {
        let at = BookVote.step(status), shown = looking ?? at
        let row = HStack(alignment: .top, spacing: 6) {
            ForEach(Array(BookVote.steps.enumerated()), id: \.offset) { i, name in
                if at > 0, i <= at {
                    Button { Motion.run { looking = i == at ? nil : i } } label: {
                        step(i, name, shown: shown, at: at)
                            // Looks the same size, but takes taps 10 pt above and below: about 44 in all.
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -10)
                    .accessibilityLabel("Step \(i + 1), \(name)")
                    .accessibilityAddTraits(i == shown ? .isSelected : [])
                } else {
                    step(i, name, shown: shown, at: at)
                }
            }
        }
        if at == 0 {
            // Nothing to go back to yet: one thing to read.
            row.accessibilityElement(children: .ignore)
                .accessibilityLabel("Step 1 of \(BookVote.steps.count): \(BookVote.steps[0])")
        } else {
            row
        }
    }

    private func step(_ i: Int, _ name: String, shown: Int, at: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule()
                .fill(i == shown ? AnyShapeStyle(Theme.accent) : i <= at ? AnyShapeStyle(Theme.accent.opacity(0.5)) : AnyShapeStyle(Theme.surfaceSunken))
                .frame(height: 4)
            Text("\(i + 1) \(name)")
                .font(.caption.weight(i == shown ? .semibold : .regular))
                .foregroundStyle(i == shown ? Theme.accent : i <= at ? Theme.inkMuted : Theme.inkFaint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Who has nominated, faces lit, and who it's waiting on.
struct VoteTurns: View {
    let members: [ClubMember]
    let nominations: [Nomination]
    let me: UUID?

    var body: some View {
        let people = members.map(\.voter)
        let (done, waiting) = BookVote.nominators(people, nominations)
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach((done + waiting).prefix(6), id: \.id) { person in
                    MiniAvatar(url: members.first { $0.userId == person.id }?.profile?.avatarUrl, name: person.name, size: 28)
                        .opacity(done.contains(person) ? 1 : 0.35)
                }
            }
            .accessibilityHidden(true)
            Text(BookVote.nominatedLine(people, nominations, me: me))
                .font(.footnote).foregroundStyle(Theme.inkMuted)
            Spacer(minLength: 0)
        }
    }
}

extension ClubMember {
    var voter: BookVote.Member { .init(id: userId, name: name, isAdmin: role.isAdmin) }
}
