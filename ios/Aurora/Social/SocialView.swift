import SwiftUI

/// The Social tab: your friends and your clubs behind one switch, opening on Friends. One
/// navigation stack for both, so a club, a profile or the league pushes the same way from
/// either half. Matches the website, where Social is /clubs and /friends under one tab.
struct SocialView: View {
    let api: AuroraAPI
    /// Which half shows. Kept by MainTabView so links and notifications can pick it.
    @Binding var section: SocialSection
    @State private var path = NavigationPath()
    /// What each half last loaded, kept here so flipping the switch shows it at once.
    @State private var clubs = ClubsData()
    @State private var friends = FriendsData()
    /// The gear at the top right: Settings, as from the You tab.
    @State private var showsSettings = false
    @Environment(\.usesSideColumn) private var usesSideColumn
    @Environment(DeepLinks.self) private var links

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch section {
                case .clubs: ClubsView(api: api, data: clubs, section: $section, path: $path)
                case .friends: FriendsView(api: api, data: friends, section: $section)
                }
            }
            .navigationTitle("Social")
            // Each half has its own big serif title in its header, as a book's page does.
            .navigationBarTitleDisplayMode(.inline)
            // The bell and the gear, placed as on every tab, and nothing else: finding people
            // is Search's job (the round button on every tab), and the full list with
            // suggestions and "Invite a friend" opens from the Friends bar (See all, Add).
            // Same as the website's header.
            .toolbar {
                TabRootToolbar(column: usesSideColumn, bell: { path.append(NotificationsRoute()) },
                               settings: { showsSettings = true })
            }
            .socialDestinations(api: api)
            .notificationsDestination(path: $path, onSocial: true)
            // A duel notification or a "What's new" button: open the league page, which
            // lives under Friends. A cheer: scroll Friends to the cheers.
            .onChange(of: links.pending, initial: true) { _, route in
                switch route {
                case .league:
                    links.pending = nil
                    section = .friends
                    path = NavigationPath([LeagueRoute()])
                case .cheers:
                    // Home's cheers line or a cheer notification: Friends, at Friend activity.
                    links.pending = nil
                    section = .friends
                    path = NavigationPath()
                    friends.showCheers += 1
                case .findFriends:
                    // "Add a friend": Friends, with the list where you search for people open.
                    links.pending = nil
                    section = .friends
                    path = NavigationPath()
                    Task {
                        // The sheet this came from has to finish sliding away before another can open.
                        try? await Task.sleep(for: .milliseconds(450))
                        friends.showsPeople = true
                    }
                default:
                    break
                }
            }
        }
        // Holding a book's cover anywhere under this tab opens its menu (BookMenu.swift).
        .bookActions(api: api)
        .popsToRoot(on: .social, path: $path)
        .settingsSheet(isPresented: $showsSettings, api: api)
    }
}

/// Friends | Clubs, at the top of the Social tab. Each half shows how many new things wait
/// there, so the badge on the tab always leads somewhere.
struct SocialSwitch: View {
    @Binding var section: SocialSection
    @Environment(NotificationsModel.self) private var notifications: NotificationsModel?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SocialSection.allCases) { item in
                segment(item)
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        // Full width on a phone; on an unfolded Duo or an iPad it stays a thumb's reach wide.
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Social")
    }

    private func segment(_ item: SocialSection) -> some View {
        let selected = section == item
        let count = notifications?.badges.count(for: item, open: section) ?? 0
        return Button {
            section = item
        } label: {
            HStack(spacing: 6) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.caption2.weight(.bold)).monospacedDigit()
                        .foregroundStyle(Theme.accentInk)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Capsule().fill(Theme.accent))
                }
            }
            .foregroundStyle(selected ? Theme.primaryInk : Theme.inkMuted)
            // 40 here plus the 4pt rim: a 48pt target.
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                if selected { Capsule().fill(Theme.primary) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(count > 0 ? "\(count) new" : "")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
