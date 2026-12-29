import SwiftUI

/// Your vote while voting is open: tap the books in the order you want them, drag to arrange, and
/// once it's sent, see it. "Change my vote" opens the same ballot again. Books left out score
/// nothing. The website's is vote/ballot.tsx.
struct BallotView: View {
    let detail: RoundDetail
    /// The order as it stands here, sent or not.
    let ranking: [UUID]
    let unsent: Bool
    /// The vote that was sent shows, rather than the ballot.
    let isIn: Bool
    let members: Int
    let isAdmin: Bool
    let saving: Bool
    let onRank: ([UUID]) -> Void
    let onCast: () -> Void
    let onChange: () -> Void
    let onKeep: () -> Void
    /// A cover flies from the tray to its place, and from there to the podium.
    @Namespace private var covers
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let byId = Dictionary(detail.nominations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let sent = detail.sentOrder
        if isIn {
            VStack(spacing: 20) {
                VStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.success)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Theme.successSoft))
                        .padding(.bottom, 4)
                        .accessibilityHidden(true)
                    Text(BookVote.voteIn)
                        .font(Theme.display(26)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let first = sent.first.flatMap({ byId[$0] }) {
                        Text(BookVote.firstPick(first.book.title)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    }
                }
                .multilineTextAlignment(.center)
                VotePodium(order: sent.compactMap { byId[$0] }, covers: covers)
                Button("Change my vote", action: onChange).buttonStyle(.pillSecondary)
                RowDivider()
                VotedCount(voted: detail.voted, members: members, isAdmin: isAdmin)
            }
            .frame(maxWidth: .infinity)
        } else {
            ballot(byId, hasVoted: !sent.isEmpty)
        }
    }

    private func ballot(_ byId: [UUID: Nomination], hasVoted: Bool) -> some View {
        let left = detail.nominations.filter { !ranking.contains($0.id) }
        return VStack(alignment: .leading, spacing: 18) {
            RankList(
                ids: ranking,
                next: left.isEmpty ? nil : BookVote.nextPlace(ranked: ranking.count),
                title: { byId[$0]?.book.title ?? "" },
                onMove: { id, to in place(BookVote.movedTo(ranking, id, to), id, byId) },
                onLeaveOut: { id in
                    onRank(ranking.filter { $0 != id })
                    say("\(byId[id]?.book.title ?? "") left out")
                },
                row: { id in
                    if let n = byId[id] { ranked(n) }
                }
            )
            // A cover on its way up from the tray goes over the tray, not under it.
            .zIndex(1)
            if !left.isEmpty {
                Text(BookVote.trayTitle(ranked: ranking.count)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                    .accessibilityAddTraits(.isHeader)
                let least: CGFloat = typeSize.isAccessibilitySize ? 130 : 84
                LazyVGrid(columns: [GridItem(.adaptive(minimum: least, maximum: least + 28), spacing: 14, alignment: .top)], alignment: .leading, spacing: 16) {
                    ForEach(left) { n in
                        waiting(n) { place(ranking + [n.id], n.id, byId) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Button(saving ? "Saving…" : hasVoted ? "Save my new order" : "Cast my vote", action: onCast)
                    .buttonStyle(.pillWide)
                    .disabled(saving || ranking.isEmpty || (hasVoted && !unsent))
                if hasVoted {
                    Button("Keep my vote as it was", action: onKeep)
                        .buttonStyle(.pillSecondaryWide)
                        .disabled(saving)
                }
                if unsent, !saving { Text(BookVote.unsentLine(voted: hasVoted)) }
                if !hasVoted { Text("\(BookVote.votedLine(detail.voted, of: members)) \(BookVote.canChange)") }
            }
            .font(.footnote)
            .foregroundStyle(Theme.inkMuted)
        }
    }

    /// A book in the order. Tap it to read about it.
    private func ranked(_ n: Nomination) -> some View {
        BookPageLink(bookId: n.bookId) {
            HStack(spacing: 12) {
                VoteCover(nomination: n, covers: covers).frame(width: 48)
                TitleAndAuthor(book: n.book)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A book that isn't in the order: tap it and it's next. Hold it for its menu, as any cover.
    private func waiting(_ n: Nomination, onAdd: @escaping () -> Void) -> some View {
        Button(action: onAdd) {
            VStack(alignment: .leading, spacing: 8) {
                VoteCover(nomination: n, covers: covers)
                TitleAndAuthor(book: n.book)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Put \(n.book.title) in place \(ranking.count + 1)")
        .bookMenu(bookId: n.bookId, title: n.book.title, author: n.book.authors.first, coverURL: n.book.coverURL)
    }

    private func place(_ order: [UUID], _ id: UUID, _ byId: [UUID: Nomination]) {
        Haptics.select()
        onRank(order)
        if let at = order.firstIndex(of: id) { say("\(byId[id]?.book.title ?? ""), place \(at + 1)") }
    }

    private func say(_ words: String) {
        UIAccessibility.post(notification: .announcement, argument: words)
    }
}

/// A book's title and author, as they stand beside or under its cover on the ballot.
private struct TitleAndAuthor: View {
    let book: BookSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            Text(book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
        }
        .multilineTextAlignment(.leading)
    }
}

/// A nominated book's cover, as wide as it's given, that flies between the places it can stand in.
private struct VoteCover: View {
    let nomination: Nomination
    let covers: Namespace.ID

    var body: some View {
        let book = nomination.book
        BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, detail: .full)
            .matchedGeometryEffect(id: nomination.id, in: covers)
    }
}

/// An order as it was sent: the first three up front, the rest under them.
struct VotePodium: View {
    let order: [Nomination]
    let covers: Namespace.ID

    var body: some View {
        let top = Array(order.prefix(3).enumerated())
        VStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 16) {
                // Second, first, third, once there are three of them.
                ForEach(top.count == 3 ? [top[1], top[0], top[2]] : top, id: \.element.id) { i, n in
                    VStack(spacing: 6) {
                        BookPageLink(bookId: n.bookId, fromCover: true) {
                            VoteCover(nomination: n, covers: covers)
                        }
                        .bookMenu(bookId: n.bookId, title: n.book.title, author: n.book.authors.first, coverURL: n.book.coverURL)
                        .accessibilityLabel("\(i + 1). \(n.book.title)")
                        Text("\(i + 1)")
                            .font(Theme.display(i == 0 ? 26 : 20))
                            .foregroundStyle(i == 0 ? Theme.accent : Theme.inkFaint)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: i == 0 ? 128 : 88)
                    // On a narrow screen the first keeps its size and the other two give way.
                    .layoutPriority(i == 0 ? 1 : 0)
                    // VoiceOver reads them first to third.
                    .accessibilitySortPriority(Double(3 - i))
                }
            }
            .accessibilityElement(children: .contain)
            if order.count > 3 {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(order.enumerated()).dropFirst(3), id: \.element.id) { i, n in
                        Text("\(i + 1). \(n.book.title)")
                    }
                }
                .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// How many have voted, never who.
private struct VotedCount: View {
    let voted: Int
    let members: Int
    let isAdmin: Bool

    /// A bar for each member is only drawn while they can be told apart.
    private static let bars = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if members <= Self.bars {
                HStack(spacing: 6) {
                    ForEach(0 ..< members, id: \.self) { i in
                        Capsule().fill(i < voted ? Theme.success : Theme.surfaceSunken).frame(height: 8)
                    }
                }
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(BookVote.votedLine(voted, of: members)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(BookVote.winnerWait(everyone: voted >= members, isAdmin: isAdmin)).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// What an admin can do with the open round: move it on, which has a button, and what undoes
/// things, which waits in the ⋯ menu. The page asks before each. `ready` is when everyone has had
/// their turn: the button leads then. The website's is vote/round-admin.tsx.
struct RoundAdminRow: View {
    let next: String
    let ready: Bool
    let busy: Bool
    let onNext: () -> Void
    var onBack: (() -> Void)?
    let onCancel: () -> Void

    var body: some View {
        HStack {
            Button(next, action: onNext).buttonStyle(.smallPill(selected: ready))
            Spacer()
            Menu {
                if let onBack { Button("Back to nominations", systemImage: "arrow.uturn.backward", action: onBack) }
                Button("Cancel round", systemImage: "trash", role: .destructive, action: onCancel)
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for this round")
            // Its dots end where the card's content does.
            .padding(.trailing, -13)
            .padding(.vertical, -6)
        }
        .disabled(busy)
    }
}

extension RoundDetail {
    /// Your vote as it was sent, without books that have left the round. Empty: you haven't voted.
    var sentOrder: [UUID] { BookVote.ballotOrder(kept: nil, sent: myBallot ?? [], books: nominations.map(\.id)) }
}
