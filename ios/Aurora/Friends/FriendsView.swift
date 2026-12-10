import SwiftUI

/// The Friends tab, matching the website's /friends: requests, what friends are reading,
/// finding people, your friends, sent requests and blocked people.
struct FriendsView: View {
    let api: AuroraAPI
    @State private var overview = FriendsOverview()
    @State private var activity: [FriendActivity] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var results: [Person] = []
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Friends see your shelf and progress, even outside a club.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                    findPeople
                    if !overview.incoming.isEmpty { requests }
                    activityCard
                    friendsCard
                    if !overview.blocked.isEmpty { blockedCard }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(AmbientBackground())
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Friends")
            .toolbarBackground(.hidden, for: .navigationBar)
            .socialDestinations(api: api)
            .refreshable { await load() }
            .task { if !loaded { await load() } }
            .task(id: query) { await search() }
            .errorAlert($error)
        }
    }

    // MARK: Sections

    private var findPeople: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                TextField("Find people by name or @username", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkFaint) }
                        .accessibilityLabel("Clear search")
                }
            }
            .glassField()
            if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                VStack(alignment: .leading, spacing: 0) {
                    if searching && results.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
                    } else if results.isEmpty {
                        Text("Nobody found.").font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                    ForEach(results) { p in
                        PersonRowView(person: p) {
                            if !overview.knownIds.contains(p.id) {
                                Button("Add") { act { try await api.addFriend(p.id) } }
                                    .buttonStyle(.smallPill)
                            }
                        }
                        if p.id != results.last?.id { RowDivider() }
                    }
                }
                .glassPanel(padding: 16)
            }
        }
    }

    private var requests: some View {
        SectionCard(title: "Requests") {
            VStack(spacing: 0) {
                ForEach(overview.incoming) { link in
                    PersonRowView(person: link.person) {
                        Button("Accept") { act { try await api.acceptFriend(friendshipId: link.friendshipId) } }
                            .buttonStyle(.smallPill(selected: true))
                        Button("Decline") { act { try await api.removeFriendship(link.friendshipId) } }
                            .buttonStyle(.smallPill)
                    }
                    if link.id != overview.incoming.last?.id { RowDivider() }
                }
            }
        }
    }

    private var activityCard: some View {
        SectionCard(title: "What friends are reading") {
            if activity.isEmpty {
                EmptyNote(loaded ? "Quiet for now" : "Loading…", detail: loaded ? "When friends log progress, it shows up here." : nil)
            } else {
                VStack(spacing: 0) {
                    ForEach(activity) { a in
                        if let user = a.user, let book = a.book {
                            ActivityRow(user: user, book: book, percent: a.percent, createdAt: a.createdAt)
                            if a.id != activity.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
    }

    private var friendsCard: some View {
        SectionCard(title: "Friends", subtitle: overview.friends.isEmpty ? nil : "\(overview.friends.count)") {
            VStack(alignment: .leading, spacing: 0) {
                if overview.friends.isEmpty {
                    Text("Search for someone above, or add people from your clubs.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                ForEach(overview.friends) { link in
                    PersonRowView(person: link.person)
                    if link.id != overview.friends.last?.id { RowDivider() }
                }
                if !overview.outgoing.isEmpty {
                    Text("Sent").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).padding(.top, 14)
                    ForEach(overview.outgoing) { link in
                        PersonRowView(person: link.person) {
                            Button("Cancel") { act { try await api.removeFriendship(link.friendshipId) } }
                                .buttonStyle(.smallPill)
                        }
                    }
                }
            }
        }
    }

    private var blockedCard: some View {
        SectionCard(title: "Blocked") {
            VStack(alignment: .leading, spacing: 0) {
                Text("They can't see you and you can't see them. They aren't told.")
                    .font(.caption).foregroundStyle(Theme.inkFaint)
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

    // MARK: Loading

    private func load() async {
        do {
            let o = try await api.friendsOverview()
            overview = o
            activity = (try? await api.friendActivity(friendIds: o.friends.map(\.person.id))) ?? []
        } catch {
            if !loaded { self.error = "Couldn't load your friends. Pull to try again." }
        }
        loaded = true
    }

    private func search() async {
        let q = query
        guard q.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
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

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// "Sam is 40% through Piranesi" with the cover and when.
struct ActivityRow: View {
    let user: Person
    let book: BookSummary
    let percent: Double
    let createdAt: String

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 34)
            NavigationLink(value: PersonRoute(username: user.username)) {
                (Text(user.displayName).fontWeight(.semibold).foregroundColor(Theme.ink)
                    + Text(percent >= 100 ? " finished " : " is \(Int(percent.rounded(.down)))% through ").foregroundColor(Theme.inkMuted)
                    + Text(book.title).fontWeight(.semibold).foregroundColor(Theme.ink))
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Text(Timestamp.short(createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .padding(.vertical, 8)
    }
}

extension View {
    /// Lets any navigation stack push profiles and club screens.
    func socialDestinations(api: AuroraAPI) -> some View {
        navigationDestination(for: PersonRoute.self) { route in
            PersonView(api: api, username: route.username)
        }
        .navigationDestination(for: BookRoute.self) { route in
            BookRouteView(api: api, bookId: route.bookId)
        }
        .navigationDestination(for: ClubRoute.self) { route in
            switch route {
            case .club(let id): ClubView(api: api, clubId: id)
            case .discussion(let clubId, let clubBookId): DiscussionView(api: api, clubId: clubId, clubBookId: clubBookId)
            case .meetings(let id): MeetingsView(api: api, clubId: id)
            case .meeting(let clubId, let meetingId): MeetingDetailView(api: api, clubId: clubId, meetingId: meetingId)
            case .vote(let id): VoteView(api: api, clubId: id)
            case .polls(let id): PollsView(api: api, clubId: id)
            case .wishlists(let id): WishlistOverlapView(api: api, clubId: id)
            case .reports(let id): ClubReportsView(api: api, clubId: id)
            }
        }
    }
}
