import SwiftUI

/// Where the vote is: Nominate, Vote, Winner, with the step it's on lit.
struct VoteSteps: View {
    let status: String

    var body: some View {
        let on = BookVote.step(status)
        HStack(alignment: .top, spacing: 6) {
            ForEach(Array(BookVote.steps.enumerated()), id: \.offset) { i, name in
                VStack(alignment: .leading, spacing: 6) {
                    Capsule()
                        .fill(i == on ? AnyShapeStyle(Theme.accent) : i < on ? AnyShapeStyle(Theme.accent.opacity(0.5)) : AnyShapeStyle(Theme.surfaceSunken))
                        .frame(height: 4)
                    Text("\(i + 1) \(name)")
                        .font(.caption.weight(i == on ? .semibold : .regular))
                        .foregroundStyle(i == on ? Theme.accent : Theme.inkFaint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(on + 1) of \(BookVote.steps.count): \(BookVote.steps[on])")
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
