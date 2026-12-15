import SwiftUI

/// Invite people who are already on Book Worms: friends are listed, anyone else can be found
/// by name. They get a notification and accept or decline in Social, under Clubs. The website's
/// match is src/app/(app)/clubs/[clubId]/invite-people.tsx.
struct InvitePeoplePanel: View {
    let api: AuroraAPI
    let clubId: UUID
    @State private var query = ""
    @State private var friends: [ClubInviteOption] = []
    @State private var found: [ClubInviteOption] = []
    @State private var pending: [PendingClubInvite] = []
    @State private var loaded = false
    @State private var searching = false
    @State private var sending: UUID?
    @State private var error: String?

    private var typed: Bool { query.trimmingCharacters(in: .whitespaces).count >= 2 }

    /// "Invited" follows the waiting list, which is reloaded after every invite and cancel.
    private var options: [ClubInviteOption] {
        let waiting = Set(pending.map(\.inviteeId))
        return (typed ? found : friends).map { option in
            var option = option
            if waiting.contains(option.id) { option.state = "invited" } else if option.state == "invited" { option.state = "can_invite" }
            return option
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Invite people").font(Theme.display(20)).foregroundStyle(Theme.ink)
                Text("Pick a friend or find someone by name. They'll get an invite to accept or decline.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                TextField("Search by name or @username", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        // Clearing is a step in typing a new search: the keyboard stays.
                        KeyboardDismissal.keepOpen()
                        query = ""
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkFaint) }
                        .accessibilityLabel("Clear search")
                }
            }
            .glassField()

            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }

            if options.isEmpty {
                if !loaded || (typed && searching) {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
                } else {
                    Text(typed
                        ? "Nobody found by that name. If they're not on Book Worms yet, send them a link."
                        : "Add friends and they'll show up here. You can also search for anyone by name.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(options) { option in
                        row(option)
                        if option.id != options.last?.id { RowDivider() }
                    }
                }
            }

            if !pending.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Overline("Waiting for an answer")
                    ForEach(pending) { invite in
                        HStack(spacing: 12) {
                            personLabel(invite.person, detail: "@\(invite.username)")
                            Button("Cancel") { cancel(invite) }.buttonStyle(.smallPill)
                        }
                        .padding(.vertical, 8)
                        if invite.id != pending.last?.id { RowDivider() }
                    }
                }
                .padding(.top, 4)
            }
        }
        .glassPanel()
        .task { await load() }
        .task(id: query) { await search() }
    }

    private func row(_ option: ClubInviteOption) -> some View {
        HStack(spacing: 12) {
            personLabel(option.person, detail: "@\(option.username)\(option.isFriend && typed ? " · friend" : "")")
            if let label = option.stateLabel {
                Text(label).font(.caption).foregroundStyle(Theme.inkFaint)
            } else {
                Button(sending == option.id ? "Inviting…" : "Invite") { invite(option) }
                    .buttonStyle(.smallPill(selected: true))
                    .disabled(sending != nil)
            }
        }
        .padding(.vertical, 8)
    }

    private func personLabel(_ person: Person, detail: String) -> some View {
        HStack(spacing: 12) {
            PresenceAvatar(person: person, reading: false, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func load() async {
        async let waiting = api.clubPendingInvites(clubId: clubId)
        if let list = try? await api.clubInviteOptions(clubId: clubId) { friends = list }
        if let list = try? await waiting { pending = list }
        loaded = true
    }

    private func search() async {
        guard typed else {
            searching = false
            return
        }
        searching = true
        // Wait for a pause in typing; a newer keystroke cancels this task.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let results = try? await api.clubInviteOptions(clubId: clubId, query: query)
        guard !Task.isCancelled else { return }
        found = results ?? []
        searching = false
    }

    private func invite(_ option: ClubInviteOption) {
        sending = option.id
        error = nil
        Task {
            await perform($error) { try await api.inviteToClub(clubId: clubId, userId: option.id) }
            await load()
            sending = nil
        }
    }

    private func cancel(_ invite: PendingClubInvite) {
        Task {
            await perform($error) { try await api.cancelClubInvite(invite.id) }
            await load()
        }
    }
}

/// Invites friends sent you, at the top of Social's Clubs half: see the club, then join or decline.
struct ClubInvitesCard: View {
    let invites: [MyClubInvite]
    /// The invite being answered, so its buttons wait.
    var answering: UUID?
    var respond: (MyClubInvite, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Headed like a card on a book's page, as in the rest of Social.
            Text(invites.count == 1 ? "You're invited" : "\(invites.count) invites")
                .font(Theme.display(20)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(invites) { invite in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        if let title = invite.currentBookTitle {
                            BookCoverView(title: title, url: invite.currentBookCover.flatMap(URL.init(string:)), width: 44)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(invite.clubName).font(.headline).foregroundStyle(Theme.ink)
                            Text(invite.summary).font(.footnote).foregroundStyle(Theme.inkMuted)
                            if let about = invite.clubDescription, !about.isEmpty {
                                Text(about).font(.footnote).foregroundStyle(Theme.inkFaint).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 10) {
                        Button(answering == invite.id ? "Joining…" : "Join") { respond(invite, true) }
                            .buttonStyle(.pill)
                        Button("Decline") { respond(invite, false) }
                            .buttonStyle(.pillSecondary)
                    }
                    .disabled(answering != nil)
                }
                if invite.id != invites.last?.id { RowDivider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}
