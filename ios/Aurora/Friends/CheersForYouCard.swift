import SwiftUI

/// Cheers you received, one group per thing cheered (a progress log or an achievement), newest
/// first: "Gavin and Ana cheered your progress in Dune" once instead of a line per person.
/// Mirrors groupCheers() in src/domain/social.ts.
enum CheerHistory {
    struct Group: Identifiable {
        /// The progress log or achievement cheered: "e:<id>" or "a:<id>".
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
            if let event = c.event { key = "e:\(event.id)" } else if let achievement = c.achievement { key = "a:\(achievement.id)" } else { continue }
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
    static func names(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: "\(names[0]) and \(names[1])"
        case 3: "\(names[0]), \(names[1]) and \(names[2])"
        default: "\(names[0]), \(names[1]) and \(names.count - 2) others"
        }
    }

    static func firstName(_ person: Person) -> String {
        person.displayName.split(separator: " ").first.map(String.init) ?? person.displayName
    }
}

/// Social → Friends: who cheered your reading lately (90 days), cleared from Home or not. Home's
/// cheers line and the cheer notifications scroll here. Same as CheersForYou on the website.
struct CheersForYouCard: View {
    let cheers: [CheerReceived]
    @State private var showAll = false

    /// Groups shown before "Show more", as on the website.
    private static let shown = 6

    var body: some View {
        let groups = CheerHistory.group(cheers)
        if !groups.isEmpty {
            BookPageCard(title: "Cheers for you") {
                Text("Last 90 days").font(.caption).foregroundStyle(Theme.inkFaint)
            } content: {
                let rows = showAll ? groups : Array(groups.prefix(Self.shown))
                VStack(spacing: 0) {
                    ForEach(rows) { group in
                        row(group)
                        if group.id != rows.last?.id { RowDivider() }
                    }
                    if groups.count > Self.shown {
                        RowDivider()
                        Button(showAll ? "Show less" : "Show \(groups.count - Self.shown) more") {
                            withAnimation(.snappy) { showAll.toggle() }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ group: CheerHistory.Group) -> some View {
        let c = group.latest
        let book = c.event?.book
        HStack(alignment: .top, spacing: 12) {
            if let book {
                NavigationLink(value: BookRoute(bookId: book.id)) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 30)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            } else if let achievement = c.achievement {
                AchievementStamp(symbol: Achievements.copy(for: achievement.key).symbol, tone: .gold, size: 30)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                line(group)
                Text("\(group.cheers.map(\.emoji).joined(separator: " ")) · \(Timestamp.short(c.createdAt))")
                    .font(.caption)
                    .foregroundStyle(Theme.inkFaint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }

    /// Opens the book cheered; with one person, their name opens their profile, as in the feed.
    @ViewBuilder private func line(_ group: CheerHistory.Group) -> some View {
        let names = CheerHistory.names(group.people.map(CheerHistory.firstName))
        let text = (Text(names).fontWeight(.semibold).foregroundColor(Theme.ink)
            + Text(" cheered ").foregroundColor(Theme.inkMuted)
            + Text(HomeCheers.subject(group.latest)).foregroundColor(Theme.inkMuted))
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let book = group.latest.event?.book {
            NavigationLink(value: BookRoute(bookId: book.id)) { text }.buttonStyle(.plain)
        } else if group.people.count == 1, let person = group.people.first {
            NavigationLink(value: PersonRoute(username: person.username)) { text }.buttonStyle(.plain)
        } else {
            text
        }
    }
}
