import SwiftUI

// The cards under a club's room: the ways into the club, then what it's proud of. The website's are
// src/components/club-room-cards.tsx and shared-books.tsx.

// MARK: - Ways into the club

/// One of the six tiles: a page of the club, with where it stands.
struct ClubTile: Identifiable {
    /// The page it opens: one of the club's, or its chat.
    enum Place {
        case club(ClubRoute)
        case chat(ChatRoute)
    }

    let place: Place
    let title: String
    let symbol: String
    let status: String
    /// A count in the corner.
    var badge: Int?
    /// What VoiceOver says for it ("3 new"); nil where the status already does.
    var badgeLabel: String?
    var id: String { title }
}

/// Three across, two at the largest text sizes.
struct ClubTiles: View {
    let tiles: [ClubTile]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 2 : 3
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            ForEach(tiles) { tile in
                Group {
                    switch tile.place {
                    case .club(let route): NavigationLink(value: route) { face(tile) }
                    case .chat(let route): NavigationLink(value: route) { face(tile) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel([tile.title, tile.status, tile.badgeLabel].compactMap { $0 }.joined(separator: ", "))
                .accessibilityInputLabels([tile.title])
            }
        }
    }

    private func face(_ tile: ClubTile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: tile.symbol)
                .font(.title3)
                .foregroundStyle(.pageAccent)
                .frame(height: 26)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Spacer(minLength: 6)
            Text(tile.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(tile.status).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if let badge = tile.badge { CountBadge(count: badge).padding(10) }
        }
        .glassPanel(cornerRadius: 18, padding: 0)
        .contentShape(Rectangle())
    }
}

/// A line of a card that leads somewhere, across the card's whole width.
struct ClubRow: View {
    let route: ClubRoute
    let title: String
    let status: String
    var badge: Int?

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(status).font(.caption).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if let badge { CountBadge(count: badge) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Books in common

/// The books two or more members have finished, most readers first, with who read each. Four of
/// them, and the rest right here on "All 21". Who counts is club_room()'s to decide.
struct SharedBooksCard: View {
    let room: ClubRoom
    let members: [ClubMember]
    let me: UUID?
    @State private var all = false
    @State private var width: CGFloat = 386
    private static let gap: CGFloat = 12
    private static let face: CGFloat = 22

    var body: some View {
        let books = room.shared
        SectionCard(title: "Books in common") {
            if books.count > ClubRoom.sharedShown {
                CardAction(all ? "Show fewer" : "All \(Words.formatCount(room.sharedCount))") { Motion.run { all.toggle() } }
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if books.isEmpty {
                    Text(ClubRoom.sharedEmpty(members: members.count)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                } else {
                    grid(all ? books : Array(books.prefix(ClubRoom.sharedShown)))
                }
                if all, room.sharedCount > books.count {
                    Text("The \(Words.formatCount(books.count)) with the most readers.").font(.caption).foregroundStyle(Theme.inkFaint)
                }
                if let line = ClubRoom.sharedLine(books, members: members.count) {
                    BookPageLink(bookId: line.book.id) {
                        (Text("\(line.text) ").foregroundStyle(Theme.inkMuted) + Text(line.book.title).fontWeight(.semibold).foregroundStyle(Theme.ink))
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .padding(.vertical, -10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        }
    }

    private func grid(_ books: [ClubRoom.Shared]) -> some View {
        let cover = max(1, ((width - Self.gap * 3) / 4).rounded(.down))
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap, alignment: .topLeading), count: 4), alignment: .leading, spacing: 16) {
            ForEach(books) { shared in
                let readers = shared.readers.compactMap { id in members.first { $0.userId == id } }
                let names = readers.map { $0.userId == me ? "you" : $0.name }
                VStack(alignment: .leading, spacing: 9) {
                    BookPageLink(bookId: shared.book.id, fromCover: true) {
                        BookCoverView(title: shared.book.title, author: shared.book.authors.first, url: shared.book.coverURL, width: cover, lit: true)
                    }
                    .bookMenu(bookId: shared.book.id, title: shared.book.title, author: shared.book.authors.first, coverURL: shared.book.coverURL)
                    .accessibilityLabel("\(shared.book.title), read by \(ClubRoom.sharedReaders(names))")
                    // The link above says who. Four faces fit under a cover on a phone.
                    faces(Array(readers.prefix(4)), across: cover).accessibilityHidden(true)
                }
            }
        }
    }

    private func faces(_ readers: [ClubMember], across: CGFloat) -> some View {
        // They overlap a little, and more on a cover too narrow for that.
        let overlap = readers.count > 1 ? min(-4, (across - Self.face * CGFloat(readers.count)) / CGFloat(readers.count - 1)) : 0
        return HStack(spacing: overlap) {
            ForEach(readers) { member in
                AvatarImage(url: member.profile?.avatarUrl, name: member.name).frame(width: Self.face, height: Self.face)
                    // An initial's tint is see-through: without this the next face shows in it.
                    .background(Circle().fill(Theme.baseBg))
            }
        }
    }
}

// MARK: - Members

/// Everyone's face and name with where they are in the club's book, or what they've read.
struct ClubMembersCard: View {
    struct Row: Identifiable {
        let member: ClubMember
        let line: String
        let badge: String?
        var id: UUID { member.userId }
    }

    let clubId: UUID
    let rows: [Row]
    /// Nil for a member, who can't invite.
    let onInvite: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderRow(alignment: .center) {
                NavigationLink(value: ClubRoute.people(clubId)) {
                    HStack(spacing: 6) {
                        Text("Members").font(Theme.display(22)).foregroundStyle(Theme.ink)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -8)
                .accessibilityAddTraits(.isHeader)
            } trailing: {
                if let onInvite { Button("Invite", action: onInvite).buttonStyle(.smallPill) }
            }
            ForEach(rows.prefix(ClubRoom.memberRows)) { row($0) }
            if rows.count > ClubRoom.memberRows {
                NavigationLink(value: ClubRoute.people(clubId)) {
                    MoreLabel("All \(Words.formatCount(rows.count)) members", color: .pageAccent).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func row(_ row: Row) -> some View {
        let large = typeSize.isAccessibilitySize
        return PersonLink(username: row.member.profile?.username) {
            HStack(spacing: 12) {
                // The name beside it says who.
                AvatarImage(url: row.member.profile?.avatarUrl, name: row.member.name).frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.member.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(large ? 3 : 1)
                    Text(row.line).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(large ? nil : 1)
                    if large, let badge = row.badge { TagBadge(text: badge) }
                }
                Spacer(minLength: 8)
                if !large, let badge = row.badge { TagBadge(text: badge).layoutPriority(1) }
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Trophies

/// The seals the club has earned, the ones it is working on faded beside them, and its goal for the year.
struct ClubTrophiesCard: View {
    let clubId: UUID
    let quests: [QuestRow]
    let goal: ClubGoalRow?

    /// Nothing to show without a quest or a goal, unless you can set one.
    static func shows(_ quests: [QuestRow], goal: ClubGoalRow?) -> Bool { !quests.isEmpty || shown(goal) != nil }

    private static func shown(_ goal: ClubGoalRow?) -> ClubGoalRow? { goal.flatMap { $0.goal != nil || $0.canEdit ? $0 : nil } }

    var body: some View {
        let earned = quests.filter(\.completed), open = quests.filter { !$0.completed }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderRow {
                    Text("Trophies").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .accessibilityAddTraits(.isHeader)
                } trailing: {
                    if !quests.isEmpty { Text("\(Words.formatCount(earned.count)) earned").font(.footnote).foregroundStyle(Theme.inkMuted) }
                }
                if !quests.isEmpty {
                    FlowLayout(spacing: 12) {
                        ForEach(earned.prefix(ClubRoom.trophies)) { SealStamp(quest: $0) }
                        ForEach(open.prefix(max(1, ClubRoom.trophies - earned.count))) { SealStamp(quest: $0) }
                    }
                    if let next = ClubRoom.nextTrophy(open) {
                        Text(next).font(.subheadline).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            if let goal = Self.shown(goal) {
                RowDivider()
                ClubRow(route: .goal(clubId), title: "\(String(goal.year)) club goal", status: goal.goal.map(ClubGoal.progressText) ?? "Set one")
            }
        }
        .glassPanel(padding: 0)
    }
}
