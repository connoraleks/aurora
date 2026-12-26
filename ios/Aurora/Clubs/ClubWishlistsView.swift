import SwiftUI

/// A club's wishlists, matching the website's /clubs/[id]/wishlists: members bring a list (Want
/// to read or one custom shelf). Books on two or more lists come first, where members can
/// nominate one into the open round and admins can put the top few up for a vote. Then the books
/// that suit you from the others' lists, and everything each member wants to read.
struct ClubWishlistsView: View {
    let api: AuroraAPI
    let clubId: UUID
    @Environment(ShelfModel.self) private var shelf
    @State private var club: AuroraAPI.ClubDetail?
    @State private var shares: [ClubWishlistShare] = []
    @State private var overlaps: [WishlistOverlap] = []
    @State private var openRound: BookRound?
    @State private var me: UUID?
    @State private var loaded = false
    /// What bringing a list shows of it, by your own privacy setting (the website words it).
    @State private var privacy: String?
    /// Goes up when you pull to refresh, so the suggestions load again too.
    @State private var refreshes = 0
    @State private var topCount = 5
    @State private var message: String?
    @State private var error: String?

    private var isAdmin: Bool { club?.myRole.isAdmin == true }
    private var mine: ClubWishlistShare? { shares.first { $0.userId == me } }
    /// Shares from people who have left don't count.
    private var sharers: [ClubWishlistShare] {
        shares.filter { s in club?.members.contains { $0.userId == s.userId } == true }
    }
    private var available: Int { overlaps.filter { !$0.inClub && !$0.nominated }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Bring a list, find the books you share, and see what everyone else wants to read.")
                    .font(.subheadline).foregroundStyle(Theme.inkMuted)
                if loaded {
                    // Until you've brought a list, that's the first thing to do here.
                    if mine == nil { myList }
                    overlapCard
                    DiscoverSection(api: api, club: clubId, onClubPage: { privacy = $0.privacy }, onWanted: { Task { await load() } })
                        .id(refreshes)
                    if mine != nil { myList }
                    whoIsIn
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Club wishlists")
        .usageScreen("Club wishlists")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .task {
            await shelf.load()
            await load()
        }
        .refreshable {
            await load()
            refreshes += 1
        }
        .errorAlert($error)
    }

    // MARK: Your list

    private var myList: some View {
        let wantCount = shelf.upNext.count
        let unfinished = Set(shelf.entries.filter { $0.status != "finished" }.map(\.id))
        let currentName = mine.map { m in
            m.collectionId.flatMap { id in shelf.collections.first { $0.id == id }?.name } ?? (m.collectionId == nil ? "Want to read" : "a shelf")
        }
        return SectionCard(title: "Your wishlist") {
            VStack(alignment: .leading, spacing: 12) {
                Text([currentName.map { "You're bringing \($0)." } ?? "Pick a list to bring.", privacy].compactMap { $0 }.joined(separator: " "))
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                HStack(spacing: 10) {
                    Menu {
                        Button("Want to read (\(wantCount))") { bring(nil) }
                        ForEach(shelf.collections) { c in
                            Button("\(c.name) (\(c.entryIds.filter(unfinished.contains).count))") { bring(c.id) }
                        }
                    } label: {
                        Text(mine == nil ? "Bring my wishlist" : "Switch list")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(mine == nil ? Theme.primaryInk : Theme.ink)
                            .background(Capsule().fill(mine == nil ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.surface)))
                            .overlay { if mine != nil { Capsule().stroke(Theme.line) } }
                            .modifier(OnCardWhen(filled: mine != nil))
                    }
                    if mine != nil {
                        Button("Stop bringing it") { act { try await api.stopBringingWishlist(clubId: clubId) } }
                            .buttonStyle(.smallPill)
                    }
                }
            }
        }
    }

    private func bring(_ collectionId: UUID?) {
        act { try await api.bringWishlist(clubId: clubId, collectionId: collectionId) }
    }

    // MARK: Overlap

    private var overlapCard: some View {
        SectionCard(title: "Wanted by more than one of you", subtitle: overlaps.isEmpty ? nil : "\(overlaps.count)") {
            VStack(alignment: .leading, spacing: 14) {
                if isAdmin, available > 0, openRound == nil || openRound?.status == "nominating" {
                    HStack(spacing: 10) {
                        Text(openRound == nil ? "Start a vote with the top" : "Add the top")
                            .font(.footnote).foregroundStyle(Theme.inkMuted)
                        Picker("Books", selection: $topCount) {
                            ForEach([3, 5, 8, 10], id: \.self) { Text("\($0)").tag($0) }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.ink)
                        Spacer(minLength: 0)
                        Button(openRound == nil ? "Start the vote" : "Add") {
                            let n = topCount
                            act {
                                try await api.nominateTopOverlaps(clubId: clubId, count: n)
                                message = "Added to the vote."
                            }
                        }
                        .buttonStyle(.smallPill(selected: true))
                    }
                    if let message { Text(message).font(.footnote).foregroundStyle(Theme.success) }
                    RowDivider()
                }
                if overlaps.isEmpty {
                    Text(sharers.count < 2
                        ? "Once two or more of you bring a list, the books you have in common show up here."
                        : mine != nil
                            ? "No book is on two lists yet. Tap + on one below and it moves up here."
                            : "No book is on two lists yet. Bring yours to see what you share.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(overlaps.enumerated()), id: \.element.id) { index, o in
                    row(o, rank: index + 1)
                    if o.id != overlaps.last?.id { RowDivider() }
                }
                if let openRound {
                    NavigationLink(value: ClubRoute.vote(clubId)) {
                        Text(openRound.status == "voting" ? "Voting is open: rank the books" : "\(openRound.title): see nominations")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    private func row(_ o: WishlistOverlap, rank: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkFaint).frame(width: 18)
            NavigationLink(value: BookRoute(bookId: o.bookId)) {
                HStack(spacing: 12) {
                    BookCoverView(title: o.title, author: o.authors.first, url: o.coverURL, width: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(o.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(o.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        HStack(spacing: 6) {
                            HStack(spacing: -6) {
                                ForEach(o.wantedBy.prefix(5), id: \.self) { id in
                                    MiniAvatar(url: avatar(of: id), name: name(of: id), size: 20)
                                }
                            }
                            whoWants(o)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .zoomsFromCover(of: o.bookId)
            .bookMenu(bookId: o.bookId, title: o.title, author: o.authors.first, coverURL: o.coverURL)
            if o.inClub {
                TagBadge(text: "Club book")
            } else if o.nominated {
                TagBadge(text: "Nominated", accent: true)
            } else if let round = openRound, round.status == "nominating" {
                Button("Nominate") { act { try await api.nominateOverlap(roundId: round.id, overlap: o) } }
                    .buttonStyle(.smallPill)
            }
        }
    }

    /// "3 of 3 · Sam Lee, Priya Shah": first names where that's too long, and only the count where
    /// even those would be cut off (the faces beside it say who).
    private func whoWants(_ o: WishlistOverlap) -> some View {
        let count = "\(o.wantedCount) of \(sharers.count)"
        let names = o.wantedBy.map(name(of:))
        let full = "\(count) · \(names.joined(separator: ", "))"
        let short = names.map { $0.split(separator: " ").first.map(String.init) ?? $0 }.joined(separator: ", ")
        return ViewThatFits(in: .horizontal) {
            Text(full)
            Text("\(count) · \(short)")
            Text(count)
        }
        .font(.caption2).foregroundStyle(Theme.inkFaint).lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(full)
    }

    // MARK: Who's in

    private var whoIsIn: some View {
        SectionCard(title: "Who's in", subtitle: "\(sharers.count) of \(club?.members.count ?? 0)") {
            if sharers.isEmpty {
                Text("Nobody has brought a list yet.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sharers, id: \.userId) { s in
                        PersonLink(username: club?.members.first { $0.userId == s.userId }?.profile?.username, reach: 8) {
                            HStack(spacing: 10) {
                                MiniAvatar(url: avatar(of: s.userId), name: name(of: s.userId), size: 28)
                                Text(name(of: s.userId)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func name(of id: UUID) -> String { club?.name(of: id) ?? "Member" }
    private func avatar(of id: UUID) -> String? { club?.members.first { $0.userId == id }?.profile?.avatarUrl }

    private func load() async {
        me = try? await api.currentUserId()
        do {
            async let clubTask = api.club(clubId)
            async let sharesTask = api.clubWishlists(clubId: clubId)
            async let overlapTask = api.wishlistOverlap(clubId: clubId)
            async let roundsTask = api.rounds(clubId: clubId)
            club = try await clubTask
            shares = (try? await sharesTask) ?? []
            overlaps = (try? await overlapTask) ?? []
            openRound = ((try? await roundsTask) ?? []).first { $0.status != "closed" }
        } catch {
            if !loaded { self.error = "Couldn't load wishlists. Pull to try again." }
        }
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            message = nil
            await perform($error, work)
            await load()
        }
    }
}

/// A small round avatar with an initial behind the photo, sized for lists.
private struct MiniAvatar: View {
    let url: String?
    let name: String
    let size: CGFloat

    @Environment(\.pageSide) private var pageSide

    var body: some View {
        ZStack {
            // Solid underneath, so a stacked avatar hides the one below it.
            Circle().fill(Theme.bg)
            Circle().fill(Theme.accentSoft)
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .font(Theme.displayFixed(size * 0.55))
                .foregroundStyle(Theme.accent)
            if let url, let parsed = URL(string: url) {
                AsyncImage(url: parsed) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        // The disc is the page's color, on a card too, so the initial is the page's.
        .onPage(side: pageSide)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.surfaceRaised, lineWidth: 1.5))
    }
}
