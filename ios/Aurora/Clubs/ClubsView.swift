import SwiftUI

/// The Clubs tab: your clubs, and ways to start or join one.
struct ClubsView: View {
    let api: AuroraAPI
    @State private var clubs: [ClubSummary] = []
    @State private var cards: [UUID: ClubCard] = [:]
    @State private var loaded = false
    @State private var path = NavigationPath()
    @State private var creating = false
    @State private var joining = false
    @State private var inviteCode = ""
    @State private var error: String?
    @Environment(DeepLinks.self) private var links

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if clubs.isEmpty {
                        if loaded {
                            VStack(alignment: .leading, spacing: 10) {
                                Overline("No clubs yet")
                                Text("Start one for your friends, or join with an invite code someone sent you.")
                                    .foregroundStyle(Theme.inkMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassPanel()
                        } else {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                        }
                    }
                    // One column on a phone, two side by side on an unfolded Duo or wider.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], spacing: 16) {
                        ForEach(clubs) { club in
                            ClubCardView(club: club, card: cards[club.id]) { route in path.append(route) }
                        }
                    }
                    HStack(spacing: 10) {
                        Button("Start a club") { creating = true }.buttonStyle(.pill)
                        Button("Join with a code") { joining = true }.buttonStyle(.pillSecondary)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(AmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("Clubs")
            .toolbarBackground(.hidden, for: .navigationBar)
            .socialDestinations(api: api)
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
        }
    }

    private func load() async {
        do {
            async let cards = api.clubCards()
            clubs = try await api.myClubs()
            self.cards = await cards
        } catch {
            if !loaded { self.error = "Couldn't load your clubs. Pull to try again." }
        }
        loaded = true
    }
}

/// One club, with what it is reading, where you and the club are, and what's new.
/// Tapping the card opens the club; the button goes straight to the discussion or the vote.
private struct ClubCardView: View {
    let club: ClubSummary
    let card: ClubCard?
    var open: (ClubRoute) -> Void

    private var members: String { "\(club.memberCount) \(club.memberCount == 1 ? "member" : "members")" }

    private var meeting: String {
        if let start = card?.meetingStart { return "Next meeting \(MeetingTime.text(start))" }
        return "No meeting scheduled"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { open(.club(club.id)) } label: {
                VStack(alignment: .leading, spacing: 14) {
                    if let card, card.clubBookId != nil, let title = card.bookTitle {
                        reading(card, title: title)
                    } else {
                        noBook
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            footer
        }
        .glassPanel(padding: 18)
    }

    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(club.name).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if club.role != .member { TagBadge(text: club.role.rawValue, accent: club.role == .owner) }
        }
    }

    private func reading(_ card: ClubCard, title: String) -> some View {
        Group {
            HStack(alignment: .top, spacing: 14) {
                BookCoverView(title: title, author: card.bookAuthors?.first, url: card.coverURL, width: 56)
                VStack(alignment: .leading, spacing: 4) {
                    name
                    Text("Reading \(title)").font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2).multilineTextAlignment(.leading)
                    Text(meeting).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ClubCardCopy.myProgress(card.myPercent)).font(.footnote.weight(.medium)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    if let average = ClubCardCopy.clubProgress(average: card.averagePercent, readers: card.readers) {
                        Text(average).font(.footnote).foregroundStyle(Theme.inkMuted)
                    }
                }
                AuroraProgressBar(fraction: (card.myPercent ?? 0) / 100, height: 5)
            }
        }
    }

    private var noBook: some View {
        VStack(alignment: .leading, spacing: 6) {
            Overline("No book yet")
            name
            Text(card?.openRound.map { ClubCardCopy.roundLine(voting: $0.voting, nominations: $0.nominations) } ?? "Nothing picked yet. \(members).")
                .font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.leading)
            Text(meeting).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
    }

    @ViewBuilder private var footer: some View {
        if let card, let clubBookId = card.clubBookId, card.bookTitle != nil {
            HStack(spacing: 10) {
                if card.newComments > 0 {
                    HStack(spacing: 7) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(ClubCardCopy.newComments(card.newComments)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                } else {
                    Text(ClubCardCopy.newComments(0)).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                Spacer(minLength: 8)
                Button("Discussion") { open(.discussion(clubId: club.id, clubBookId: clubBookId)) }
                    .buttonStyle(.smallPill)
            }
        } else if let round = card?.openRound {
            HStack {
                Spacer(minLength: 0)
                Button(ClubCardCopy.roundAction(voting: round.voting)) { open(.vote(club.id)) }
                    .buttonStyle(.smallPill(selected: true))
            }
        }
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
            .background(AmbientBackground())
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
            .background(AmbientBackground())
            .navigationTitle("Join a club")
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
