import SwiftUI

/// The top of Friends: every friend as a photo in one row you can swipe, whoever is reading
/// now first (green ring, the book's cover, how long), then by who was around last. "See all" and
/// the last chip open the full list, where search and suggestions are. Same as FriendsBar on
/// the website.
struct FriendsBar: View {
    /// In the order to show them (FriendStatus.order).
    let friends: [FriendLink]
    let statuses: [UUID: FriendStatus]
    var loaded = true
    let showAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Friends").font(Theme.display(26)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !friends.isEmpty {
                    Button("See all \(friends.count)", action: showAll)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                }
            }
            PageRow {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(friends) { link in
                        FriendChip(person: link.person, status: statuses[link.id] ?? FriendStatus())
                    }
                    addChip
                }
                .padding(.vertical, 4)
            }
            // The chips keep their size; the full list (See all) grows with the text.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            if friends.isEmpty && loaded {
                Text("Friends see your library and progress, even outside a club.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var addChip: some View {
        Button(action: showAll) {
            VStack(spacing: 5) {
                Circle()
                    .strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(width: FriendChip.photo, height: FriendChip.photo)
                    .overlay {
                        Image(systemName: "plus").font(.body.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    }
                Text("Add").font(.caption.weight(.medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            .frame(width: FriendChip.width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a friend")
    }
}

/// One friend in the bar: photo, first name, and "18 min" (reading now) or "2h ago".
private struct FriendChip: View {
    let person: Person
    let status: FriendStatus

    static let photo: CGFloat = 56
    static let width: CGFloat = 68

    var body: some View {
        let reading = status.reading
        let caption = status.chipCaption()
        NavigationLink(value: PersonRoute(username: person.username)) {
            VStack(spacing: 5) {
                // The ring takes 3pt a side, so a ringed photo is the same size as a plain one.
                PresenceAvatar(person: person, reading: reading != nil, size: reading != nil ? Self.photo - 6 : Self.photo)
                    .overlay(alignment: .bottomTrailing) {
                        if let reading {
                            BookCoverView(title: reading.book.title, author: reading.book.authors.first, url: reading.book.coverURL, width: 22)
                                .offset(x: 7, y: 5)
                                .accessibilityHidden(true)
                        }
                    }
                Text(person.displayName.split(separator: " ").first.map(String.init) ?? person.displayName)
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(caption ?? " ")
                    .font(.caption2.weight(reading != nil ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(reading != nil ? Theme.success : Theme.inkFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(width: Self.width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .friendMenu(person, bookId: status.book?.id)
    }

    private var label: String {
        if let reading = status.reading {
            return "\(person.displayName), reading \(reading.book.title) for \(FriendStatus.readingTime(reading.startedAt))"
        }
        if let line = status.line() { return "\(person.displayName), \(line)" }
        return person.displayName
    }
}

/// A friend in the full list: what they're reading now (green), or their last progress, with
/// the book's cover. Their @username when there is nothing to show yet.
struct FriendStatusRowView: View {
    let person: Person
    let status: FriendStatus
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: PersonRoute(username: person.username)) {
                who.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A row has no edge of its own, and iOS moves the lifted copy over the row above when
            // the menu needs the room: on a card, neither shows through the other.
            .friendMenu(person, bookId: status.book?.id) {
                who.padding(14).frame(width: 300).background(Theme.surfaceRaised)
            }
            if let book = status.book {
                NavigationLink(value: BookRoute(bookId: book.id)) {
                    BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 30)
                }
                .zoomsFromCover(of: book.id)
                .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
                .accessibilityLabel(book.title)
            }
        }
        .padding(.vertical, 8)
    }

    /// Their photo, name and what they're on: the row, and the card it lifts into when held.
    private var who: some View {
        // No-break spaces keep "· 2h" on the line with the last word of the title.
        let line = status.line()?.replacingOccurrences(of: " · ", with: "\u{00A0}·\u{00A0}")
        let reading = status.reading != nil
        let ax = typeSize.isAccessibilitySize
        return HStack(spacing: 12) {
            PresenceAvatar(person: person, reading: reading, size: reading ? 32 : 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(ax ? 3 : 1)
                Text(line ?? "@\(person.username)")
                    .font(.caption)
                    .foregroundStyle(reading ? Theme.success : line != nil ? Theme.inkMuted : Theme.inkFaint)
                    .lineLimit(ax ? 4 : 2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Everyone in one place, a tap from the Friends bar: search (your friends and new people),
/// people you likely know, your friends with what they're reading, requests you sent, and
/// who you blocked. The website's /friends/people.
struct FriendsListSheet: View {
    let api: AuroraAPI
    let data: FriendsData
    /// Reloads Friends after adding, canceling or unblocking.
    let reload: () async -> Void

    @State private var query = ""
    @State private var results: [Person] = []
    @State private var searching = false
    @State private var error: String?
    @State private var myUsername: String?
    @FocusState private var searchFocused: Bool

    private var overview: FriendsOverview { data.shownOverview }
    private var statuses: [UUID: FriendStatus] { FriendStatus.statuses(reading: data.readingNow, activity: data.activity, lastActive: data.lastActive) }
    private var typed: String { query.trimmingCharacters(in: .whitespaces) }
    private var isSearching: Bool { typed.count >= 2 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchField
                    if isSearching {
                        searchResults
                    } else {
                        if !data.suggestions.isEmpty { suggested }
                        friendsCard
                        if !overview.outgoing.isEmpty { sentCard }
                        if !overview.blocked.isEmpty { blockedCard }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .ambientBackground()
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(placement: .confirmationAction)
            .socialDestinations(api: api)
        }
        // A sheet of its own: the book menus on these rows need their host here too.
        .bookActions(api: api)
        .sheetClose("Done")
        .followsAppTheme()
        .usageScreen("People")
        .usageNoResults(.people, when: isSearching && !searching && results.isEmpty && friendMatches.isEmpty)
        .task(id: query) { await search() }
        .task { myUsername = (try? await api.editableProfile())?.username }
        .errorAlert($error)
    }

    // MARK: Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                // Leaves the field the room at accessibility sizes.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            TextField("Search friends or find people", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
            if !query.isEmpty {
                Button {
                    // Clearing is a step in typing a new search: the keyboard stays.
                    KeyboardDismissal.keepOpen()
                    query = ""
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkFaint) }
                    .accessibilityLabel("Clear search")
            }
        }
        .glassField()
    }

    private var friendMatches: [FriendLink] {
        FriendStatus.match(FriendStatus.order(overview.friends, by: statuses), query: query)
    }

    @ViewBuilder private var searchResults: some View {
        let friendIds = Set(overview.friends.map(\.person.id))
        let matches = friendMatches
        let others = results.filter { !friendIds.contains($0.id) }
        if !matches.isEmpty {
            BookPageCard(title: "Your friends") {
                rows(matches) { link in FriendStatusRowView(person: link.person, status: statuses[link.id] ?? FriendStatus()) }
            }
        }
        if !others.isEmpty {
            BookPageCard(title: matches.isEmpty ? "People" : "More people") {
                rows(others) { person in
                    PersonRowView(person: person) { searchAction(person) }
                }
            }
        }
        if matches.isEmpty && others.isEmpty {
            if searching {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                invite
            }
        }
    }

    /// What a found person's row offers: accept their request, nothing while yours waits, or Add.
    @ViewBuilder private func searchAction(_ person: Person) -> some View {
        if let request = overview.incoming.first(where: { $0.person.id == person.id }) {
            Button("Accept") { act(showing: .accept(request.friendshipId)) { try await api.acceptFriend(friendshipId: request.friendshipId) } }
                .buttonStyle(.smallPill(selected: true))
        } else if overview.outgoing.contains(where: { $0.person.id == person.id }) || data.taps.isRequesting(person.id) {
            Text("Requested").font(.caption).foregroundStyle(Theme.inkFaint)
        } else {
            Button("Add") { act(showing: .request(person.id)) { try await api.addFriend(person.id) } }
                .buttonStyle(.smallPill)
        }
    }

    /// Nobody by that name: they may not be here yet, so offer your link to send them.
    private var invite: some View {
        VStack(spacing: 10) {
            Text("Nobody by that name yet").font(Theme.display(20)).foregroundStyle(Theme.ink)
            Text("Send them your link. Once they join, they can add you in one tap.")
                .font(.subheadline).foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let myUsername {
                ShareLink(item: AppConfig.webURL.appending(path: "people/\(myUsername)"), message: Text("Add me on Book Worms")) {
                    Label("Invite a friend", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pillSecondary)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .glassPanel()
    }

    // MARK: Everyone

    /// People you likely already know. Not shown at all when there is nobody to suggest.
    private var suggested: some View {
        BookPageCard(title: "Suggested") {
            rows(data.suggestions) { suggestion in
                PersonRowView(person: suggestion.person, note: suggestion.label) {
                    if data.taps.isRequesting(suggestion.person.id) {
                        Text("Requested").font(.caption).foregroundStyle(Theme.inkFaint)
                    } else {
                        Button(suggestion.action) { act(showing: .request(suggestion.person.id)) { try await api.addFriend(suggestion.person.id) } }
                            .buttonStyle(.smallPill)
                    }
                }
            }
        }
    }

    private var friendsCard: some View {
        BookPageCard(title: "Your friends") {
            if !overview.friends.isEmpty { count(overview.friends.count) }
        } content: {
            if overview.friends.isEmpty {
                Text(data.loaded ? "No friends yet. Search for someone by name or @username, or add people from your clubs." : "Loading…")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                rows(FriendStatus.order(overview.friends, by: statuses)) { link in
                    FriendStatusRowView(person: link.person, status: statuses[link.id] ?? FriendStatus())
                }
            }
        }
    }

    private var sentCard: some View {
        BookPageCard(title: "Sent") {
            count(overview.outgoing.count)
        } content: {
            rows(overview.outgoing) { link in
                PersonRowView(person: link.person) {
                    Button("Cancel") { act(showing: .remove(link.friendshipId)) { try await api.removeFriendship(link.friendshipId) } }
                        .buttonStyle(.smallPill)
                }
            }
        }
    }

    private var blockedCard: some View {
        BookPageCard(title: "Blocked") {
            count(overview.blocked.count)
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                Text("They can't see you and you can't see them. They aren't told.")
                    .font(.caption).foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(overview.blocked) { p in
                    HStack {
                        Text(p.displayName).foregroundStyle(Theme.ink)
                        Text("@\(p.username)").foregroundStyle(Theme.inkFaint)
                        Spacer()
                        Button("Unblock") { act { try await api.unblock(p.id) } }
                            .buttonStyle(.smallPill)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func count(_ n: Int) -> some View {
        Text("\(n)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkFaint)
    }

    /// Rows with a hairline between them.
    private func rows<Item: Identifiable, Row: View>(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                row(item)
                if item.id != items.last?.id { RowDivider() }
            }
        }
    }

    // MARK: Work

    private func search() async {
        let q = query
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            searching = false
            return
        }
        searching = true
        // Debounce typing.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await api.searchPeople(q)) ?? []
        guard !Task.isCancelled else { return }
        results = found
        searching = false
    }

    /// Runs a friend action. With `tap`, the lists show it at once: a failure takes it straight
    /// back, and a success keeps it until the fresh lists are in.
    private func act(showing tap: FriendTaps.Tap? = nil, _ work: @escaping () async throws -> Void) {
        let key = tap.map { tap in Motion.run { data.taps.begin(tap) } }
        Task {
            let ok = await performed($error, work)
            if !ok, let key { Motion.run { data.taps.end(key) } }
            await reload()
            if ok, let key { Motion.run { data.taps.end(key) } }
        }
    }
}

/// The friends list on its own, for places outside Social that send you to find someone (Home's
/// "Add a friend", "Share with friends" while you have none). It opens over where you are, so
/// closing it goes back there instead of leaving you on the Social tab.
struct FindFriendsSheet: View {
    let api: AuroraAPI
    @State private var data = FriendsData()

    var body: some View {
        FriendsListSheet(api: api, data: data) { await load() }
            .task { await load() }
    }

    private func load() async {
        async let suggestions = api.friendSuggestions()
        if let overview = try? await api.friendsOverview() {
            data.overview = overview
            let ids = overview.friends.map(\.person.id)
            async let reading = api.readingNow(userIds: ids)
            async let seen = api.lastActive(userIds: ids)
            data.readingNow = (try? await reading) ?? []
            data.lastActive = (try? await seen) ?? [:]
        }
        data.suggestions = await suggestions
        data.loaded = true
    }
}
