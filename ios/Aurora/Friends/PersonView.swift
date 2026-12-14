import SwiftUI

/// Someone's profile: bio, shared clubs, friend actions, their goal and what they're
/// reading (when their privacy settings allow), plus block and report.
struct PersonView: View {
    let api: AuroraAPI
    let username: String
    /// Debug layout harness only: show this page instead of loading one.
    var preview: PersonPage? = nil
    /// Off in the account sheet, whose gear menu has Settings (profile included).
    var showsEditButton = true
    @Environment(\.dismiss) private var dismiss
    @State private var page: PersonPage?
    @State private var loaded = false
    @State private var error: String?
    @State private var reporting = false
    @State private var confirmBlock = false
    @State private var editingProfile = false
    /// Settings opened from "Change who can see it": start at Privacy.
    @State private var settingsAtPrivacy = false
    /// Follows a username change made in Settings, so the page still loads.
    @State private var currentUsername: String?
    @State private var selectedShelf: UUID?
    @State private var sort: BookcaseSort = .recent
    @State private var layout: BookcaseLayout = .covers
    /// Only books or only comics (nil = both).
    @State private var kind: BookcaseKind?
    /// Trophy case; empty when their privacy settings hide their reading.
    @State private var achievements: [AchievementBoardEntry] = []
    @State private var challenging = false

    var body: some View {
        screenBody
            .usageScreen("Profile")
    }

    @ViewBuilder private var screenBody: some View {
        ScrollView {
            if let page {
                content(page)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
            } else if loaded {
                ContentUnavailableView("Profile not found", systemImage: "person.slash", description: Text("They may have changed their username."))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The group is always there and fills in once the page loads: a group added
            // after the push never showed up inside the account sheet on iPad-size screens.
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let page { actions(page) }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        // Settings saved a change to your profile: show it now, not when Settings closes.
        .onReceive(NotificationCenter.default.publisher(for: .auroraProfileChanged)) { _ in
            guard page?.isMe == true, preview == nil else { return }
            Task {
                if let mine = try? await api.myProfile() { currentUsername = mine.username }
                await load()
            }
        }
        .sheet(isPresented: $editingProfile, onDismiss: {
            Task {
                if let mine = try? await api.myProfile() { currentUsername = mine.username }
                await load()
            }
        }) {
            SettingsView(api: api, startsAtPrivacy: settingsAtPrivacy)
        }
        .sheet(isPresented: $challenging) {
            if let page { ChallengeSheet(api: api, friends: [page.person.summary], preselected: page.person.id) }
        }
        .sheet(isPresented: $reporting) {
            if let page { ReportSheet(api: api, subject: .user, subjectId: page.person.id, title: "Report \(page.person.displayName)") }
        }
        .confirmationDialog("Block \(page?.person.displayName ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { block() }
        } message: {
            Text("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        }
        .errorAlert($error)
    }

    /// Bookcase sort/layout, share (your own) or report/block (someone else's).
    @ViewBuilder
    private func actions(_ page: PersonPage) -> some View {
        if page.canSeeShelf, !page.shelf.isEmpty {
            BookcaseOptionsMenu(sort: $sort, layout: $layout,
                                kind: Bookcase.offersKindFilter(page.shelf, kind: kind) ? $kind : nil)
        }
        if page.isMe {
            if showsEditButton {
                Button { settingsAtPrivacy = false; editingProfile = true } label: {
                    Image(systemName: "pencil").foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Edit profile")
            }
            ShareLink(item: AppConfig.webURL.appending(path: "people/\(page.person.username)")) {
                Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.ink)
            }
            .accessibilityLabel("Share my profile")
        } else {
            Menu {
                Button("Report", systemImage: "flag") { reporting = true }
                Button("Block", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
            }
            .accessibilityLabel("More")
        }
    }

    private func content(_ page: PersonPage) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 16) {
                AvatarImage(url: page.person.avatarUrl, name: page.person.displayName)
                    .frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.person.displayName).font(Theme.display(30)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                    Text("@\(page.person.username)").font(.subheadline).foregroundStyle(Theme.inkFaint)
                }
            }
            if let bio = page.person.bio, !bio.isEmpty {
                Text(bio).foregroundStyle(Theme.inkMuted)
            }
            if !page.person.favoriteGenres.isEmpty {
                Text("Loves \(page.person.favoriteGenres.joined(separator: " · "))").font(.footnote).foregroundStyle(Theme.inkFaint)
            }
            if !page.sharedClubs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(page.sharedClubs) { club in
                            NavigationLink(value: ClubRoute.club(club.id)) { Chip(text: club.name) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            if !page.isMe { friendActions(page) }

            if page.summary != nil || page.goal != nil { readingPanel(page) }
            if !achievements.isEmpty {
                TrophyCaseView(
                    api: api,
                    entries: achievements,
                    isMe: page.isMe,
                    firstName: page.person.displayName.split(separator: " ").first.map(String.init) ?? page.person.displayName
                ) {
                    await loadAchievements(page.person.id)
                }
            }

            bookcase(page)
            // Their saved quotes; the database only sends the ones this viewer may see.
            if preview == nil {
                ProfileQuotesSection(
                    api: api, userId: page.person.id,
                    firstName: page.person.displayName.split(separator: " ").first.map(String.init) ?? page.person.displayName,
                    isMe: page.isMe
                )
            }
        }
    }

    /// Goal ring plus this year, streak, this week and all time. Friends see it when they can
    /// see the library; your own adds a link to the full stats page.
    private func readingPanel(_ page: PersonPage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Reading").font(Theme.display(22)).foregroundStyle(Theme.ink)
                Spacer()
                if page.isMe {
                    NavigationLink {
                        StatsView(api: api)
                    } label: {
                        HStack(spacing: 4) {
                            Text("See all stats")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    }
                }
            }
            if let goal = page.goal {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Theme.surfaceSunken, lineWidth: 6)
                        Circle()
                            .trim(from: 0, to: min(1, Double(goal.finished) / Double(max(1, goal.books))))
                            .stroke(Theme.aurora, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(goal.finished)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    }
                    .frame(width: 52, height: 52)
                    Text("\(goal.finished) of \(goal.books) books toward \(page.isMe ? "your" : "their") \(String(goal.year)) goal")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                }
            }
            if let s = page.summary {
                HStack(alignment: .top) {
                    fact("\(s.booksThisYear)", "read in \(String(Calendar.current.component(.year, from: Date())))")
                    fact("\(s.streak)", "day streak")
                    fact("\(s.daysThisWeek)", "days this week")
                    fact("\(s.booksAllTime)", "all time")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.display(22)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(label).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func bookcase(_ page: PersonPage) -> some View {
        let first = page.person.displayName.split(separator: " ").first.map(String.init) ?? page.person.displayName
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(page.isMe ? "Your bookcase" : "\(first)'s bookcase").font(Theme.display(26)).foregroundStyle(Theme.ink)
                Spacer()
                if page.canSeeShelf, !page.shelf.isEmpty {
                    Text("\(Bookcase.countLabel(page.shelf.count)), \(page.shelf.filter { $0.status == "finished" }.count) read")
                        .font(.footnote).foregroundStyle(Theme.inkFaint)
                }
            }
            if page.isMe {
                // Same note as the website, whose "Change who can see it" opens privacy settings.
                VStack(alignment: .leading, spacing: 4) {
                    Text("This is what people who can see your library see.")
                        .foregroundStyle(Theme.inkMuted)
                    Button("Change who can see it") { settingsAtPrivacy = true; editingProfile = true }
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.accent)
                }
                .font(.footnote)
            }
            if !page.canSeeShelf {
                Text("\(page.person.displayName)'s library isn't shared with you.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            } else if page.shelf.isEmpty {
                Text("Nothing in the library yet.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            } else {
                let shown = Bookcase.filter(page.shelf, kind: kind)
                if !page.collections.isEmpty {
                    ShelfChips(total: shown.count, collections: page.collections, present: Set(shown.map(\.id)), selected: $selectedShelf,
                               allLabel: kind == .comics ? "All comics" : "All books")
                }
                if let kind {
                    HStack(spacing: 10) {
                        Text(Bookcase.countLabel(shown.count, kind: kind)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        Spacer()
                        Button("Show all") { self.kind = nil }.buttonStyle(.smallPill)
                    }
                }
                let chosen = selectedShelf.flatMap { id in page.collections.first { $0.id == id } }
                if let d = chosen?.description, !d.isEmpty {
                    Text(d).font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
                BookcaseSectionsView(sections: sections(page, shelf: chosen), layout: layout, route: { BookRoute(bookId: $0.book.id) }, eager: true)
            }
        }
    }

    private func sections(_ page: PersonPage, shelf chosen: ShelfCollection?) -> [Bookcase.Section<FriendShelfEntry>] {
        let shown = Bookcase.filter(page.shelf, kind: kind)
        guard let chosen else { return Bookcase.sections(shown, sort: sort) }
        let byId = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0) })
        let entries = Bookcase.sort(chosen.entryIds.compactMap { byId[$0] }, by: sort)
        return entries.isEmpty ? [] : [Bookcase.Section(id: chosen.id.uuidString, title: chosen.name, entries: entries)]
    }

    @ViewBuilder
    private func friendActions(_ page: PersonPage) -> some View {
        // Two buttons can be wider than a folded Duo: stack them when they don't fit.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { friendButtons(page) }
            VStack(alignment: .leading, spacing: 10) { friendButtons(page) }
        }
    }

    @ViewBuilder
    private func friendButtons(_ page: PersonPage) -> some View {
        if let f = page.friendship {
            if f.status == "pending" && f.incoming {
                Button("Accept request") { act { try await api.acceptFriend(friendshipId: f.id) } }
                    .buttonStyle(.pill)
            }
            if f.status == "accepted" {
                Button("Challenge to a duel") { challenging = true }
                    .buttonStyle(.pill)
            }
            Button(f.status == "accepted" ? "Unfriend" : f.incoming ? "Decline" : "Cancel request") {
                act { try await api.removeFriendship(f.id) }
            }
            .buttonStyle(.pillSecondary)
        } else if page.acceptsFriendRequests {
            Button("Add friend") { act { try await api.addFriend(page.person.id) } }
                .buttonStyle(.pill)
        }
    }

    private func load() async {
        if let preview {
            try? await Task.sleep(for: .milliseconds(400))
            page = preview
            loaded = true
            return
        }
        page = try? await api.person(username: currentUsername ?? username)
        loaded = true
        if let id = page?.person.id { await loadAchievements(id) }
    }

    private func loadAchievements(_ userId: UUID) async {
        achievements = (try? await api.achievementBoard(userId: userId)) ?? []
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }

    private func block() {
        guard let id = page?.person.id else { return }
        Task {
            await perform($error) { try await api.block(id) }
            // Their profile is now hidden from the reader too.
            if error == nil { dismiss() }
        }
    }
}
