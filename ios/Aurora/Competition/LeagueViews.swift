import SwiftUI

// The league and duels screen, matching the website's /friends/league, and the cards that
// lead to it (Social's Friends half, Home on Mondays). Mirrors src/components/league.tsx.

/// Navigation value for the league screen, so any stack can push it.
struct LeagueRoute: Hashable {
    var lastWeek = false
}

private func firstName(_ person: Person) -> String {
    person.displayName.split(separator: " ").first.map(String.init) ?? person.displayName
}

/// A club and the quests it has running.
struct ClubQuestGroup: Identifiable {
    let club: ClubSummary
    let quests: [QuestRow]
    var id: UUID { club.id }
}

/// League board, duels, a way to challenge a friend, and your clubs' quests.
struct LeagueView: View {
    let api: AuroraAPI
    var startsOnLastWeek = false
    @Environment(NotificationsModel.self) private var notificationsModel: NotificationsModel?
    @State private var thisWeek = League()
    @State private var lastWeek: League?
    @State private var showsLastWeek = false
    @State private var duels: [Duel] = []
    @State private var friends: [Person] = []
    @State private var quests: [ClubQuestGroup] = []
    @State private var me: UUID?
    @State private var loaded = false
    @State private var saving = false
    @State private var challenging = false
    @State private var error: String?
    /// The league itself didn't load: said on the page (pull to retry), not in an alert.
    @State private var leagueFailed = false

    private var league: League { showsLastWeek ? (lastWeek ?? League(joined: thisWeek.joined)) : thisWeek }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Friendly competition, scored in pages read, so paper, ebooks and audiobooks all count the same.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                if leagueFailed {
                    EmptyNote("Couldn't load the league", detail: "Pull down to try again.")
                        .glassPanel()
                }
                if loaded {
                    leagueCard
                    duelsCard
                    if !quests.isEmpty { questsCard }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("League and duels")
        .usageScreen("League")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .task {
            if !loaded {
                showsLastWeek = startsOnLastWeek
                await load()
            }
        }
        .task { notificationsModel?.seen(friends: true) }
        .refreshable { await load() }
        .sheet(isPresented: $challenging) {
            ChallengeSheet(api: api, friends: friends) { await load() }
        }
        .errorAlert($error)
    }

    // MARK: League

    private var leagueCard: some View {
        SectionCard(
            title: showsLastWeek ? "Last week" : "This week's league",
            subtitle: league.weekStart.map(Competition.weekLabel)
        ) {
            if thisWeek.joined {
                CardAction(showsLastWeek ? "This week" : "Last week") {
                    showsLastWeek.toggle()
                    if showsLastWeek, lastWeek == nil { Task { await loadLastWeek() } }
                }
            }
        } content: {
            if !thisWeek.joined {
                VStack(alignment: .leading, spacing: 12) {
                    EmptyNote(
                        "A weekly league with your friends",
                        detail: "Join to see how your week compares with friends who have joined too. They see your pages, days read and finishes for the week, and nothing else."
                    )
                    Button(saving ? "Joining…" : "Join the league") { setJoined(true) }
                        .buttonStyle(.pill)
                        .disabled(saving)
                }
            } else if showsLastWeek, lastWeek == nil {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if showsLastWeek { PodiumView(league: league, me: me) }
                    LeagueBoardView(league: league, me: me)
                    if league.rows.count <= 1 {
                        Text("Just you so far. Friends join from this page or from Settings, and show up here as soon as they do.")
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    Text(Competition.leagueRules).font(.caption).foregroundStyle(Theme.inkFaint)
                    Button("Leave the league") { setJoined(false) }
                        .buttonStyle(.smallPill)
                        .disabled(saving)
                }
            }
        }
    }

    // MARK: Duels

    private var duelsCard: some View {
        let invitations = duels.filter { $0.row.status == "pending" && $0.row.opponentId == me }
        let running = duels.filter { $0.row.status == "active" || ($0.row.status == "pending" && $0.row.challengerId == me) }
        let results = duels.filter { $0.row.status == "finished" }
        return SectionCard(title: "Duels") {
            if !friends.isEmpty { CardAction("Challenge a friend") { challenging = true } }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                if duels.isEmpty {
                    EmptyNote(
                        "No duels yet",
                        detail: friends.isEmpty
                            ? "Add a friend first, then you can challenge them here."
                            : "Challenge a friend to a week of reading, or race them through a book."
                    )
                }
                duelGroup("Invitations", invitations)
                duelGroup("Running", running)
                duelGroup("Recent results", results)
                if duels.isEmpty, !friends.isEmpty {
                    Button("Challenge a friend") { challenging = true }
                        .buttonStyle(.pill)
                }
            }
        }
    }

    @ViewBuilder
    private func duelGroup(_ title: String, _ list: [Duel]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                ForEach(list) { duel in
                    DuelCardView(duel: duel, me: me) { accept in
                        act { try await api.respondToDuel(duel.id, accept: accept) }
                    } onCancel: {
                        act { try await api.cancelDuel(duel.id) }
                    }
                    if duel.id != list.last?.id { RowDivider() }
                }
            }
        }
    }

    // MARK: Quests

    private var questsCard: some View {
        SectionCard(title: "Your clubs' quests") {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(quests) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink(value: ClubRoute.club(group.club.id)) {
                            Text(group.club.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        }
                        .buttonStyle(.plain)
                        ClubQuestBars(quests: group.quests, showsHeading: false)
                    }
                }
            }
        }
    }

    // MARK: Loading

    private func load() async {
        me = try? await api.currentUserId()
        async let leagueTask = api.league(weeksAgo: 0)
        async let duelsTask = api.myDuels()
        async let friendsTask = api.friendsOverview()
        async let clubsTask = api.myClubs()
        do {
            thisWeek = try await leagueTask
            leagueFailed = false
        } catch {
            leagueFailed = true
        }
        duels = (try? await duelsTask) ?? duels
        if let overview = try? await friendsTask { friends = overview.friends.map(\.person) }
        let clubs = (try? await clubsTask) ?? []
        var groups: [ClubQuestGroup] = []
        for club in clubs {
            let open = ((try? await api.clubQuests(clubId: club.id)) ?? []).filter { !$0.completed }
            if !open.isEmpty { groups.append(ClubQuestGroup(club: club, quests: open)) }
        }
        quests = groups
        if showsLastWeek || lastWeek != nil { await loadLastWeek() }
        loaded = true
    }

    private func loadLastWeek() async {
        if let board = try? await api.league(weeksAgo: 1) { lastWeek = board }
    }

    private func setJoined(_ joined: Bool) {
        saving = true
        Task {
            await perform($error) { try await api.setLeagueJoined(joined) }
            if !joined {
                showsLastWeek = false
                lastWeek = nil
            }
            await load()
            saving = false
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

// MARK: - Board and podium

/// The week's two rankings: points (pages plus finishes) and days read. Side by side when
/// there's room (an unfolded Duo, iPad), stacked on a phone.
struct LeagueBoardView: View {
    let league: League
    let me: UUID?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                points.frame(minWidth: 250)
                days.frame(minWidth: 200)
            }
            VStack(alignment: .leading, spacing: 18) {
                points
                days
            }
        }
    }

    private var points: some View {
        ranking("Points", league.rows) { entry in
            (entry.row.rank, Competition.n(entry.row.points), entry.row.detail)
        }
    }

    private var days: some View {
        ranking("Days read", league.byDays) { entry in
            (entry.row.daysRank, "\(entry.row.days)/7", nil)
        }
    }

    private func ranking(_ title: String, _ rows: [LeagueEntry], _ values: @escaping (LeagueEntry) -> (rank: Int, value: String, detail: String?)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
            ForEach(rows) { entry in
                let v = values(entry)
                let mine = entry.row.userId == me
                NavigationLink(value: PersonRoute(username: entry.person.username)) {
                    HStack(spacing: 10) {
                        Text("\(v.rank)").font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint).frame(width: 18, alignment: .leading)
                        AvatarImage(url: entry.person.avatarUrl, name: entry.person.displayName)
                            .frame(width: 28, height: 28)
                            .font(.system(size: 11))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mine ? "You" : firstName(entry.person))
                                .font(.subheadline.weight(mine ? .semibold : .regular))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            if let detail = v.detail {
                                Text(detail).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(v.value)
                            .font(.subheadline.monospacedDigit().weight(mine ? .semibold : .regular))
                            .foregroundStyle(Theme.ink)
                            .fixedSize()
                    }
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                if entry.id != rows.last?.id { RowDivider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Last week's top three, for Home on Mondays and the top of last week's board.
struct PodiumView: View {
    let league: League
    let me: UUID?

    private static let medals = ["🥇", "🥈", "🥉"]

    var body: some View {
        let top = league.podium
        if !top.isEmpty, let weekStart = league.weekStart {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(top) { entry in
                    HStack(spacing: 8) {
                        Text(Self.medals[max(0, min(2, entry.row.rank - 1))]).accessibilityHidden(true)
                        AvatarImage(url: entry.person.avatarUrl, name: entry.person.displayName)
                            .frame(width: 26, height: 26)
                            .font(.system(size: 10))
                        Text(entry.row.userId == me ? "You" : firstName(entry.person))
                            .font(.subheadline.weight(entry.row.userId == me ? .semibold : .regular))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Competition.n(entry.row.points)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(Competition.ordinal(entry.row.rank)): \(entry.row.userId == me ? "You" : firstName(entry.person)), \(Competition.n(entry.row.points)) points")
                }
                if let mine = league.rows.first(where: { $0.row.userId == me }), mine.row.rank > 3 {
                    Text("You came \(Competition.ordinal(mine.row.rank)) with \(Competition.n(mine.row.points)) points.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                }
                Text("Week of \(Competition.weekLabel(weekStart))").font(.caption).foregroundStyle(Theme.inkFaint)
            }
        }
    }
}

/// Home on Mondays: how last week's league ended. Nothing unless you're in it and someone read.
struct LastWeekLeagueCard: View {
    let league: League
    let me: UUID?

    var body: some View {
        if !league.podium.isEmpty {
            NavigationLink(value: LeagueRoute(lastWeek: true)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Last week's league").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("Full board")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    }
                    PodiumView(league: league, me: me)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
            }
            .buttonStyle(.plain)
        }
    }
}

/// The way in from Social's Friends half: your place this week and any duels waiting.
struct LeagueSummaryCard: View {
    let league: League
    let duels: [Duel]
    let me: UUID?

    private var invites: Int { duels.filter { $0.row.status == "pending" && $0.row.opponentId == me }.count }
    private var running: Int { duels.filter { $0.row.status == "active" }.count }

    /// Your place in big serif figures, like the numbers on a book's page, with the rest beside it.
    @ViewBuilder private var leagueSummary: some View {
        if league.joined, let mine = league.rows.first(where: { $0.row.userId == me }) {
            let ranked = league.rows.count > 1
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ranked ? Competition.ordinal(mine.row.rank) : Competition.n(mine.row.points))
                    .font(Theme.display(36))
                    .foregroundStyle(Theme.ink)
                Text(ranked
                     ? "of \(league.rows.count) this week · \(Competition.n(mine.row.points)) points"
                     : "points this week. No friends in the league yet.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.leading)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(league.joined
                 ? "0 points this week. No friends in the league yet."
                 : "A weekly league with friends, scored in pages read, so every format counts the same.")
                .font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
        }
    }

    private var duelLine: String {
        if invites > 0 { return "\(invites == 1 ? "A friend has" : "\(invites) friends have") challenged you to a duel." }
        if running > 0 { return "\(running) \(running == 1 ? "duel" : "duels") running." }
        return "Challenge a friend to a duel."
    }

    var body: some View {
        NavigationLink(value: LeagueRoute()) {
            VStack(alignment: .leading, spacing: 10) {
                // The pill goes under the heading at accessibility sizes.
                SectionHeaderRow(alignment: .center) {
                    Text("League and duels").font(Theme.display(20)).foregroundStyle(Theme.ink)
                } trailing: {
                    Text(invites > 0 ? "Answer" : league.joined ? "Open" : "Join")
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .foregroundStyle(invites > 0 || !league.joined ? Theme.primaryInk : Theme.ink)
                        .background(Capsule().fill(invites > 0 || !league.joined ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.surface)))
                        .overlay { if !(invites > 0 || !league.joined) { Capsule().stroke(Theme.line) } }
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                leagueSummary
                Text(duelLine).font(.subheadline).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Duels

/// One duel from your side: who, what, the score so far and what you can do.
struct DuelCardView: View {
    let duel: Duel
    let me: UUID?
    var onRespond: (Bool) -> Void
    var onCancel: () -> Void

    var body: some View {
        let other = duel.other(for: me)
        let name = firstName(other)
        let side = duel.row.side(viewer: me ?? duel.row.challengerId, otherName: name)
        let total = duel.row.metric == .finish ? 100 : max(side.mine, side.theirs, 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                NavigationLink(value: PersonRoute(username: other.username)) {
                    AvatarImage(url: other.avatarUrl, name: other.displayName)
                        .frame(width: 38, height: 38)
                        .font(.system(size: 15))
                        // Looks 38pt, but taps land up to 3pt around it (44pt in all).
                        .padding(3)
                        .contentShape(Rectangle())
                        .padding(-3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(other.displayName)
                VStack(alignment: .leading, spacing: 2) {
                    (Text(duel.row.title(bookTitle: duel.book?.title)).fontWeight(.semibold).foregroundColor(Theme.ink)
                        + Text(" with \(name)").foregroundColor(Theme.inkMuted))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(side.line).font(.subheadline).foregroundStyle(side.outcome == .won ? Theme.success : Theme.inkMuted)
                }
                Spacer(minLength: 0)
                if side.outcome == .won { Text("🏆").accessibilityHidden(true) }
            }
            if duel.row.status != "pending" {
                VStack(spacing: 8) {
                    scoreRow("You", side.mine, total, bold: true)
                    scoreRow(name, side.theirs, total, bold: false)
                }
            }
            if duel.row.status == "pending" {
                HStack(spacing: 8) {
                    if side.iChallenged {
                        Button("Take it back", action: onCancel).buttonStyle(.smallPill)
                    } else {
                        Button("Accept") { onRespond(true) }.buttonStyle(.smallPill(selected: true))
                        Button("Not now") { onRespond(false) }.buttonStyle(.smallPill)
                    }
                }
            }
            if duel.row.status == "active", duel.row.metric == .finish {
                HStack(spacing: 8) {
                    if let book = duel.book {
                        NavigationLink(value: BookRoute(bookId: book.id)) { Text("Open the book") }
                            .buttonStyle(.smallPill)
                    }
                    Button("Call it off", action: onCancel).buttonStyle(.smallPill)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func scoreRow(_ label: String, _ score: Double, _ total: Double, bold: Bool) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.subheadline.weight(bold ? .semibold : .regular))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .frame(width: 72, alignment: .leading)
            AuroraProgressBar(fraction: score / total, height: 6)
            Text(Competition.duelScore(duel.row.metric, score))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.inkMuted)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(Competition.duelScore(duel.row.metric, score))")
    }
}

/// Challenge a friend: who, what it's about, and how long (or which book).
struct ChallengeSheet: View {
    let api: AuroraAPI
    let friends: [Person]
    /// A friend to start with (from their profile's "Challenge to a duel").
    var preselected: UUID?
    var onSent: () async -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @State private var friendId: UUID?
    @State private var metric: DuelMetric = .pages
    @State private var length = 7
    @State private var bookId: UUID?
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    /// Books in your library you haven't finished, for a race to the end.
    private var raceBooks: [ShelfEntry] {
        (shelf?.entries ?? []).filter { $0.status == "reading" || $0.status == "want_to_read" }
    }

    private var chosenFriend: UUID? { friendId ?? preselected ?? friends.first?.id }
    private var chosenBook: UUID? { bookId ?? raceBooks.first?.bookId }
    private var canSend: Bool { chosenFriend != nil && (metric != .finish || chosenBook != nil) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if sent {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Challenge sent").font(Theme.display(24)).foregroundStyle(Theme.ink)
                            Text("The clock starts when they accept.").foregroundStyle(Theme.inkMuted)
                        }
                    } else if friends.isEmpty {
                        Text("Add a friend first, then you can challenge them here.").foregroundStyle(Theme.inkMuted)
                    } else {
                        form
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationTitle("Challenge a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .followsAppTheme()
    }

    @ViewBuilder private var form: some View {
        field("Friend") {
            Picker("Friend", selection: Binding(get: { chosenFriend }, set: { friendId = $0 })) {
                ForEach(friends) { friend in
                    Text(friend.displayName).tag(Optional(friend.id))
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
        }
        field("What decides it") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(DuelMetric.allCases) { m in
                    Button { metric = m } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: metric == m ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(metric == m ? Theme.accent : Theme.inkFaint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(m.hint).font(.footnote).foregroundStyle(Theme.inkMuted)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(metric == m ? .isSelected : [])
                }
            }
        }
        if metric == .finish {
            field("Book") {
                if raceBooks.isEmpty {
                    Text("Add the book to your library first, then pick it here.").font(.footnote).foregroundStyle(Theme.inkMuted)
                } else {
                    Picker("Book", selection: Binding(get: { chosenBook }, set: { bookId = $0 })) {
                        ForEach(raceBooks) { entry in
                            Text(entry.book.title).tag(Optional(entry.bookId))
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
                }
            }
        } else {
            field("How long") {
                HStack(spacing: 8) {
                    ForEach(Competition.duelLengths, id: \.self) { days in
                        Button(days == 7 ? "One week" : "Two weeks") { length = days }
                            .buttonStyle(.smallPill(selected: length == days))
                            .accessibilityAddTraits(length == days ? .isSelected : [])
                    }
                }
            }
        }
        if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
        Button(sending ? "Sending…" : "Send challenge") { send() }
            .buttonStyle(.pillWide)
            .disabled(!canSend || sending)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            content()
        }
    }

    private func send() {
        guard let opponent = chosenFriend else { return }
        sending = true
        error = nil
        Task {
            do {
                try await api.createDuel(
                    opponent: opponent,
                    metric: metric,
                    lengthDays: metric == .finish ? nil : length,
                    bookId: metric == .finish ? chosenBook : nil
                )
                sent = true
                await onSent()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't send the challenge. Try again."
            }
            sending = false
        }
    }
}

// MARK: - Club quests

/// A club's running quests as progress bars. Nothing when there are none.
struct ClubQuestBars: View {
    let quests: [QuestRow]
    var showsHeading = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let open = quests.filter { !$0.completed }
        if !open.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if showsHeading {
                    Text("Club quests").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                }
                ForEach(open) { quest in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(quest.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        AuroraProgressBar(fraction: quest.fraction, height: 6)
                        // At accessibility sizes "27 from you" goes under the count: side by side
                        // they were wider than the screen and pushed the whole club page sideways.
                        let ax = typeSize.isAccessibilitySize
                        AnyLayout(ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout())) {
                            Text(quest.progressText)
                            if !ax { Spacer(minLength: 8) }
                            if quest.isPages, let mine = quest.myPages, mine > 0 {
                                Text("\(Competition.n(mine)) from you")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Seals for the quests a club has completed, newest first.
struct ClubSeals: View {
    let quests: [QuestRow]

    var body: some View {
        let seals = quests.filter(\.completed)
        if let latest = seals.first {
            HStack(spacing: 8) {
                HStack(spacing: -6) {
                    ForEach(seals.prefix(5)) { quest in
                        AchievementStamp(symbol: quest.sealSymbol, tone: .gold, size: 34)
                    }
                }
                Text(seals.count == 1 ? latest.sealLabel : "\(seals.count) quests completed, latest: \(latest.sealLabel)")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(seals.count == 1 ? "Club seal: \(latest.sealLabel)" : "\(seals.count) club seals, latest: \(latest.sealLabel)")
        }
    }
}
