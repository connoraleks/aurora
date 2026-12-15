import SwiftUI

/// What the Clubs half of Social last loaded. SocialView keeps it, so switching to Friends
/// and back shows your clubs at once while they refresh.
@Observable final class ClubsData {
    var clubs: [ClubSummary] = []
    var cards: [UUID: ClubCard] = [:]
    var invites: [MyClubInvite] = []
    var loaded = false
}

/// Social's Clubs half: your clubs, and ways to start or join one. SocialView owns the
/// navigation stack; this is its first screen while the switch is on Clubs.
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

    @ViewBuilder private var clubButtons: some View {
        Button("Start a club") { creating = true }.buttonStyle(.pill)
        Button("Join with a code") { joining = true }.buttonStyle(.pillSecondary)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SocialSwitch(section: $section)
                if !invites.isEmpty {
                    ClubInvitesCard(invites: invites, answering: answering, respond: respond)
                }
                if clubs.isEmpty {
                    if loaded {
                        VStack(alignment: .leading, spacing: 10) {
                            Overline("No clubs yet")
                            Text("Start one for your friends, or join with an invite someone sent you.")
                                .foregroundStyle(Theme.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    }
                }
                // One column on a phone, two side by side on an unfolded Duo or wider. A lone
                // club takes the whole column: in half of it, on iPad, its name wrapped beside
                // an empty cell.
                LazyVGrid(columns: clubs.count == 1
                          ? [GridItem(.flexible(), alignment: .top)]
                          : [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(clubs) { club in
                        ClubCardView(club: club, card: cards[club.id]) { route in path.append(route) }
                            .hoverEffect(.lift)
                    }
                }
                // Side by side when both labels fit; stacked with large text, so neither truncates.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { clubButtons }
                    VStack(alignment: .leading, spacing: 10) { clubButtons }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .floatingNavigationBar()
        .usageScreen("Clubs")
        .refreshable { await load() }
        .task { await load() }
        // Back from a club you just left, deleted or renamed: show the list as it is now.
        .onChange(of: path.count) { old, new in if new < old { Task { await load() } } }
        .sheet(isPresented: $creating) {
            NewClubSheet(api: api) { id in
                await load()
                path.append(ClubRoute.club(id))
            }
        }
        .sheet(isPresented: $joining) {
            JoinClubSheet(api: api, initialInput: inviteCode) { id in
                await load()
                path.append(ClubRoute.club(id))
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
                path = NavigationPath([clubRoute])
            default:
                break
            }
        }
        .onChange(of: joining) { _, open in if !open { inviteCode = "" } }
        // A club invite just arrived (or was withdrawn): show it without a pull to refresh.
        .onChange(of: notifications?.badges.clubsTotal) { _, _ in Task { await loadInvites() } }
    }

    private func loadInvites() async {
        if let list = try? await api.myClubInvites() { invites = list }
    }

    /// Join opens the club; Decline just clears the invite.
    private func respond(_ invite: MyClubInvite, accept: Bool) {
        answering = invite.id
        Task {
            do {
                try await api.respondToClubInvite(invite.id, accept: accept)
                invites.removeAll { $0.id == invite.id }
                if accept {
                    await load()
                    path.append(ClubRoute.club(invite.clubId))
                }
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Something went wrong. Try again."
                await loadInvites()
            }
            await notifications?.refresh()
            answering = nil
        }
    }

    private func load() async {
        do {
            async let cards = api.clubCards()
            async let waiting: Void = loadInvites()
            clubs = try await api.myClubs()
            await waiting
            self.cards = await cards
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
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
    var onJoined: (UUID) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var preview: AuroraAPI.InvitePreview?
    @State private var checked = false
    @State private var joining = false
    @State private var error: String?

    private var code: String { InviteCode.extract(from: input) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Paste the invite link, or type the code.").foregroundStyle(Theme.inkMuted)
                    TextField("XXXXX-XXXXX", text: $input)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.title3.monospaced())
                        .glassField()
                    if let preview {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("You're invited to join").font(.footnote).foregroundStyle(Theme.inkMuted)
                            Text(preview.clubName).font(Theme.display(26)).foregroundStyle(Theme.ink)
                            Text("\(preview.memberCount) \(preview.memberCount == 1 ? "member" : "members")\(preview.role == .admin ? " · you'll join as an admin" : "")")
                                .font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassPanel()
                        Button(joining ? "Joining…" : "Join club") { join() }
                            .buttonStyle(.pillWide)
                            .disabled(joining)
                    } else if checked && code.count == 10 {
                        Text("This invite doesn't work. It may have expired, been revoked or used up. Ask whoever sent it for a new one.")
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: code) { await check() }
            .onAppear { if input.isEmpty { input = initialInput } }
        }
    }

    private func check() async {
        preview = nil
        checked = false
        guard code.count == 10 else { return }
        preview = try? await api.previewInvite(code: code)
        checked = true
    }

    private func join() {
        joining = true
        error = nil
        Task {
            do {
                let id = try await api.redeemInvite(code: code)
                dismiss()
                await onJoined(id)
            } catch {
                self.error = "Couldn't join with that invite. It may have just expired."
            }
            joining = false
        }
    }
}
