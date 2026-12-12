import SwiftUI

/// The Clubs tab: your clubs, and ways to start or join one.
struct ClubsView: View {
    let api: AuroraAPI
    @State private var clubs: [ClubSummary] = []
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
                    ForEach(clubs) { club in
                        NavigationLink(value: ClubRoute.club(club.id)) { ClubCard(club: club) }
                            .buttonStyle(.plain)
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
                guard case .join(let code) = route else { return }
                links.pending = nil
                inviteCode = code
                joining = true
            }
            .onChange(of: joining) { _, open in if !open { inviteCode = "" } }
        }
    }

    private func load() async {
        do {
            clubs = try await api.myClubs()
        } catch {
            if !loaded { self.error = "Couldn't load your clubs. Pull to try again." }
        }
        loaded = true
    }
}

private struct ClubCard: View {
    let club: ClubSummary

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.aurora).opacity(0.85)
                Text(club.name.first.map { String($0).uppercased() } ?? "?")
                    .font(Theme.display(22))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(club.name).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(2)
                if let d = club.description, !d.isEmpty {
                    Text(d).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text("\(club.memberCount) \(club.memberCount == 1 ? "member" : "members")")
                    if club.role != .member { TagBadge(text: club.role.rawValue, accent: club.role == .owner) }
                }
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
        }
        .glassPanel(padding: 18)
        .contentShape(Rectangle())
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
