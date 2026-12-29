import SwiftUI

// MARK: - Book vote (ranked choice)

/// Pick the next book: nominate, rank, and let the count decide (Borda count, on the server).
struct VoteView: View {
    let api: AuroraAPI
    let clubId: UUID
    @State private var club: AuroraAPI.ClubDetail?
    /// Everyone's place in the book the club is reading, while the winner is news.
    @State private var progress: [MemberProgress] = []
    @State private var open: RoundDetail?
    @State private var last: RoundDetail?
    @State private var me: UUID?
    @State private var loaded = false
    @State private var nominating = false
    @State private var startingRound = false
    @State private var confirmCancel = false
    @State private var confirmOpen = false
    @State private var confirmClose = false
    @State private var confirmBack = false
    /// Someone else's nomination an admin is about to take out.
    @State private var removing: Nomination?
    /// A round is moving on, so its button waits: it changes what it does once it has.
    @State private var advancing = false
    @State private var ranking: [UUID] = []
    /// The order isn't the one that was sent: this device keeps it.
    @State private var unsent = false
    private let kept = BookVote.KeptOrders()
    /// The vote that was sent is open again, to change.
    @State private var changing = false
    @State private var saving = false
    /// Goes up when your vote turns from the ballot to what was sent, or back.
    @State private var turns = 0
    /// The step before this one, tapped to look back at.
    @State private var looking: Int?
    /// Until voting opens: what the club wants to read, and who brought a list.
    @State private var wanted: [WishlistOverlap] = []
    @State private var lists: [ClubWishlistShare] = []
    /// The books an admin picked to start the round with; nil until they're loaded, when the ones
    /// on more than one list start picked.
    @State private var picked: Set<UUID>?
    /// What the club shows people who aren't in it, to share while a round is open.
    @State private var showing: ClubShowing?
    @State private var picture: ShareCard.Request?
    @State private var sharing = false
    @State private var error: String?

    private var isAdmin: Bool { club?.myRole.isAdmin == true }
    private var voters: [BookVote.Member] { club?.members.map(\.voter) ?? [] }
    /// What won is news for a week and until it's started, unless the next round is already open.
    private var winnerLeads: Bool { loaded && open == nil && isNews(last, in: club) }
    private func isNews(_ last: RoundDetail?, in club: AuroraAPI.ClubDetail?) -> Bool {
        guard let last, let winner = last.round.winnerBookId else { return false }
        return BookVote.winnerIsNews(last.round.closedAt, place: club?.books.first { $0.bookId == winner }?.status)
    }

    /// The page, with everything it asks before it does.
    var body: some View {
        page
            .asksFirst("Cancel this round?", isPresented: $confirmCancel, confirm: "Cancel round", message: "Its nominations and votes are deleted.") {
                if let open { act { try await api.cancelRound(open.round.id, clubId: clubId) } }
            }
            .screenConfirmation(openVoting.question, isPresented: $confirmOpen) {
                Button("Open voting") { if let open { advance(open.round) } }
            } message: {
                Text(openVoting.detail)
            }
            .screenConfirmation("Close voting and pick the winner?", isPresented: $confirmClose) {
                Button("Close voting") { if let open { advance(open.round) } }
            } message: {
                Text("\(votedLine) Nobody can vote after this, and the winner becomes one of the club's books.")
            }
            .screenConfirmation(BookVote.backQuestion, isPresented: $confirmBack) {
                Button("Go back") { if let open { act { try await api.reopenNominations(open.round.id) } } }
            } message: {
                Text(BookVote.backDetail(voted: open?.voted ?? 0))
            }
            .asksFirst("Remove \(removing?.book.title ?? "this book")?", about: $removing, confirm: "Remove", message: removing.map(whoseNomination)) { n in
                act { try await api.withdrawNomination(n.id) }
            }
            .errorAlert($error)
    }

    private var page: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Nominate, rank, and let the count decide.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                    if let last, let club, winnerLeads {
                        NewWinner(api: api, detail: last, club: club, progress: progress, me: me) { await load() }.boxed()
                    }
                    if let open {
                        openRound(open).id(open.round.id)
                        PushAskCard(place: .vote)
                        if open.round.status == "nominating" { choose(for: open) }
                    } else if loaded {
                        noRound
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    if let last, !winnerLeads { LastRound(detail: last, club: club) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .readableColumn(WideLayout.underTitleWidth)
            }
            // The other view of your vote starts from its top.
            .onChange(of: turns) {
                if let open { Motion.run { proxy.scrollTo(open.round.id, anchor: .top) } }
            }
        }
        .showsStartQuestion()
        .onChange(of: open?.round.status) {
            looking = nil
            changing = false
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Pick the next book")
        .usageScreen("Club vote")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $nominating) {
            if let open {
                BookSearchSheet(
                    api: api, purpose: .nominate(roundId: open.round.id),
                    wished: .init(books: wanted, club: club, lists: brought.count)
                ) { await load() }
            }
        }
        .sheet(isPresented: $startingRound) {
            StartRoundSheet(api: api, clubId: clubId, books: startWith) {
                picked = nil
                await load()
            }
        }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
    }

    private var openVoting: (question: String, detail: String) { BookVote.openVoting(voters, open?.nominations ?? [], me: me) }
    private var votedLine: String { BookVote.votedLine(open?.voted ?? 0, of: voters.count) }

    // MARK: No round open

    /// The picked books that are still wanted, in the order shown.
    private var startWith: [UUID] { wanted.map(\.bookId).filter { picked?.contains($0) == true } }

    /// What the club wants to read, from the wishlists. An admin picks books and starts the round
    /// with them; everyone else sees what could be up next.
    private var noRound: some View {
        SectionCard(
            title: isAdmin ? "Start a round" : "No round open",
            subtitle: isAdmin
                ? (wanted.isEmpty ? "Members suggest books, then you open voting." : "Pick what to vote on, from your wishlists. Everyone can add more before voting opens.")
                : (wanted.isEmpty ? "An admin can start the next round." : "An admin starts the next one. This is what the club wants to read so far.")
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(wanted) { book in
                    HStack(spacing: 4) {
                        if isAdmin { pick(book) }
                        WishedBookRow(book: book, club: club, lists: brought.count)
                    }
                    RowDivider()
                }
                if isAdmin {
                    Button(startWith.isEmpty ? "Start a round" : "Start with \(startWith.count) \(startWith.count == 1 ? "book" : "books")") { startingRound = true }
                        .buttonStyle(.pill)
                }
                VStack(alignment: .leading, spacing: 0) {
                    wishlistsLink
                    if isAdmin { cardLink("Choose a book without a vote", to: .books(clubId)) }
                }
            }
        }
    }

    /// Lists from people who left don't count.
    private var brought: [ClubWishlistShare] {
        let members = Set(club?.members.map(\.userId) ?? [])
        return lists.filter { members.contains($0.userId) }
    }

    private var wishlistsLink: some View {
        cardLink(brought.contains { $0.userId == me } ? "See everyone's wishlists" : "Bring your wishlist, and its books show here", to: .wishlists(clubId))
    }

    private func cardLink(_ title: String, to route: ClubRoute) -> some View {
        NavigationLink(value: route) {
            Text(title)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.accent)
    }

    // MARK: While nominations are open

    /// Your own nominations. The club's, put in from the wishlists, are nobody's.
    private func myNominations(_ d: RoundDetail) -> Int {
        d.nominations.filter { $0.nominatedBy == me && $0.fromOverlap != true }.count
    }

    /// The wishlists' books stay to choose from until voting opens.
    private func choose(for d: RoundDetail) -> some View {
        let canNominate = myNominations(d) < d.round.nominationsPerMember
        return SectionCard(title: canNominate && !wanted.isEmpty ? "Choose from your wishlists" : "On your wishlists") {
            VStack(alignment: .leading, spacing: 14) {
                if wanted.isEmpty {
                    Text(brought.isEmpty ? "When members bring a list, its books show here." : "Every book on them is already here or a club book.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                ForEach(wanted) { book in
                    HStack(spacing: 12) {
                        WishedBookRow(book: book, club: club, lists: brought.count)
                        if canNominate {
                            Button("Nominate") { act { try await api.nominateWished(roundId: d.round.id, book: book) } }
                                .buttonStyle(.smallPill)
                                .accessibilityLabel("Nominate \(book.title)")
                        }
                    }
                    RowDivider()
                }
                wishlistsLink
            }
        }
    }

    private func pick(_ book: WishlistOverlap) -> some View {
        let on = picked?.contains(book.bookId) == true
        return Button {
            if on { picked?.remove(book.bookId) } else { picked = (picked ?? []).union([book.bookId]) }
        } label: {
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(on ? AnyShapeStyle(PageAccentStyle()) : AnyShapeStyle(Theme.inkFaint))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, -11)
        .accessibilityLabel("Vote on \(book.title)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The step the round is at, or the one before it, tapped to look back at.
    @ViewBuilder private func openRound(_ d: RoundDetail) -> some View {
        let steps = AnyView(VoteSteps(status: d.round.status, looking: $looking))
        if looking == nil {
            SectionCard(title: d.round.title, subtitle: whatToDo(d), above: steps) {
                if let showing, showing.shares(on: .vote) { ClubShareButton(busy: sharing) { share(showing) } }
            } content: {
                VStack(alignment: .leading, spacing: 16) {
                    if d.round.status == "nominating" { nominations(d) } else { ballot(d) }
                    if isAdmin {
                        RowDivider()
                        admin(d)
                    }
                }
            }
        } else {
            NominatedBefore(detail: d, steps: steps)
        }
    }

    /// What to do now. Once your vote is in, it says so itself.
    private func whatToDo(_ d: RoundDetail) -> String? {
        if d.round.status == "nominating" { return BookVote.nominatingHelp(perMember: d.round.nominationsPerMember, voters, me: me) }
        return voteIsIn ? nil : BookVote.votingHelp(ranked: ranking.count, left: d.nominations.count - ranking.count, changing: !d.sentOrder.isEmpty)
    }

    @ViewBuilder private func nominations(_ d: RoundDetail) -> some View {
        let mine = myNominations(d)
        if d.nominations.isEmpty {
            EmptyNote("No nominations yet", detail: "Be the first to suggest something.")
        }
        ForEach(d.nominations) { n in
            HStack(spacing: 12) {
                NominationLabel(nomination: n)
                if n.nominatedBy == me && n.fromOverlap != true {
                    Button("Withdraw") { act { try await api.withdrawNomination(n.id) } }
                        .buttonStyle(.smallPill)
                } else if isAdmin {
                    Button("Remove") { removing = n }
                        .buttonStyle(.smallPill)
                        .accessibilityLabel("Remove \(n.book.title)")
                }
            }
            if n.id != d.nominations.last?.id { RowDivider() }
        }
        VoteTurns(members: club?.members ?? [], nominations: d.nominations, me: me)
        HStack {
            if mine < d.round.nominationsPerMember {
                Button("Nominate a book") { nominating = true }.buttonStyle(.smallPill(selected: true))
            } else {
                Text("You've used your nominations. Withdraw one to choose another.").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            Spacer()
            Text("\(mine) of \(d.round.nominationsPerMember) used").font(.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    /// Every one asks first: it sits where the last step's button was.
    private func admin(_ d: RoundDetail) -> some View {
        d.round.status == "nominating"
            ? RoundAdminRow(next: "Open voting", ready: BookVote.nominators(voters, d.nominations).waiting.isEmpty, busy: advancing,
                            onNext: { confirmOpen = true }, onCancel: { confirmCancel = true })
            : RoundAdminRow(next: "Close voting", ready: d.voted >= voters.count, busy: advancing,
                            onNext: { confirmClose = true }, onBack: { confirmBack = true }, onCancel: { confirmCancel = true })
    }

    // MARK: Your vote

    /// Your vote was sent and stands. One that's being changed, or was and isn't saved, is the ballot.
    private var voteIsIn: Bool { open?.sentOrder.isEmpty == false && !changing && !unsent }

    private func ballot(_ d: RoundDetail) -> some View {
        BallotView(
            detail: d, ranking: ranking, unsent: unsent, isIn: voteIsIn, members: voters.count, isAdmin: isAdmin, saving: saving,
            onRank: { rank($0, d) },
            onCast: { cast(d) },
            onChange: {
                Motion.run { changing = true }
                turns += 1
            },
            onKeep: {
                kept.keep(nil, round: d.round.id, reader: me)
                Motion.run {
                    changing = false
                    showBallot(d)
                }
                turns += 1
            }
        )
    }

    private func cast(_ d: RoundDetail) {
        guard !saving else { return }
        saving = true
        let order = ranking
        Task {
            await perform($error) {
                try await api.castBallot(roundId: d.round.id, ranking: order)
                kept.keep(nil, round: d.round.id, reader: me)
                changing = false
            }
            await load()
            saving = false
            guard voteIsIn else { return }
            turns += 1
            Haptics.success()
            UIAccessibility.post(notification: .announcement, argument: BookVote.voteIn)
        }
    }

    private func share(_ showing: ClubShowing) {
        guard let club, !sharing else { return }
        sharing = true
        Task {
            await perform($error) { picture = try await api.shareClub(clubId, name: club.name, showing: showing) }
            sharing = false
        }
    }

    /// A new order, kept on this device until it's sent.
    private func rank(_ order: [UUID], _ d: RoundDetail) {
        kept.keep(order, round: d.round.id, reader: me)
        Motion.run { showBallot(d) }
    }

    /// The order kept here, or the one sent. A first ballot starts empty.
    private func showBallot(_ d: RoundDetail) {
        let sent = d.sentOrder
        ranking = BookVote.ballotOrder(kept: kept.order(round: d.round.id, reader: me), sent: sent, books: d.nominations.map(\.id))
        unsent = ranking != sent
        // Back to what was sent: nothing left to keep.
        if !unsent { kept.keep(nil, round: d.round.id, reader: me) }
    }

    private func load() async {
        me = try? await api.currentUserId()
        async let clubTask = api.club(clubId)
        async let showingTask = api.clubShowing(clubId)
        do {
            let rounds = try await api.rounds(clubId: clubId)
            // Both are swapped in once they're here: clearing them first flashed "No round open"
            // after every vote.
            let running = rounds.first { $0.status != "closed" }
            async let currentTask = api.roundDetail(running)
            async let previousTask = api.roundDetail(rounds.first { $0.status == "closed" })
            // Until voting opens there are books to choose, loaded beside the last result.
            if running?.status != "voting" { await loadWishlists() }
            let (current, previous) = try await (currentTask, previousTask)
            let newClub = (try? await clubTask) ?? club
            var newProgress: [MemberProgress] = []
            if let newClub, let reading = newClub.current, current == nil, isNews(previous, in: newClub) {
                newProgress = (try? await api.membersProgress(bookId: reading.bookId, userIds: newClub.members.map(\.userId))) ?? []
            }
            let show = {
                (club, progress) = (newClub, newProgress)
                open = current
                last = previous
                if let current, current.round.status == "voting" { showBallot(current) }
            }
            // The page opens as it is; what changes on it after that moves there.
            if loaded { Motion.run(show) } else { show() }
        } catch {
            club = (try? await clubTask) ?? club
            if !loaded { self.error = "Couldn't load the vote. Pull to try again." }
        }
        showing = await showingTask
        loaded = true
    }

    private func loadWishlists() async {
        async let sharesTask = api.clubWishlists(clubId: clubId)
        wanted = (try? await api.voteBooks(clubId: clubId)) ?? wanted
        lists = (try? await sharesTask) ?? lists
        if picked == nil { picked = Set(wanted.filter { $0.wantedCount > 1 }.map(\.bookId)) }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }

    /// Opens voting, or closes it, from the step the page shows.
    private func advance(_ round: BookRound) {
        guard !advancing else { return }
        advancing = true
        Task {
            await perform($error) { try await api.advanceRound(round.id, from: round.status) }
            await load()
            advancing = false
        }
    }

    private func whoseNomination(_ n: Nomination) -> String {
        n.fromOverlap == true ? "It's here from the club's wishlists." : "\(n.nominator?.displayName ?? "Another member") nominated it."
    }
}

/// A suggested book: tap it to read about it before you vote.
private struct NominationLabel: View {
    let nomination: Nomination

    var body: some View {
        HStack(spacing: 12) {
            BookCoverLink(bookId: nomination.bookId, book: nomination.book, width: 40)
            VStack(alignment: .leading, spacing: 2) {
                BookPageLink(bookId: nomination.bookId) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nomination.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Text(nomination.book.authors.joined(separator: ", "))
                            .font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if nomination.fromOverlap == true {
                    // Nobody's own nomination: the lists it's on put it here.
                    Text(nomination.pitch ?? "From the wishlists")
                        .font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                } else {
                    PersonLink(username: nomination.nominator?.username, reachBelow: 16) {
                        Text("Nominated by \(nomination.nominator?.displayName ?? "a member")")
                            .font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading)
                            .padding(.top, 8)
                            .padding(.bottom, 4)
                    }
                }
                if nomination.fromOverlap != true, let pitch = nomination.pitch, !pitch.isEmpty {
                    Text("“\(pitch)”").font(.caption).italic().foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// The Nominate step once nominations are over: the books, who suggested them and why.
private struct NominatedBefore: View {
    let detail: RoundDetail
    let steps: AnyView

    var body: some View {
        SectionCard(title: detail.round.title, subtitle: BookVote.onTheBallot(detail.round.status, books: detail.nominations.count), above: steps) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(detail.nominations) { n in
                    NominationLabel(nomination: n)
                    if n.id != detail.nominations.last?.id { RowDivider() }
                }
            }
        }
    }
}

/// The Vote step once there's a winner: your own order, which only you see.
private struct VotedBefore: View {
    let detail: RoundDetail
    let steps: AnyView
    @Namespace private var covers

    var body: some View {
        let byId = Dictionary(detail.nominations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let order = detail.sentOrder.compactMap { byId[$0] }
        SectionCard(title: detail.round.title, subtitle: BookVote.howYouVoted(order.first?.book.title), above: steps) {
            if !order.isEmpty { VotePodium(order: order, covers: covers) }
        }
    }
}

/// The round that ended last, while it's news: the last of the three steps, with what the club
/// does next (VoteWinner), and the other two to look back at.
private struct NewWinner: View {
    let api: AuroraAPI
    let detail: RoundDetail
    let club: AuroraAPI.ClubDetail
    let progress: [MemberProgress]
    let me: UUID?
    let onChange: () async -> Void
    @State private var looking: Int?

    var body: some View {
        let steps = AnyView(VoteSteps(status: "closed", looking: $looking))
        if let chosen = detail.nominations.first(where: { $0.bookId == detail.round.winnerBookId }) {
            if looking == 0 {
                NominatedBefore(detail: detail, steps: steps)
            } else if looking == 1 {
                VotedBefore(detail: detail, steps: steps)
            } else {
                VoteWinner(api: api, detail: detail, chosen: chosen, club: club, progress: progress, me: me, steps: steps, onChange: onChange)
            }
        }
    }
}

/// The round that ended last: what won, how, and where it went.
private struct LastRound: View {
    let detail: RoundDetail
    let club: AuroraAPI.ClubDetail?

    var body: some View {
        let round = detail.round
        let ballots = detail.results.first?.ballots ?? 0
        if let chosen = detail.nominations.first(where: { $0.bookId == round.winnerBookId }) {
            SectionCard(
                title: "Last round: \(round.title)",
                subtitle: BookVote.winnerLine(ballots: ballots, nominations: detail.nominations.count, place: club?.books.first { $0.bookId == chosen.bookId }?.status)
            ) {
                if ballots > 0 {
                    RoundResults(detail: detail)
                } else {
                    HStack(spacing: 12) {
                        BookCoverLink(bookId: chosen.bookId, book: chosen.book, width: 40)
                        BookPageLink(bookId: chosen.bookId) {
                            Text(chosen.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                .lineLimit(2).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        } else {
            SectionCard(title: "Last round: \(round.title)") {
                Text("No votes were cast.").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
    }
}

/// How the count went. `named` when the winner is already over it, so its row needn't say so.
struct RoundResults: View {
    let detail: RoundDetail
    var named = false

    var body: some View {
        let byId = Dictionary(detail.nominations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // As the database orders them, which also settles a tie.
        let results = detail.results
        let top = max(1, results.map(\.points).max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(results.enumerated()), id: \.element.nominationId) { i, r in
                if let n = byId[r.nominationId] {
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkFaint).frame(width: 18)
                        BookPageLink(bookId: n.bookId, fromCover: true) {
                            HStack(spacing: 10) {
                                BookCoverView(title: n.book.title, author: n.book.authors.first, url: n.book.coverURL, width: 30)
                                // The title has the row's whole width and two lines. The badge and
                                // the points used to share its line, which cut a long title to a
                                // few letters on a narrow screen.
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(n.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    AuroraProgressBar(fraction: r.points / top, height: 5)
                                    HStack(spacing: 6) {
                                        if i == 0, !named { TagBadge(text: "Winner", accent: true) }
                                        Text(BookVote.pointsLine(Int(r.points), firsts: r.firstPlace))
                                            .font(.caption2.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .bookMenu(bookId: n.bookId, title: n.book.title, author: n.book.authors.first, coverURL: n.book.coverURL)
                    }
                }
            }
            if let tie = BookVote.tieLine(results.map {
                .init(title: byId[$0.nominationId]?.book.title ?? "", points: Int($0.points), lowest: $0.lowestPlace, firsts: $0.firstPlace)
            }) {
                Text(tie).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            if let first = results.first {
                Text("\(first.ballots) \(first.ballots == 1 ? "ballot" : "ballots"). Ranked choice: with N books, a 1st place is worth N points, 2nd N−1, and so on.")
                    .font(.caption2).foregroundStyle(Theme.inkFaint)
            }
        }
    }
}

private struct StartRoundSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    /// From the wishlists, to start the round with.
    let books: [UUID]
    var onStarted: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var perMember = 2
    @State private var saving = false
    @State private var error: FormError?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField("Round name (optional)", text: $title)
                    Stepper("\(perMember) \(perMember == 1 ? "nomination" : "nominations") each", value: $perMember, in: 1 ... 10)
                    FormErrorSection(error)
                }
                .themedRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle("Start a round")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Start") {
                        saving = true
                        Task {
                            do {
                                try await api.startRound(clubId: clubId, title: String(title.trimmingCharacters(in: .whitespaces).prefix(120)), perMember: perMember, books: books)
                                await onStarted()
                                dismiss()
                            } catch {
                                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't start the round.")
                            }
                            saving = false
                        }
                    }
                    .disabled(saving)
                }
            }
        }
        .sheetClose("Cancel")
    }
}

// MARK: - Polls

/// A poll with tappable options and live counts. Tapping your choice again takes the vote back.
struct PollCard: View {
    let poll: Poll
    let me: UUID?
    let canManage: Bool
    var onVote: (UUID, Bool) -> Void
    var onClose: (() -> Void)?
    var onDelete: (() -> Void)?
    @State private var deleting = false

    /// What the ⋯ offers whoever may manage the poll; holding the poll opens the same menu.
    @ViewBuilder private var menuItems: some View {
        if poll.isOpen, let onClose { Button("Close poll", systemImage: "lock", action: onClose) }
        if onDelete != nil { Button("Delete poll", systemImage: "trash", role: .destructive) { deleting = true } }
    }

    var body: some View {
        card.heldMenu(when: canManage) { menuItems }
    }

    private var card: some View {
        let total = max(1, poll.votes.count)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(poll.question).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 0) {
                        if let creator = poll.creator {
                            PersonLink(username: creator.username, reach: 21, reachBelow: 10) { Text(creator.displayName).lineLimit(1) }
                            Text(" · ")
                        }
                        Text([poll.allowMultiple ? "Pick any" : "Pick one", poll.isOpen ? nil : "Closed"].compactMap { $0 }.joined(separator: " · "))
                    }
                    .font(.caption2).foregroundStyle(Theme.inkFaint)
                }
                Spacer()
                if canManage {
                    Menu {
                        menuItems
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Theme.inkFaint).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Poll options")
                    // A 44 pt tap area that takes up the room of the 28 x 22 pt mark it is drawn as.
                    .padding(.horizontal, -8)
                    .padding(.vertical, -11)
                    .asksFirst("Delete this poll?", isPresented: $deleting, confirm: "Delete poll", message: "Its votes go with it.") { onDelete?() }
                }
            }
            ForEach(poll.sortedOptions) { option in
                let count = poll.votes(for: option.id)
                let mine = poll.voted(option.id, by: me)
                Button { onVote(option.id, !mine) } label: {
                    ZStack(alignment: .leading) {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(mine ? Theme.accentSoft : Theme.surfaceSunken)
                                .frame(width: max(0, geo.size.width * Double(count) / Double(total)))
                        }
                        HStack {
                            Image(systemName: mine ? (poll.allowMultiple ? "checkmark.square.fill" : "largecircle.fill.circle") : (poll.allowMultiple ? "square" : "circle"))
                                .foregroundStyle(mine ? Theme.accent : Theme.inkFaint)
                            Text(option.label).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            Spacer()
                            Text("\(count)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!poll.isOpen)
            }
            Text("\(poll.voterCount) \(poll.voterCount == 1 ? "person" : "people") voted").font(.caption2).foregroundStyle(Theme.inkFaint)
        }
    }
}

/// All of a club's polls, and starting a new one.
struct PollsView: View {
    let api: AuroraAPI
    let clubId: UUID
    @State private var polls: [Poll] = []
    @State private var club: AuroraAPI.ClubDetail?
    @State private var me: UUID?
    @State private var loaded = false
    @State private var creating = false
    @State private var error: String?
    /// The polls as last loaded, to go back to when a vote doesn't save.
    @State private var saved: [Poll] = []
    /// Votes tapped so far, and how many of them are still saving. See `load`.
    @State private var voteTaps = 0
    @State private var votesSaving = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button("Start a poll") { creating = true }.buttonStyle(.pill)
                if polls.isEmpty && loaded {
                    EmptyNote("No polls yet", detail: "Ask the club anything: when to meet, snacks, the next genre.").glassPanel()
                }
                ForEach(polls) { poll in
                    PollCard(
                        poll: poll,
                        me: me,
                        canManage: poll.createdBy == me || club?.myRole.isAdmin == true,
                        onVote: { option, on in vote(poll, option: option, on: on) },
                        onClose: { act { try await api.closePoll(poll.id) } },
                        onDelete: { act { try await api.deletePoll(poll.id) } }
                    )
                    .glassPanel()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(WideLayout.underTitleWidth)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Polls")
        .usageScreen("Club polls")
        .floatingNavigationBar()
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) { NewPollSheet(api: api, clubId: clubId) { await load() } }
        .errorAlert($error)
    }

    private func load() async {
        let taps = voteTaps
        me = try? await api.currentUserId()
        async let clubTask = api.club(clubId)
        do {
            let fresh = try await api.polls(clubId: clubId, limit: 30)
            // A vote tapped since would blink off and back on. It reloads once it has saved.
            if taps == voteTaps && votesSaving == 0 { polls = fresh; saved = fresh }
        } catch {
            if !loaded { self.error = "Couldn't load polls. Pull to try again." }
        }
        club = (try? await clubTask) ?? club
        loaded = true
    }

    /// A vote shows at once, like a reaction, and goes back if it didn't save. The reload can't
    /// be left to do that: offline, it fails too.
    private func vote(_ poll: Poll, option: UUID, on: Bool) {
        if let me, let i = polls.firstIndex(where: { $0.id == poll.id }) {
            var votes = polls[i].votes
            if on {
                if !poll.allowMultiple { votes.removeAll { $0.userId == me } }
                votes.append(Poll.Vote(optionId: option, userId: me))
            } else {
                votes.removeAll { $0.userId == me && $0.optionId == option }
            }
            Haptics.tap()
            Motion.run { polls[i].votes = votes }
        }
        voteTaps += 1
        votesSaving += 1
        Task {
            var failure: String?
            await perform(Binding { failure } set: { failure = $0 }) { try await api.vote(optionId: option, on: on) }
            votesSaving -= 1
            if let failure {
                error = failure
                if votesSaving == 0 { Motion.run { polls = saved } }
            }
            await load()
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// The new poll form: from the Polls page, or straight from the club's ••• menu.
struct NewPollSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    var onCreated: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var options = ["", "", ""]
    @State private var allowMultiple = false
    @State private var saving = false
    @State private var error: FormError?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { TextField("Question", text: $question, axis: .vertical) }
                    Section("Options") {
                        ForEach(options.indices, id: \.self) { i in
                            TextField("Option \(i + 1)", text: $options[i])
                        }
                        if options.count < 10 {
                            AccentButton("Add option") { options.append("") }
                        }
                    }
                    Section { Toggle("Allow picking more than one", isOn: $allowMultiple) }
                    FormErrorSection(error)
                }
                .themedRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle("New poll")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Create") {
                        saving = true
                        Task {
                            do {
                                try await api.createPoll(clubId: clubId, question: question.trimmingCharacters(in: .whitespacesAndNewlines), options: options, allowMultiple: allowMultiple)
                                await onCreated()
                                dismiss()
                            } catch {
                                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't create the poll.")
                            }
                            saving = false
                        }
                    }
                    .disabled(saving || question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(question) || options.contains { TypedText.changed($0) })
    }
}

// MARK: - Reports (club admins)

/// Reports about this club's messages, comments and meetings, for its admins.
struct ClubReportsView: View {
    let api: AuroraAPI
    let clubId: UUID
    @State private var found = ClubReports()
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Reports about messages, comments and meetings in this club. Hiding a message or comment keeps it from everyone but admins.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                if found.reports.isEmpty && loaded {
                    EmptyNote("Nothing reported", detail: "When a member reports something here, it shows up for admins.").glassPanel()
                }
                ForEach(found.reports) { r in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            TagBadge(text: ReportReason(rawValue: r.reason)?.label ?? r.reason, accent: r.status == "open")
                            Spacer()
                            Text(r.status == "open" ? "Open" : r.status == "actioned" ? "Handled" : "Dismissed")
                                .font(.caption).foregroundStyle(Theme.inkFaint)
                        }
                        Text("\(r.reporter?.displayName ?? "Someone") reported a \(r.subjectType) · \(Timestamp.short(r.createdAt))")
                            .font(.caption).foregroundStyle(Theme.inkMuted)
                        if let details = r.details, !details.isEmpty {
                            Text("“\(details)”").font(.footnote).italic().foregroundStyle(Theme.inkMuted)
                        }
                        if r.subjectType == "comment" {
                            if let c = found.comments[r.subjectId] {
                                words(c.body, by: c.authorName, note: c.hiddenAt != nil ? "hidden" : nil)
                            } else {
                                Text("The comment is past where you've read, or was deleted.").font(.caption).foregroundStyle(Theme.inkFaint)
                            }
                        }
                        // As it was when it was reported, even if its writer took it back since.
                        if let m = found.messages[r.id] {
                            words(m.body, by: m.authorName, note: m.gone ? "deleted since" : m.hidden ? "hidden" : nil)
                        }
                        // What was reported, where it was said (as on the website).
                        if r.subjectType == "comment", let clubBookId = found.comments[r.subjectId]?.clubBookId {
                            NavigationLink(value: ClubRoute.discussion(clubId: clubId, clubBookId: clubBookId)) { Text("Open discussion") }
                                .buttonStyle(.smallPill)
                        } else if r.subjectType == "meeting" {
                            NavigationLink(value: ClubRoute.meeting(clubId: clubId, meetingId: r.subjectId)) { Text("Open meeting") }
                                .buttonStyle(.smallPill)
                        }
                        if r.status == "open" {
                            HStack(spacing: 8) {
                                if r.subjectType == "comment", let c = found.comments[r.subjectId], c.hiddenAt == nil {
                                    Button("Hide comment") { act { try await api.resolveReport(r.id, clubId: clubId, status: "actioned", hideComment: c.id) } }
                                        .buttonStyle(.smallPill(selected: true))
                                } else if let m = found.messages[r.id], !m.hidden, !m.gone {
                                    Button("Hide message") { act { try await api.resolveReport(r.id, clubId: clubId, status: "actioned", hideMessage: m.messageId) } }
                                        .buttonStyle(.smallPill(selected: true))
                                } else {
                                    Button("Mark handled") { act { try await api.resolveReport(r.id, clubId: clubId, status: "actioned") } }
                                        .buttonStyle(.smallPill(selected: true))
                                }
                                Button("Dismiss") { act { try await api.resolveReport(r.id, clubId: clubId, status: "dismissed") } }
                                    .buttonStyle(.smallPill)
                            }
                        }
                    }
                    .glassPanel(padding: 16)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(WideLayout.underTitleWidth)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Reports")
        .floatingNavigationBar()
        .task { await load() }
        .refreshable { await load() }
        .errorAlert($error)
    }

    /// What was reported, in its writer's words.
    private func words(_ body: String, by author: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(author + (note.map { " · \($0)" } ?? "")).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(body).font(.footnote).foregroundStyle(Theme.ink)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceSunken))
    }

    private func load() async {
        do {
            found = try await api.clubReports(clubId: clubId)
        } catch {
            if !loaded { self.error = "Couldn't load reports." }
        }
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}
