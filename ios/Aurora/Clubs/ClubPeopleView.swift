import SwiftUI

/// A club's people, one tap from the club page's "People" row (the website's
/// /clubs/[id]/people): its titles, the members, this week's leaderboard and, for admins,
/// inviting more and managing members.
struct ClubPeopleView: View {
    let api: AuroraAPI
    let clubId: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var club: AuroraAPI.ClubDetail?
    @State private var board: [BoardRow] = []
    @State private var superlatives = ClubSuperlatives.none
    @State private var me: UUID?
    @State private var loaded = false
    @State private var error: String?
    @State private var showsInvites = false
    @State private var showsSettings = false
    /// Settings opened from "Turn on superlatives" start at that switch.
    @State private var settingsAtSuperlatives = false
    /// Left or deleted the club from settings: this page closes, then the club page does.
    @State private var leftClub = false

    var body: some View {
        ScrollView {
            if let club {
                PageColumns(flat: .stacked(spacing: 20)) {
                    members(club)
                } trailing: {
                    VStack(alignment: .leading, spacing: 20) {
                        if superlatives.enabled || superlatives.canEdit { titles(club) }
                        leaderboard(club)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .readableColumn(720, splitsAtCrease: true)
            } else if loaded {
                ContentUnavailableView("Club not found", systemImage: "person.3", description: Text("You may have left this club.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("People")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showsInvites) {
            if let club { InvitesSheet(api: api, clubId: club.id, invites: club.invites, canGrantAdmin: club.myRole == .owner) { await load() } }
        }
        .sheet(isPresented: $showsSettings, onDismiss: { settingsAtSuperlatives = false; if leftClub { dismiss() } }) {
            if let club {
                ClubSettingsView(api: api, club: club, me: me, superlatives: superlatives.enabled, startsAt: settingsAtSuperlatives ? .superlatives : nil) { await load() } onGone: { leftClub = true }
            }
        }
        .errorAlert($error)
        .usageScreen("Club members")
    }

    private func members(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "Members", subtitle: "\(club.members.count) \(club.members.count == 1 ? "member" : "members")") {
            if club.myRole.isAdmin {
                HStack(spacing: 14) {
                    CardAction("Manage") { showsSettings = true }
                    CardAction("Invite") { showsInvites = true }
                }
            }
        } content: {
            VStack(spacing: 0) {
                ForEach(club.members) { m in
                    if let profile = m.profile {
                        PersonRowView(person: Person(id: m.userId, username: profile.username, displayName: profile.displayName, avatarUrl: profile.avatarUrl)) {
                            if m.role != .member { TagBadge(text: m.role.rawValue.capitalized, accent: m.role == .owner) }
                        }
                    } else {
                        Text("Former member").font(.subheadline).foregroundStyle(Theme.inkFaint).padding(.vertical, 8)
                    }
                    if m.id != club.members.last?.id { RowDivider() }
                }
            }
        }
    }

    @ViewBuilder
    private func titles(_ club: AuroraAPI.ClubDetail) -> some View {
        if superlatives.enabled {
            ClubSuperlativesView(state: superlatives, club: club, me: me)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
        } else {
            ClubSuperlativesOffer {
                settingsAtSuperlatives = true
                showsSettings = true
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    private func leaderboard(_ club: AuroraAPI.ClubDetail) -> some View {
        SectionCard(title: "Leaderboard", subtitle: "This week") {
            LeaderboardView(rows: board, club: club, me: me)
        }
    }

    private func load() async {
        do {
            me = try? await api.currentUserId()
            guard let detail = try await api.club(clubId) else {
                club = nil
                loaded = true
                return
            }
            club = detail
            async let boardTask: [BoardRow] = api.clubLeaderboard(clubId: clubId)
            async let superlativesTask: ClubSuperlatives = api.clubSuperlatives(clubId)
            board = (try? await boardTask) ?? []
            superlatives = await superlativesTask
        } catch {
            if !loaded { self.error = "Couldn't load this club's members. Pull to try again." }
        }
        loaded = true
    }
}
