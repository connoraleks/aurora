import SwiftUI

/// What the Messages half of Social last loaded. SocialView keeps it, so switching halves and
/// back shows the list at once while it refreshes.
@MainActor @Observable final class MessagesData {
    var conversations: [Conversation] = []
    /// There are more than the ones on screen.
    var hasMore = false
    var loaded = false
    /// Why the last try failed.
    var problem: String?
    var me: UUID?
    var filter = true
    var query = ""
    /// The search the list on screen answers.
    var searched = ""
    /// Only the newest request may fill the list: an older, slower search must not land on top.
    fileprivate var asked = 0

    /// `more` adds the page after the last one; without it, as many as are on screen are fetched
    /// again, so a refresh never shortens the list under your thumb.
    func load(_ api: AuroraAPI, more: Bool = false) async {
        asked += 1
        let mine = asked
        let search = query
        let limit = more || search != searched ? Chat.conversationPage : min(100, max(Chat.conversationPage, conversations.count))
        do {
            if me == nil {
                me = try await api.currentUserId()
                if let profile = try? await api.editableProfile() { filter = profile.filterProfanity }
            }
            let page = try await api.conversations(before: more ? conversations.last?.at : nil, search: search, limit: limit)
            guard mine == asked else { return }
            let known = Set(conversations.map(\.id))
            conversations = more ? conversations + page.filter { !known.contains($0.id) } : page
            hasMore = page.count >= limit
            searched = search
            problem = nil
            loaded = true
        } catch {
            guard mine == asked, !Task.isCancelled else { return }
            problem = "Couldn't load your messages. " + ErrorText.reason(error, unknown: "Try again in a moment.")
        }
    }
}

/// Social's Messages half: your clubs' chats and your messages with friends, newest first.
/// SocialView owns the navigation stack; this is its first screen while the switch is on
/// Messages. Matches the website's /messages.
struct MessagesView: View {
    let api: AuroraAPI
    let data: MessagesData
    @Binding var section: SocialSection
    @Binding var path: NavigationPath
    @Environment(NotificationsModel.self) private var notifications: NotificationsModel?
    @Environment(\.scenePhase) private var scenePhase
    @State private var picking = false
    @State private var loadingMore = false

    private var inFront: Bool { scenePhase == .active && path.isEmpty }

    var body: some View {
        ScrollView {
            SocialPage(section: $section) {
                VStack(alignment: .leading, spacing: 16) {
                    heading
                    list
                }
                // Half open like a book, the list keeps to the left pane, under the switch.
                .beforeCrease(margin: 20)
            }
        }
        .coverBackdrop(covers.first, shelf: Array(covers.dropFirst()), yours: true)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .floatingNavigationBar()
        .usageScreen("Messages")
        .refreshable { await data.load(api) }
        // Loads each time it comes into view, and again whenever something is said while it shows.
        // `inFront` because a chat opened from a notification covers this before it has shown,
        // and then Back doesn't count as coming into view.
        .task(id: inFront) {
            guard inFront || !data.loaded else { return }
            await data.load(api)
            guard inFront else { return }
            for await _ in ChatInbox.shared.news(api) {
                await data.load(api)
                await notifications?.refreshBadges()
            }
        }
        .task(id: data.query) {
            guard data.query != data.searched else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await data.load(api)
        }
        .sheet(isPresented: $picking) {
            NewMessageSheet(api: api) { friend in path.append(ChatRoute.friend(friend.username)) }
        }
    }

    /// What your clubs are reading: the color behind the page, as on Clubs.
    private var covers: [URL] { data.conversations.compactMap { $0.club?.book?.coverURL } }

    private var heading: some View {
        // Side by side when both fit; the button goes under at the largest text sizes.
        SectionHeaderRow {
            Text("Messages").font(Theme.display(28)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
        } trailing: {
            Button("New message", systemImage: "square.and.pencil") { picking = true }.buttonStyle(.smallPill(selected: true))
        }
    }

    @ViewBuilder private var list: some View {
        if data.conversations.isEmpty && data.searched.isEmpty && data.query.isEmpty {
            if data.loaded {
                BookPageCard(title: "No messages yet") {
                    Text("Write to a friend, or join a club and its chat shows up here.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("Message a friend") { picking = true }.buttonStyle(.pill)
                }
            } else if let problem = data.problem {
                failure(problem)
            } else {
                LoadingPanels(heights: [240])
            }
        } else {
            ChatSearchField(prompt: "Search friends and clubs", text: Bindable(data).query)
            if let problem = data.problem { failure(problem) }
            if data.conversations.isEmpty {
                BookPageCard(title: "Nobody by that name") {
                    Text("You haven't written with them yet.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("New message") { picking = true }.buttonStyle(.pill)
                }
            } else {
                rows
                if waitsForAnAnswer { PushAskCard(place: .messages) }
            }
            if data.hasMore && !data.conversations.isEmpty {
                Button(loadingMore ? "Loading…" : "Show more") {
                    loadingMore = true
                    Task {
                        await data.load(api, more: true)
                        loadingMore = false
                    }
                }
                .buttonStyle(.pillSecondary)
                .disabled(loadingMore)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The last word in one of them is yours.
    private var waitsForAnAnswer: Bool {
        data.me != nil && data.conversations.contains { $0.last?.isEvent == false && $0.last?.author?.id == data.me }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(data.conversations) { conversation in
                NavigationLink(value: ChatRoute.conversation(conversation.id)) {
                    ConversationRow(conversation: conversation, me: data.me, filter: data.filter)
                }
                .buttonStyle(.plain)
                if conversation.id != data.conversations.last?.id { RowDivider().padding(.leading, 70) }
            }
        }
        .glassPanel(padding: 0)
    }

    private func failure(_ problem: String) -> some View {
        Text(problem).font(.footnote).foregroundStyle(Theme.danger)
    }
}

/// One conversation: who it's with, the last thing said and what's new in it.
struct ConversationRow: View {
    let conversation: Conversation
    let me: UUID?
    let filter: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isNew: Bool { conversation.unread > 0 && !conversation.muted }

    var body: some View {
        HStack(spacing: 12) {
            picture.frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize {
                    // The whole width for the words; when and how many go on a line of their own.
                    name.lineLimit(2)
                    preview.lineLimit(2)
                    HStack(spacing: 8) {
                        age
                        Spacer(minLength: 0)
                        waiting
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name.lineLimit(1)
                        Spacer(minLength: 0)
                        age
                    }
                    HStack(spacing: 8) {
                        preview.lineLimit(1)
                        Spacer(minLength: 0)
                        waiting
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text(conversation.name)
            .font(.subheadline.weight(conversation.unread > 0 ? .bold : .semibold))
            .foregroundStyle(Theme.ink)
    }

    private var preview: some View {
        Text(Chat.preview(conversation, me: me, filter: filter))
            .font(.footnote)
            .foregroundStyle(isNew ? Theme.ink : Theme.inkMuted)
    }

    /// How long ago the last thing was said.
    @ViewBuilder private var age: some View {
        if let last = conversation.last {
            Text(AppNotification.age(of: last.createdAt)).font(.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    /// How many new messages, or that it's muted.
    @ViewBuilder private var waiting: some View {
        if conversation.muted {
            Text("Muted").font(.caption).foregroundStyle(Theme.inkFaint)
        } else if isNew {
            CountBadge(count: conversation.unread).accessibilityLabel("\(conversation.unread) new")
        }
    }

    /// The friend's photo, or the book the club is reading.
    @ViewBuilder private var picture: some View {
        if let book = conversation.club?.book {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 30)
                .accessibilityHidden(true)
        } else {
            AvatarImage(url: conversation.friend?.avatarUrl, name: conversation.name)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        }
    }
}

/// How many new things wait, in the accent color (Social's switch, a conversation, a club's page).
struct CountBadge: View {
    let count: Int
    /// "3 new", where the number alone doesn't say what it counts.
    var word: String?
    /// On a filled button, which on a page with a theme can be the accent itself.
    var onButton = false

    var body: some View {
        Text((count > 99 ? "99+" : "\(count)") + (word.map { " \($0)" } ?? ""))
            .font(.caption2.weight(.bold)).monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(onButton ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.accentInk))
            .padding(.horizontal, word == nil ? 5 : 7)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(onButton ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(Theme.accent)))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// The search box on the Messages list and in its friend picker.
struct ChatSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            ClearSearchButton(text: $text)
        }
        .glassField()
    }
}

/// "New message": picks the friend to write to.
struct NewMessageSheet: View {
    let api: AuroraAPI
    let pick: (Person) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(DeepLinks.self) private var links
    @State private var friends: [FriendLink]?
    @State private var problem: String?
    @State private var query = ""

    private var shown: [FriendLink] {
        let all = friends ?? []
        return query.trimmingCharacters(in: .whitespaces).count >= 2 ? FriendStatus.match(all, query: query) : all
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .ambientBackground()
            .navigationTitle("New message")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Cancel")
        .followsAppTheme()
        .task { await load() }
    }

    @ViewBuilder private var content: some View {
        if let friends {
            if friends.isEmpty {
                BookPageCard(title: "No friends to write to yet") {
                    Text("You can message people once you're friends.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Button("Find friends") {
                        dismiss()
                        links.pending = .friends
                    }
                    .buttonStyle(.pill)
                }
            } else {
                ChatSearchField(prompt: "Search your friends", text: $query)
                if shown.isEmpty {
                    Text("None of your friends match that.").font(.subheadline).foregroundStyle(Theme.inkMuted)
                } else {
                    VStack(spacing: 0) {
                        ForEach(shown) { friend in
                            row(friend.person)
                            if friend.id != shown.last?.id { RowDivider().padding(.leading, 68) }
                        }
                    }
                    .glassPanel(padding: 0)
                }
            }
        } else if let problem {
            Text(problem).font(.footnote).foregroundStyle(Theme.danger)
            Button("Try again") { Task { await load() } }.buttonStyle(.pillSecondary)
        } else {
            LoadingPanels(heights: [240])
        }
    }

    private func row(_ person: Person) -> some View {
        Button {
            dismiss()
            pick(person)
        } label: {
            HStack(spacing: 12) {
                AvatarImage(url: person.avatarUrl, name: person.displayName).frame(width: 38, height: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("@\(person.username)").font(.caption).foregroundStyle(Theme.inkFaint)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        problem = nil
        do {
            friends = try await api.friendsOverview().friends
                .sorted { $0.person.displayName.localizedCaseInsensitiveCompare($1.person.displayName) == .orderedAscending }
        } catch {
            problem = "Couldn't load your friends. " + ErrorText.reason(error, unknown: "Try again in a moment.")
        }
    }
}
