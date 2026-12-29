import SwiftUI

/// Who can do what to whom in a club. Mirrors src/domain/club-roles.ts and the database rules.
enum ClubPermissions {
    static func canLeave(_ me: ClubRole) -> Bool { me != .owner }
    static func canRemove(_ me: ClubRole, _ them: ClubRole) -> Bool {
        guard them != .owner else { return false }
        return me == .owner || (me == .admin && them == .member)
    }
    static func canChangeRole(_ me: ClubRole, _ them: ClubRole) -> Bool { me == .owner && them != .owner }
    static func canEditClub(_ me: ClubRole) -> Bool { me != .member }
}

/// Club settings, matching the website's /clubs/[id]/settings: name and description, the
/// club's room and look (color, emblem and motto), its superlatives switch, members and roles, handing the
/// club over, reports (admins see them, members report the club), leaving or deleting it.
struct ClubSettingsView: View {
    let api: AuroraAPI
    let club: AuroraAPI.ClubDetail
    let me: UUID?
    let onChanged: () async -> Void
    /// Called after leaving or deleting: the club page closes too.
    let onGone: () -> Void
    @State private var name: String
    @State private var details: String
    @State private var savedNote: String?
    /// The color, emblem and motto as edited; saved together by "Save look".
    @State private var look: ClubLook
    /// The look as last saved here, for the "Saved." note.
    @State private var savedLook: ClubLook?
    /// How the room is decorated, as edited; nil until it's known. `savedRoom`: as last saved here.
    @State private var room: RoomLook?
    @State private var savedRoom: RoomLook?
    /// What can stand in it: the two keepsakes every room has, what's out, and your own.
    @State private var roomKeepsakes: [Keepsake] = []
    /// Whether the club hands out superlatives; saved as the switch is flipped.
    @State private var superlativesOn: Bool
    /// Whether the club has its chat and whether every member may share its vote; nil until
    /// that's known. Saved as each switch is flipped.
    @State private var switches: AuroraAPI.ClubSwitches?
    @State private var working = false
    @State private var error: String?
    @State private var confirmRemove: ClubMember?
    @State private var newOwner: ClubMember?
    @State private var confirmLeave = false
    @State private var showsDelete = false
    @State private var deleteText = ""
    @State private var members: [ClubMember]
    @State private var reporting = false
    @State private var openReports = 0
    @Environment(\.dismiss) private var dismiss

    /// Where the form starts: opened from Decorate, or from "Turn on superlatives".
    enum Start: Hashable { case room, superlatives }
    private let startsAt: Start?

    init(api: AuroraAPI, club: AuroraAPI.ClubDetail, me: UUID?, superlatives: Bool = false, startsAt: Start? = nil, onChanged: @escaping () async -> Void, onGone: @escaping () -> Void) {
        self.api = api
        self.club = club
        self.me = me
        self.onChanged = onChanged
        self.onGone = onGone
        _name = State(initialValue: club.name)
        _details = State(initialValue: club.description ?? "")
        _look = State(initialValue: club.look)
        _superlativesOn = State(initialValue: superlatives)
        self.startsAt = startsAt
        _members = State(initialValue: club.members)
    }

    private var myRole: ClubRole { club.myRole }
    private var others: [ClubMember] { members.filter { $0.userId != me && $0.profile != nil } }

    var body: some View {
        PageStack {
            ScrollViewReader { proxy in
                Form {
                    if ClubPermissions.canEditClub(myRole) {
                        Section {
                            TextField("Club name", text: $name)
                            TextField("Description (optional)", text: $details, axis: .vertical).lineLimit(2 ... 6)
                            AccentButton(working ? "Saving…" : "Save") { saveDetails() }.disabled(working)
                        } header: {
                            Text("Name and description")
                        } footer: {
                            if let savedNote { Text(savedNote) }
                        }

                        roomSection
                        lookSections
                        chatSection
                        sharingSection
                        superlativesSection
                    }

                    Section {
                        ForEach(members) { m in memberRow(m) }
                    } header: {
                        Text("Members · \(members.count)")
                    } footer: {
                        Text("Admins invite people, schedule meetings, choose books and look after discussion. \(myRole == .owner ? "Only you can make admins." : "The owner makes admins.")")
                    }

                    if myRole == .owner, !others.isEmpty {
                        Section {
                            Menu {
                                ForEach(others) { m in
                                    Button(m.profile?.displayName ?? "Member") { newOwner = m }
                                }
                            } label: {
                                Label("Make someone else the owner", systemImage: "crown")
                            }
                        } header: {
                            Text("Hand over the club")
                        } footer: {
                            Text("The new owner can do everything you can. You stay on as an admin.")
                        }
                    }

                    Section {
                        if myRole.isAdmin {
                            NavigationLink(value: ClubRoute.reports(club.id)) {
                                LabeledContent("Reports", value: openReports > 0 ? "\(openReports) open" : "")
                            }
                        } else {
                            AccentButton("Report club") { reporting = true }
                        }
                    } footer: {
                        if myRole.isAdmin { Text("What members reported in this club's chat, discussions and meetings.") }
                    }

                    Section {
                        if ClubPermissions.canLeave(myRole) {
                            DestructiveButton("Leave \(club.name)…") { confirmLeave = true }
                        } else {
                            DestructiveButton("Delete \(club.name)…") { showsDelete = true }
                        }
                    } footer: {
                        Text(ClubPermissions.canLeave(myRole)
                            ? "You can join again with a new invite. Your comments stay in the discussion."
                            : "As the owner you can't leave; hand the club to someone else first. Or delete it for everyone.")
                    }
                }
                // The room's own rows arrive a moment after the form, and would stop the jump halfway.
                .task(id: startsAt == .room && room == nil) {
                    guard let startsAt, startsAt != .room || room != nil else { return }
                    // Once the form has laid out, or the jump lands short.
                    try? await Task.sleep(for: .milliseconds(350))
                    Motion.run { proxy.scrollTo(startsAt, anchor: startsAt == .room ? .top : .center) }
                }
            }
            .themedForm()
            .navigationTitle("Club settings")
            .usageScreen("Club settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .confirmationDialog("Remove \(confirmRemove?.profile?.displayName ?? "them") from the club?", isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let m = confirmRemove { run { try await api.removeMember(clubId: club.id, userId: m.userId) } after: { members.removeAll { $0.userId == m.userId } } }
                }
            } message: {
                Text("They'll need a new invite to come back.")
            }
            .confirmationDialog("Make \(newOwner?.profile?.displayName ?? "them") the owner?", isPresented: Binding(get: { newOwner != nil }, set: { if !$0 { newOwner = nil } }), titleVisibility: .visible) {
                Button("Make owner") {
                    if let m = newOwner { run { try await api.transferClub(club.id, to: m.userId) } after: { dismiss() } }
                }
            } message: {
                Text("You'll be an admin.")
            }
            .confirmationDialog("Leave \(club.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave the club", role: .destructive) {
                    guard let me else { return }
                    run({ try await api.removeMember(clubId: club.id, userId: me) }, reload: false) { gone() }
                }
            } message: {
                Text("You'll need a new invite to come back.")
            }
            .alert("Delete \(club.name) for everyone?", isPresented: $showsDelete) {
                TextField(club.name, text: $deleteText)
                Button("Delete", role: .destructive) {
                    guard deleteText.trimmingCharacters(in: .whitespaces) == club.name.trimmingCharacters(in: .whitespaces) else {
                        error = "Type the club's name exactly to delete it."
                        deleteText = ""
                        return
                    }
                    run({ try await api.deleteClub(club.id) }, reload: false) { gone() }
                }
                Button("Cancel", role: .cancel) { deleteText = "" }
            } message: {
                Text("Its discussion, meetings, votes, polls and invites are erased. Members keep their own books and progress. Type the club's name to confirm.")
            }
            .errorAlert($error)
            // Reports, and the discussions they're about, open inside this sheet.
            .socialDestinations(api: api)
            .task { if ClubPermissions.canEditClub(myRole) { switches = await api.clubSwitches(club.id) } }
            .task { if ClubPermissions.canEditClub(myRole) { await loadRoom() } }
            .task { if myRole.isAdmin { openReports = await api.openReportCount(clubId: club.id) } }
            .sheet(isPresented: $reporting) {
                ReportSheet(api: api, subject: .club, subjectId: club.id, title: "Report club")
            }
        }
        .sheetClose("Done")
    }

    @ViewBuilder
    private func memberRow(_ m: ClubMember) -> some View {
        let isMe = m.userId == me
        HStack(spacing: 12) {
            if let p = m.profile {
                PresenceAvatar(person: Person(id: m.userId, username: p.username, displayName: p.displayName, avatarUrl: p.avatarUrl), reading: false, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.displayName + (isMe ? " (you)" : "")).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text("@\(p.username)").font(.caption).foregroundStyle(Theme.inkFaint).lineLimit(1)
                }
            } else {
                Text("Former member").font(.subheadline).foregroundStyle(Theme.inkFaint)
            }
            Spacer(minLength: 4)
            if m.role != .member { TagBadge(text: m.role.rawValue.capitalized, accent: m.role == .owner) }
            if !isMe, ClubPermissions.canChangeRole(myRole, m.role) || ClubPermissions.canRemove(myRole, m.role) {
                Menu {
                    if ClubPermissions.canChangeRole(myRole, m.role) {
                        let next: ClubRole = m.role == .admin ? .member : .admin
                        Button(m.role == .admin ? "Make member" : "Make admin", systemImage: m.role == .admin ? "person" : "star") {
                            run { try await api.setMemberRole(clubId: club.id, userId: m.userId, role: next) } after: {
                                if let i = members.firstIndex(where: { $0.userId == m.userId }) {
                                    members[i] = ClubMember(userId: m.userId, role: next, joinedAt: m.joinedAt, profile: m.profile)
                                }
                            }
                        }
                    }
                    if ClubPermissions.canRemove(myRole, m.role) {
                        Button("Remove from club", systemImage: "person.badge.minus", role: .destructive) { confirmRemove = m }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Theme.inkMuted)
                }
                .accessibilityLabel("Manage \(m.profile?.displayName ?? "member")")
            }
        }
    }

    /// The shelf in the club's room, and the keepsake at each end of it.
    private var roomSection: some View {
        Section {
            Text(RoomWords.decorateIntro).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                .id(Start.room)
            if let room {
                roomPreview(room)
                ChoiceGroup(title: RoomWords.shelf) {
                    ShelfStyleTiles(style: Binding(get: { room.shelf }, set: { self.room?.shelf = $0 }), styles: RoomLook.shelves, across: 4)
                }
                ChoiceGroup(title: RoomWords.keepsakes, detail: "\(room.keepsakes.count) of \(RoomLook.maxKeepsakes) set out") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3), spacing: 8) {
                        ForEach(roomKeepsakes) { keepsake in
                            OutlinedChoice(label: keepsake.name, selected: room.keepsakes.contains(keepsake), action: { self.room?.keepsakes = RoomLook.toggling(keepsake, in: room.keepsakes) }) {
                                VStack(spacing: 2) {
                                    KeepsakeView(keepsake: keepsake, decorative: true).frame(width: 44, height: 66)
                                    Text(keepsake.name).font(.caption).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                                }
                            }
                        }
                    }
                    Text(RoomWords.keepsakesHint).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                // Beside the button, not under the section: that is off the screen when Decorate opens here.
                HStack(spacing: 12) {
                    AccentButton(working ? "Saving…" : RoomWords.save) { saveRoom(room) }.disabled(working)
                    Spacer(minLength: 0)
                    if savedRoom == room { Text("Saved.").font(.footnote).foregroundStyle(Theme.inkMuted) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text(RoomWords.room)
        }
    }

    private func roomPreview(_ room: RoomLook) -> some View {
        ShelfSample(style: room.shelf) {
            if let left = room.keepsakes.first { KeepsakeView(keepsake: left).frame(width: 48, height: 72) }
            ShelfSpines().padding(.horizontal, 10)
            if room.keepsakes.count > 1 { KeepsakeView(keepsake: room.keepsakes[1]).frame(width: 48, height: 72) }
        }
        .frame(minHeight: 92, alignment: .bottom)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    private func loadRoom() async {
        async let look = api.roomLook(club.id)
        var earned: [Keepsake] = []
        if let me { earned = (try? await api.myShelfLookSettings(userId: me).earned) ?? [] }
        let now = await look
        roomKeepsakes = RoomLook.choices(earned: earned, out: now.keepsakes)
        room = now
    }

    private func saveRoom(_ look: RoomLook) {
        run { try await api.saveRoomLook(club.id, look) } after: { savedRoom = look }
    }

    /// The club's look: its color, its emblem, then its motto with "Save look" for all three.
    @ViewBuilder
    private var lookSections: some View {
        colorSection
        BookplateEditorSection(
            plate: $look.emblem,
            name: club.name,
            title: "Club emblem",
            hint: "Members see it on the club's page and its card. It also shows on invites and on the club's share pictures.",
            make: "Make an emblem",
            remove: "Remove emblem"
        )
        Section {
            TextField("One more chapter", text: $look.motto)
                .accessibilityLabel("Motto")
                .onChange(of: look.motto) { _, typed in
                    let kept = ClubLook.typedMotto(typed)
                    if kept != typed { look.motto = kept }
                }
            AccentButton(working ? "Saving…" : "Save look") { saveLook() }
                .disabled(working || BookplateRules.problem(look.emblem) != nil)
        } header: {
            Text("Club motto")
        } footer: {
            Text("Optional. One short line, up to \(ClubLook.mottoMax) characters. It prints in the emblem's ink." + (savedLook == look.stored ? " Saved." : ""))
        }
    }

    /// The color of the club's page: the emblem's, one of the inks, or any other.
    private var colorSection: some View {
        let match = look.emblem == nil ? ClubColorWords.none : ClubColorWords.match
        return Section {
            if !look.stored.isEmpty || look.color != nil { lookPreview }
            OutlinedChoice(label: match, selected: look.color == nil, action: { look.color = nil }) {
                HStack(spacing: 8) {
                    if let ink = look.emblem?.ink { InkDab(hex: ink.hex) }
                    Text(match).font(.subheadline).foregroundStyle(Theme.ink)
                }
            }
            .listRowSeparator(.hidden)
            // Four across, as in the emblem's inks.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Bookplate.Ink.allCases) { ink in
                    OutlinedChoice(label: ink.label, selected: look.color == ink.hex, action: { look.color = ink.hex }) { InkDab(hex: ink.hex) }
                        // The emblem's inks have the same names.
                        .accessibilityIdentifier("Club color \(ink.label)")
                }
            }
            ColorRow(title: ClubColorWords.any, hex: look.pageColor ?? Bookplate.sample.ink.hex) { look.color = $0 }
        } header: {
            Text(ClubColorWords.title)
        } footer: {
            Text(ClubColorWords.hint)
        }
    }

    /// How the look reads on the club's page: the emblem, the name and the motto on its color.
    private var lookPreview: some View {
        let shown = look.stored
        let theme = ClubRoom.theme(shown)
        return HStack(alignment: .center, spacing: 12) {
            ClubEmblemView(look: shown, clubName: club.name, size: 48)
            VStack(alignment: .leading, spacing: 6) {
                Text(club.name).font(Theme.display(20)).foregroundStyle(theme?.ink ?? Theme.ink).lineLimit(2)
                ClubMottoView(look: shown)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(theme == nil ? 0 : 14)
        .background {
            if let theme { ThemePreviewBackground(theme: theme) }
        }
        .padding(.vertical, 4)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How it looks on the club's page")
    }

    /// The switch for the club's chat. It saves as it's flipped and goes back if the save fails.
    @ViewBuilder private var chatSection: some View {
        if let switches {
            Section {
                Toggle("Club chat", isOn: Binding(get: { switches.chat }, set: { on in save(\.chat, on) { try await api.saveClubChat(club.id, on: on) } }))
                    .disabled(working)
            } header: {
                Text("Chat")
            } footer: {
                Text("One chat for everyone in the club. A message about a book stays covered until each member gets there. Switched off, nobody can read or write in it, and what was said comes back when you switch it on.")
            }
        }
    }

    /// The same for who may share what the club is voting on.
    @ViewBuilder private var sharingSection: some View {
        if let switches {
            Section {
                Toggle(ClubShowing.MembersShare.label, isOn: Binding(get: { switches.membersShare }, set: { on in save(\.membersShare, on) { try await api.saveMembersShare(club.id, on: on) } }))
                    .disabled(working)
            } header: {
                Text(ClubShowing.MembersShare.title)
            } footer: {
                Text(ClubShowing.MembersShare.body)
            }
        }
    }

    private func save(_ which: WritableKeyPath<AuroraAPI.ClubSwitches, Bool>, _ on: Bool, _ send: @escaping () async throws -> Void) {
        guard let before = switches?[keyPath: which], on != before, !working else { return }
        switches?[keyPath: which] = on
        working = true
        Task {
            do {
                try await send()
                await onChanged()
            } catch {
                switches?[keyPath: which] = before
                self.error = (error as? SocialError)?.errorDescription ?? "Something went wrong. Try again."
            }
            working = false
        }
    }

    /// The same for its superlatives.
    private var superlativesSection: some View {
        Section {
            Toggle("Hand out superlatives", isOn: Binding(get: { superlativesOn }, set: { saveSuperlatives($0) }))
                .disabled(working)
                .id(Start.superlatives)
        } header: {
            Text("Superlatives")
        } footer: {
            Text("A few friendly titles for the club's last \(ClubSuperlatives.days) days, on the club's page for members: \(ClubSuperlatives.Key.allCases.map(\.title).joined(separator: ", ")). Only firsts are named, two members can share a title, and there is never one for reading or talking least. Reading titles only count members who share their reading with the club."
                + (members.count < ClubSuperlatives.membersNeeded ? " Titles start once the club has \(ClubSuperlatives.membersNeeded) members." : ""))
        }
    }

    private func saveSuperlatives(_ on: Bool) {
        guard on != superlativesOn, !working else { return }
        superlativesOn = on
        working = true
        Task {
            do {
                try await api.saveClubSuperlatives(club.id, on: on)
                await onChanged()
            } catch {
                superlativesOn = !on
                self.error = (error as? SocialError)?.errorDescription ?? "Something went wrong. Try again."
            }
            working = false
        }
    }

    private func saveLook() {
        savedLook = nil
        let saving = look.stored
        run { try await api.saveClubLook(club.id, saving) } after: {
            look = saving
            savedLook = saving
        }
    }

    private func saveDetails() {
        savedNote = nil
        run { try await api.updateClub(club.id, name: name, description: details) } after: { savedNote = "Saved." }
    }

    private func gone() {
        onGone()
        dismiss()
    }

    private func run(_ work: @escaping () async throws -> Void, reload: Bool = true, after: @escaping () -> Void) {
        working = true
        Task {
            do {
                try await work()
                after()
                if reload { await onChanged() }
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Something went wrong. Try again."
            }
            working = false
        }
    }
}
