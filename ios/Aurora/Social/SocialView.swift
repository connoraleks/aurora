import SwiftUI

/// The Social tab: your friends, your clubs and your messages behind one switch, opening on
/// Friends. One navigation stack for all three, so a club, a profile or a chat pushes the same
/// way from each. Matches the website, where Social is /friends, /clubs and /messages under one
/// tab.
struct SocialView: View {
    let api: AuroraAPI
    /// Which part shows. Kept by MainTabView so links and notifications can pick it.
    @Binding var section: SocialSection
    @State private var path = NavigationPath()
    /// What each part last loaded, kept here so flipping the switch shows it at once.
    @State private var clubs = ClubsData()
    @State private var friends = FriendsData()
    @State private var messages = MessagesData()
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
                case .messages: MessagesView(api: api, data: messages, section: $section, path: $path)
                }
            }
            .navigationTitle("Social")
            // Each part has its own big serif title in its header, as a book's page does.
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
                case .chat(let chat):
                    // A message's push, or "Message" on a page outside this tab.
                    links.pending = nil
                    section = .messages
                    path = NavigationPath([chat])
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

/// The column every part of Social is drawn in, with the switch at its top. All three parts use
/// it, so the switch stays where it is when you flip it.
struct SocialPage<Content: View>: View {
    @Binding var section: SocialSection
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SocialSwitch(section: $section)
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 32)
        .frame(maxWidth: 1180)
        .frame(maxWidth: .infinity)
        .toTopOnTabTap()
    }
}

/// Friends | Clubs | Messages, at the top of the Social tab. Each part shows how many new things wait
/// there, so the badge on the tab always leads somewhere. Placed by SocialPage alone.
private struct SocialSwitch: View {
    @Binding var section: SocialSection
    @Environment(NotificationsModel.self) private var notifications: NotificationsModel?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SocialSection.allCases) { item in
                segment(item)
            }
        }
        .padding(4)
        // Over your theme's color the frosting would turn it gray, so it's a tint there.
        .background(AppThemeStore.shared.wash == nil ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Theme.surfaceSunken), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        // Full width on a phone; on an unfolded Duo or an iPad it stays a thumb's reach wide.
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Any larger and "Messages" is cut short beside its count on a folded Duo.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
                    .minimumScaleFactor(0.7)
                if count > 0 { CountBadge(count: count).fixedSize() }
            }
            .padding(.horizontal, 6)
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
