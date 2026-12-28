import SwiftUI

/// What the Clubs half of Social last loaded. SocialView keeps it, so switching to Friends
/// and back shows your clubs at once while they refresh.
@Observable final class ClubsData {
    var clubs: [ClubSummary] = []
    var cards: [UUID: ClubCard] = [:]
    var invites: [MyClubInvite] = []
    var loaded = false
    /// When the last load finished, so coming back to Social reloads unless it just did.
    var lastLoaded: Date?
    /// A load is running; `loadAgain` asks it to go once more when it ends.
    var loading = false
    var loadAgain = false
}

/// Social's Clubs half: your clubs, and ways to start or join one, laid out like a book's
/// page. SocialView owns the navigation stack; this is its first screen while the switch is
/// on Clubs.
struct ClubsView: View {
    let api: AuroraAPI
    let data: ClubsData
    @Binding var section: SocialSection
    @Binding var path: NavigationPath
    @State private var creating = false
    @State private var joining = false
    @State private var inviteCode = ""
    @State private var error: String?
    @State private var answering: UUID?
    @Environment(DeepLinks.self) private var links
    @Environment(NotificationsModel.self) private var notifications: NotificationsModel?
    @Environment(\.scenePhase) private var scenePhase
    /// On screen now (not behind another tab or a pushed page).
    @State private var onScreen = false

    private var clubs: [ClubSummary] {
        get { data.clubs }
        nonmutating set { data.clubs = newValue }
    }
    private var cards: [UUID: ClubCard] {
        get { data.cards }
        nonmutating set { data.cards = newValue }
    }
    private var invites: [MyClubInvite] {
        get { data.invites }
        nonmutating set { data.invites = newValue }
    }
    private var loaded: Bool {
        get { data.loaded }
        nonmutating set { data.loaded = newValue }
    }

    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private var clubButtons: some View {
        Button("Start a club") { creating = true }.buttonStyle(.pill)
        Button("Join with a code") { joining = true }.buttonStyle(.pillSecondary)
    }

    var body: some View {
        ScrollView {
            // Wait for the width, so the page isn't built once narrow and again wide.
            if width > 0 {
                SocialPage(section: $section) { page }
            } else {
                // An empty scroll view has no width to report, so the page would never appear.
                Color.clear.frame(maxWidth: .infinity).frame(height: 1)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .coverBackdrop(heroBooks.first?.coverURL, shelf: heroBooks.dropFirst().compactMap(\.coverURL), yours: true)
        .scrollContentBackground(.hidden)
        .floatingNavigationBar()
        .usageScreen("Clubs")
        .refreshable { await load() }
        // Every time Clubs comes into view, show what's there and load it again unless it
        // loaded moments ago; and when the app comes back to the front.
        .task {
            onScreen = true
            await reloadIfStale()
        }
        .onDisappear { onScreen = false }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && onScreen { Task { await reloadIfStale() } }
        }
        // Back from a club you just left, deleted or renamed: show the list as it is now.
        .onChange(of: path.count) { old, new in if new < old { Task { await load() } } }
        .sheet(isPresented: $creating) {
            NewClubSheet(api: api) { id in
                await load()
                path.append(ClubRoute.club(id))
            }
        }
        .sheet(isPresented: $joining) {
            JoinClubSheet(api: api, initialInput: inviteCode) { route in
                await load()
                for screen in route.withClubBehind { path.append(screen) }
            }
        }
        .errorAlert($error)
        // An invite link opened the app: show that club's invite.
        .onChange(of: links.pending, initial: true) { _, route in
            switch route {
            case .join(let code):
                links.pending = nil
                inviteCode = code
                joining = true
            case .club(let clubRoute):
                // A notification or link to a club screen.
                links.pending = nil
                path = NavigationPath(clubRoute.withClubBehind)
            default:
                break
            }
        }
        .onChange(of: joining) { _, open in if !open { inviteCode = "" } }
        // A club invite just arrived (or was withdrawn): show it without a pull to refresh.
        .onChange(of: notifications?.badges.clubsTotal) { _, _ in Task { await loadInvites() } }
    }

    /// Laid out like a book's page (BookPageLayout), as on the website: the header, invites
    /// and ways to start or join a club on the left once there's room, your clubs beside them.
    @ViewBuilder private var page: some View {
        let layout = BookPageLayout(width: width, largeText: typeSize.isAccessibilitySize)
        switch layout {
        case .single, .twoCards:
            // In one column a reader's own clubs come before the ways to start or join
            // another; with no club yet, starting one is the first thing to do.
            VStack(spacing: 16) {
                sideTop
                if clubs.isEmpty && loaded { startOrJoin }
                clubGrid(columns: layout == .twoCards ? 2 : 1)
                if !clubs.isEmpty { startOrJoin }
            }
        case .sideBySide(let twoCards):
            // Half open like a book, the gutter between the two sides sits on the crease.
            PageColumns {
                VStack(spacing: 16) {
                    sideTop
                    startOrJoin
                }
            } trailing: {
                clubGrid(columns: twoCards ? 2 : 1)
            }
        }
    }

    /// What your clubs are reading: the covers up top and the color behind the page.
    private var heroBooks: [BookSummary] {
        clubs.compactMap { club -> BookSummary? in
            guard let card = cards[club.id], let id = card.bookId, let title = card.bookTitle else { return nil }
            return BookSummary(id: id, title: title, authors: card.bookAuthors ?? [], coverUrl: card.coverUrl)
        }
        .distinctBooks()
    }

    @ViewBuilder private var sideTop: some View {
        hero
        if !invites.isEmpty {
            ClubInvitesCard(invites: invites, answering: answering, respond: respond)
        }
    }

    private var startOrJoin: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Side by side when both labels fit; stacked with large text, so neither truncates.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { clubButtons }
                VStack(alignment: .leading, spacing: 10) { clubButtons }
            }
            Text("Got an invite link? Opening it takes you straight to the club.")
                .font(.caption).foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var hero: some View {
        let next = clubs.compactMap { cards[$0.id]?.meetingStart }.filter { $0 > .now }.min()
        let meta = [
            clubs.isEmpty ? nil : "\(clubs.count) \(clubs.count == 1 ? "club" : "clubs")",
            next.map { "next meeting \(MeetingTime.text($0))" },
        ].compactMap { $0 }.joined(separator: " · ")
        return SocialHero(
            title: "Your clubs",
            meta: meta,
            description: clubs.isEmpty && loaded
                ? "Start one for your friends, or join with an invite someone sent you."
                : "Read together, meet up, and talk it over without spoilers.",
            books: heroBooks
        )
    }

    /// One club takes the whole column: in half of it, its name wrapped beside an empty cell.
    @ViewBuilder private func clubGrid(columns: Int) -> some View {
        if clubs.isEmpty {
            if loaded {
                BookPageCard(title: "You're not in any clubs yet") {
                    // The header already says how to start or join one; this says what lands here.
                    Text("Clubs you start or join show up here, with each one's book and next meeting.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
            }
        } else {
            let count = clubs.count == 1 ? 1 : columns
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: count), spacing: 16) {
                ForEach(clubs) { club in
                    ClubCardView(club: club, card: cards[club.id], path: $path)
                        .hoverEffect(.lift)
                }
            }
        }
    }

    private func loadInvites() async {
        if let list = try? await api.myClubInvites() { invites = list }
    }

    /// Join opens the club; Decline clears the invite, with Undo for a few seconds.
    private func respond(_ invite: MyClubInvite, accept: Bool) {
        answering = invite.id
        Task {
            do {
                try await api.respondToClubInvite(invite.id, accept: accept)
                invites.removeAll { $0.id == invite.id }
                if accept {
                    await load()
                    path.append(ClubRoute.club(invite.clubId))
                } else {
                    ShelfUndo.shared.show(AuroraAPI.declinedNote(invite.clubName)) {
                        try await api.undoDeclineClubInvite(invite.id)
                        await loadInvites()
                        await notifications?.refresh()
                    }
                }
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Something went wrong. Try again."
                await loadInvites()
            }
            await notifications?.refresh()
            answering = nil
        }
    }

    private func reloadIfStale() async {
        if Freshness.needsReload(lastLoaded: data.lastLoaded) { await load() }
    }

    /// Loads everything again. If a load is already running, it runs once more when that one
    /// ends, so a change you just made (accept, join, leave) is never missed.
    ///
    /// In a task of its own: the page's `.task` is canceled when the page goes off screen for
    /// a moment (a link that closes the club page above it), and the load that goes once more
    /// would run inside that canceled task and fail too ("Couldn't load your clubs").
    private func load() async {
        guard !data.loading else {
            data.loadAgain = true
            return
        }
        data.loading = true
        await Task {
            repeat {
                data.loadAgain = false
                await fetch()
            } while data.loadAgain
            data.loading = false
        }.value
    }

    private func fetch() async {
        do {
            async let cards = api.clubCards()
            async let waiting: Void = loadInvites()
            clubs = try await api.myClubs()
            await waiting
            self.cards = await cards
            data.lastLoaded = .now
        } catch {
            if !loaded { self.error = "Couldn't load your clubs. Pull to try again." }
        }
        loaded = true
    }
}

/// Name and describe a new club; the reader becomes its owner.
struct NewClubSheet: View {
    let api: AuroraAPI
    var onCreated: (UUID) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Club name", text: $name).glassField()
                    TextField("What's it about? (optional)", text: $description, axis: .vertical)
                        .lineLimit(3 ... 6)
                        .glassField()
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                    Button(saving ? "Creating…" : "Create club") { create() }
                        .buttonStyle(.pillWide)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name.count > 80 || saving)
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle("Start a club")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(name) || TypedText.changed(description))
    }

    private func create() {
        saving = true
        Task {
            do {
                let id = try await api.createClub(name: name, description: String(description.prefix(1000)))
                dismiss()
                await onCreated(id)
            } catch {
                self.error = "Couldn't create the club. Try again."
            }
            saving = false
        }
    }
}

/// Paste an invite link or type its code; shows the club before joining.
struct JoinClubSheet: View {
    let api: AuroraAPI
    /// A code from an invite link that opened the app.
    var initialInput = ""
    /// The club, or its open vote when the invite showed one.
    var onJoined: (ClubRoute) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var preview: AuroraAPI.InvitePreview?
    /// You're in the club already (an old link, or one tapped twice): open it instead.
    @State private var alreadyMember = false
    @State private var checked = false
    @State private var joining = false
    @State private var error: String?

    private var code: String { InviteCode.extract(from: input) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Paste the invite link, or type the code.").foregroundStyle(Theme.inkMuted)
                    HStack(spacing: 10) {
                        TextField("XXXXX-XXXXX", text: $input)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.title3.monospaced())
                            .glassField()
                        // One tap, no "Allow Paste" prompt: the system button reads the clipboard.
                        PasteButton(payloadType: String.self) { strings in
                            Task { @MainActor in input = strings.first ?? "" }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                        .tint(Theme.accent)
                        .accessibilityLabel("Paste invite")
                    }
                    if let preview {
                        HStack(alignment: .center, spacing: 14) {
                            ClubEmblemView(look: preview.look, clubName: preview.clubName, size: 56)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(alreadyMember ? "You're already in" : "You're invited to join").font(.footnote).foregroundStyle(Theme.inkMuted)
                                Text(preview.clubName).font(Theme.display(26)).foregroundStyle(Theme.ink)
                                if !alreadyMember {
                                    ClubMottoView(look: preview.look)
                                    Text("\(preview.memberCount) \(preview.memberCount == 1 ? "member" : "members")\(preview.role == .admin ? " · you'll join as an admin" : "")")
                                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                        if let showing = preview.showing { ClubShowingCard(clubName: preview.clubName, showing: showing) }
                        if alreadyMember {
                            Button(preview.showing?.openLabel ?? "Open club") { open(preview.clubId) }
                                .buttonStyle(.pillWide)
                        } else {
                            Button(joining ? "Joining…" : preview.showing?.joinLabel ?? "Join club") { join() }
                                .buttonStyle(.pillWide)
                                .disabled(joining)
                        }
                    } else if checked && code.count == 10 {
                        Text("This invite doesn't work. It may have expired, been revoked or used up. Ask whoever sent it for a new link.")
                            .font(.footnote).foregroundStyle(Theme.danger)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle("Join a club")
            .usageScreen("Join a club")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            // The books a shared link shows open here, over the invite.
            .socialDestinations(api: api)
            .task(id: code) { await check() }
            .onAppear { if input.isEmpty { input = initialInput } }
        }
        .sheetClose("Cancel")
    }

    private func open(_ id: UUID) {
        let route = ClubShowing.route(id, preview?.showing)
        dismiss()
        Task { await onJoined(route) }
    }

    private func check() async {
        preview = nil
        alreadyMember = false
        checked = false
        guard code.count == 10 else { return }
        let found = try? await api.previewInvite(code: code)
        if let found, let clubs = try? await api.myClubs() {
            alreadyMember = clubs.contains { $0.id == found.clubId }
        }
        preview = found
        checked = true
    }

    private func join() {
        joining = true
        error = nil
        Task {
            do {
                let id = try await api.redeemInvite(code: code)
                let route = ClubShowing.route(id, preview?.showing)
                dismiss()
                await onJoined(route)
            } catch {
                self.error = "Couldn't join with that invite. It may have just expired."
            }
            joining = false
        }
    }
}
