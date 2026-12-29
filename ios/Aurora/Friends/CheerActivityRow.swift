import SwiftUI

/// Cheers you received, one group per thing cheered (a progress log, an achievement, a
/// review or a shelf), newest first: "Gavin and Ana cheered your progress in Dune" once instead of a line per person.
/// Rows in Social's Friend activity. Mirrors groupCheers() in src/domain/social.ts.
enum CheerHistory {
    struct Group: Identifiable {
        /// The progress log, achievement, review or shelf cheered: "e:<id>", "a:<id>", "r:<id>" or "s:<id>".
        let id: String
        /// The newest cheer in the group, which says what was cheered.
        let latest: CheerReceived
        /// Everyone who cheered it, newest first, each once.
        let people: [Person]
        /// The kinds given, in display order.
        let cheers: [Cheer]
    }

    static func group(_ cheers: [CheerReceived]) -> [Group] {
        var order: [String] = []
        var latest: [String: CheerReceived] = [:]
        var people: [String: [Person]] = [:]
        var kinds: [String: Set<Cheer>] = [:]
        let sorted = cheers.sorted { (Timestamp.date($0.createdAt) ?? .distantPast) > (Timestamp.date($1.createdAt) ?? .distantPast) }
        for c in sorted {
            guard let from = c.from, let cheer = c.cheer else { continue }
            let key: String
            if let event = c.event {
                key = "e:\(event.id)"
            } else if let achievement = c.achievement {
                key = "a:\(achievement.id)"
            } else if let copy = c.copy {
                // Lowercase, as the website writes a copy's id.
                key = "r:\(copy.id.uuidString.lowercased())"
            } else if let shelf = c.shelf {
                key = "s:\(shelf.id.uuidString.lowercased())"
            } else {
                continue
            }
            if latest[key] == nil {
                order.append(key)
                latest[key] = c
            }
            if !(people[key] ?? []).contains(where: { $0.id == from.id }) { people[key, default: []].append(from) }
            kinds[key, default: []].insert(cheer)
        }
        return order.compactMap { key in
            latest[key].map { Group(id: key, latest: $0, people: people[key] ?? [], cheers: Cheer.allCases.filter { kinds[key]?.contains($0) == true }) }
        }
    }

    /// "Gavin", "Gavin and Ana", "Gavin, Ana and Leo", "Gavin, Ana and 2 others".
    static func names(_ names: [String]) -> String { Words.listedShort(names, rest: "others") }

    /// Where you were in the book when they cheered: "at 75%". Nothing for a finish (the line
    /// already says "your finish of") or a stamp. Mirrors cheerPlace() on the website.
    static func place(_ group: Group) -> String? {
        guard let event = group.latest.event, event.book != nil, event.percent < 100 else { return nil }
        return "at \(Percent.whole(event.percent))%"
    }

    struct Focus: Equatable {
        /// The timeline row's id.
        let id: String
        /// It sits under "Show more", so the timeline opens all the way first.
        let needsMore: Bool
    }

    /// The row a cheer notification or Home's cheers line leads to: the newest cheer row in the
    /// timeline (newest first), so the cheer that brought you there is the one that lights up.
    static func focus(in feedIds: [String], shown: Int) -> Focus? {
        guard let index = feedIds.firstIndex(where: { $0.hasPrefix(FeedEntry.cheersPrefix) }) else { return nil }
        return Focus(id: feedIds[index], needsMore: index >= shown)
    }

    static func firstName(_ person: Person) -> String {
        Words.firstName(person.displayName)
    }
}

/// "Gavin and Ana cheered your progress in Dune" (or "your review of Dune", "your shelf Cozy fantasy") in Social's Friend
/// activity, one row per thing cheered, with the kinds given and when. Home's cheers line and the cheer notifications scroll
/// to the feed. Same as CheerFeedRow on the website.
struct CheerActivityRow: View {
    let group: CheerHistory.Group
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let c = group.latest
        HStack(alignment: .top, spacing: 12) {
            if let book = c.event?.book ?? c.copy?.book {
                BookCoverLink(bookId: book.id, book: book, width: 34)
            } else if c.shelf != nil {
                Image(systemName: "books.vertical")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
            } else if let achievement = c.achievement {
                AchievementStamp(symbol: Achievements.copy(for: achievement.key).symbol, tone: .gold, size: 34)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                line
                // The kinds given, and where you were when they cheered: "🔥 · at 75%".
                (Text(group.cheers.map(\.emoji).joined(separator: " "))
                    + Text(CheerHistory.place(group).map { " · \($0)" } ?? "").foregroundColor(Theme.inkFaint))
                    .font(.caption)
                    .accessibilityLabel(([group.cheers.map(\.label).joined(separator: ", ")] + [CheerHistory.place(group)].compactMap { $0 }).joined(separator: ", "))
                // At accessibility sizes the time goes under the words instead of taking a column.
                if typeSize.isAccessibilitySize {
                    Text(Timestamp.short(c.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            if !typeSize.isAccessibilitySize {
                Text(Timestamp.short(c.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
        .padding(.vertical, 12)
    }

    /// Opens the book cheered, the review with its replies or the shelf; for a stamp cheered by
    /// one person, their profile.
    @ViewBuilder private var line: some View {
        let names = CheerHistory.names(group.people.map(CheerHistory.firstName))
        let text = (Text(names).fontWeight(.semibold).foregroundColor(Theme.ink)
            + Text(" cheered ").foregroundColor(Theme.inkMuted)
            + Text(HomeCheers.subject(group.latest)).foregroundColor(Theme.inkMuted))
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let copy = group.latest.copy, copy.book != nil {
            NavigationLink(value: ReviewRoute(id: copy.id)) { text }.buttonStyle(.plain)
        } else if let shelf = group.latest.shelf {
            NavigationLink(value: ShelfRoute(id: shelf.id)) { text }.buttonStyle(.plain)
        } else if let book = group.latest.event?.book {
            NavigationLink(value: BookRoute(bookId: book.id)) { text }.buttonStyle(.plain)
        } else if group.people.count == 1, let person = group.people.first {
            NavigationLink(value: PersonRoute(username: person.username)) { text }.buttonStyle(.plain)
        } else {
            text
        }
    }
}
