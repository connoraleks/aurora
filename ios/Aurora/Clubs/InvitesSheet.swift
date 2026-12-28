import SwiftUI

/// Club admins invite people already on Book Worms (friends or a search), and make invite links
/// (member, or admin for the owner) for everyone else.
struct InvitesSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    @State var invites: [ClubInvite]
    let canGrantAdmin: Bool
    var onChange: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var role: ClubRole = .member
    @State private var days = 7
    @State private var working = false
    /// The invite whose link was copied last.
    @State private var copied: UUID?
    @State private var error: String?

    init(api: AuroraAPI, clubId: UUID, invites: [ClubInvite], canGrantAdmin: Bool, onChange: @escaping () async -> Void) {
        self.api = api
        self.clubId = clubId
        _invites = State(initialValue: invites)
        self.canGrantAdmin = canGrantAdmin
        self.onChange = onChange
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    InvitePeoplePanel(api: api, clubId: clubId)

                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Invite with a link").font(Theme.display(20)).foregroundStyle(Theme.ink)
                            Text("For people who aren't on Book Worms yet. Anyone with the link can join.")
                                .font(.footnote).foregroundStyle(Theme.inkMuted)
                        }
                        if canGrantAdmin {
                            Picker("Joins as", selection: $role) {
                                Text("Member").tag(ClubRole.member)
                                Text("Admin").tag(ClubRole.admin)
                            }
                            .pickerStyle(.segmented)
                        }
                        Picker("Expires", selection: $days) {
                            Text("1 day").tag(1)
                            Text("7 days").tag(7)
                            Text("30 days").tag(30)
                            Text("90 days").tag(90)
                        }
                        .pickerStyle(.segmented)
                        Button(working ? "Creating…" : "Create invite link") { create() }
                            .buttonStyle(.pillWide)
                            .disabled(working)
                    }
                    .glassPanel()

                    if invites.isEmpty {
                        EmptyNote("No active links", detail: "Create one and share it. Anyone with it can join until it expires.")
                    }
                    ForEach(invites) { invite in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(invite.formattedCode).font(.title3.monospaced().weight(.semibold)).foregroundStyle(Theme.ink)
                                    .textSelection(.enabled)
                                Spacer()
                                if invite.role == .admin { TagBadge(text: "admin", accent: true) }
                            }
                            Text(detail(invite)).font(.caption).foregroundStyle(Theme.inkFaint)
                            HStack(spacing: 8) {
                                ShareLink(item: invite.link, message: Text("Join my book club on Book Worms")) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.smallPill(selected: true))
                                Button(copied == invite.id ? "Copied" : "Copy link") {
                                    UIPasteboard.general.url = invite.link
                                    copied = invite.id
                                    UIAccessibility.post(notification: .announcement, argument: "Copied")
                                }
                                    .buttonStyle(.smallPill)
                                Spacer()
                                Button("Revoke") { revoke(invite) }
                                    .buttonStyle(.smallPill(destructive: true))
                            }
                        }
                        .glassPanel(padding: 16)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle("Invite people")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
    }

    private func detail(_ invite: ClubInvite) -> String {
        var parts = ["Expires \(Timestamp.short(invite.expiresAt))"]
        parts.append(invite.maxUses.map { "\(invite.useCount) of \($0) used" } ?? "\(invite.useCount) used")
        if invite.forShare { parts.insert(ClubShowing.Share.listed, at: 0) }
        return parts.joined(separator: " · ")
    }

    private func reload() async {
        invites = (try? await api.club(clubId))?.invites ?? invites
        await onChange()
    }

    private func create() {
        working = true
        error = nil
        Task {
            await perform($error) { try await api.createInvite(clubId: clubId, role: role, days: days) }
            await reload()
            working = false
        }
    }

    private func revoke(_ invite: ClubInvite) {
        Task {
            await perform($error) { try await api.revokeInvite(invite.id) }
            await reload()
        }
    }
}
