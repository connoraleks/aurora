import SwiftUI

/// A club's chat, or your messages with a friend. Opens on the newest message; earlier ones load
/// as you scroll up. Matches the website's /messages/<id>.
struct ChatView: View {
    /// From the screen's edge to the messages and the writing box: in line with the title.
    static let margin: CGFloat = 20

    let api: AuroraAPI
    @State private var model: ChatModel
    @Environment(NotificationsModel.self) private var notifications: NotificationsModel?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var reply: ChatMessage?
    @State private var editing: ChatMessage?
    @State private var reporting: ChatMessage?
    @State private var deleting: ChatMessage?
    @State private var blocking = false
    @State private var showsSettings = false
    /// The page's, beside the Duo's side column.
    @State private var width: CGFloat = 0

    init(api: AuroraAPI, route: ChatRoute) {
        self.api = api
        _model = State(initialValue: ChatModel(api: api, route: route))
    }

    var body: some View {
        screen
            .usageScreen("Chat")
            // Listening only while it's the page in front. The first news is that the signal is
            // connected, so nothing said while the chat loads is missed.
            .task(id: scenePhase == .active) {
                guard scenePhase == .active else { return }
                await model.open()
                for await conversation in ChatInbox.shared.news(api) { await model.heard(conversation) }
            }
            // Seen, once it has been on screen in front of someone.
            .task(id: Seen(message: model.newest, active: scenePhase == .active)) {
                guard scenePhase == .active, model.newest != nil else { return }
                await model.markRead()
                await notifications?.refreshBadges()
            }
            .errorAlert(Bindable(model).problem)
    }

    private struct Seen: Equatable {
        let message: UUID?
        let active: Bool
    }

    @ViewBuilder private var screen: some View {
        switch model.phase {
        case .person(let username):
            PersonView(api: api, username: username)
        case .open:
            chat
        case .loading, .gone, .failed:
            VStack {
                switch model.phase {
                case .gone:
                    ContentUnavailableView("This chat isn't open to you anymore.", systemImage: "bubble.left.and.bubble.right")
                case .failed:
                    ContentUnavailableView {
                        Label("Couldn't load your messages", systemImage: "wifi.slash")
                    } description: {
                        Text(model.openProblem).foregroundStyle(Theme.secondaryText)
                    } actions: {
                        Button("Try again") { Task { await model.open() } }.buttonStyle(.pill)
                    }
                default:
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ambientBackground()
            .navigationTitle("Messages")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var chat: some View {
        MessageList(model: model, perform: perform)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .topBar { askForAlerts }
            .bottomActionBar { foot }
            .coverBackdrop(model.conversation?.club?.book?.coverURL)
            .scrollContentBackground(.hidden)
            // Messages fade out under the name, as under the buttons beside it.
            .floatingNavigationBar()
            // The name goes nowhere: a chat is always scrolled down, and a bar that shrinks or grows
            // moves the newest message.
            .keepsBarOnScroll()
            // For the page after this one, to come back to; what shows here is ChatTitle.
            .navigationTitle(model.name)
            .navigationBarTitleDisplayMode(.inline)
            // The writing box takes the tab bar's place, as in Messages.
            .withoutTabBar()
            .toolbar {
                if let conversation = model.conversation {
                    ToolbarItem(placement: .principal) { ChatTitle(conversation: conversation, room: ChatTitle.room(in: width)) }
                }
                ToolbarItem(placement: .topBarTrailing) { more }
            }
            .sheet(item: $editing) { message in EditMessageSheet(model: model, message: message).followsAppTheme() }
            .sheet(item: $reporting) { message in
                ReportSheet(api: api, subject: .message, subjectId: message.id, title: "Report message", note: Chat.reportNote(inClub: model.isClub))
            }
            .asksFirst("Delete your message?", about: $deleting, confirm: "Delete", message: "It goes for everyone.") { message in
                Task { await model.delete(message) }
            }
            .screenConfirmation("Block \(model.name)?", isPresented: $blocking) {
                Button("Block", role: .destructive) {
                    Task { if await model.block() { dismiss() } }
                }
            } message: {
                Text("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
            }
            .settingsSheet(isPresented: $showsSettings, api: api)
    }

    /// With a friend, once something has been said and while there can be more. A club's own page
    /// asks for its chat.
    @ViewBuilder private var askForAlerts: some View {
        if let conversation = model.conversation, conversation.friend != nil, !model.items.isEmpty, Chat.writingNote(conversation.writing, name: model.name) == nil {
            PushAskBanner(name: model.name)
                .padding(.horizontal, Self.margin)
        }
    }

    /// The box to write in, or why there isn't one.
    @ViewBuilder private var foot: some View {
        if let conversation = model.conversation {
            if let note = Chat.writingNote(conversation.writing, name: model.name) {
                VStack(spacing: 4) {
                    Text(note).font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                    if conversation.writing == .offMe {
                        Button("Open Settings") { showsSettings = true }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.pageAccent)
                            .frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            } else {
                ChatComposer(name: model.name, books: model.books, reply: $reply) { body, book in
                    model.send(body, reply: reply, book: book)
                }
            }
        }
    }

    private var more: some View {
        Menu {
            Group {
                if let club = model.conversation?.club {
                    NavigationLink(value: ClubRoute.club(club.id)) { Label("Open the club", systemImage: "person.3") }
                } else if let friend = model.conversation?.friend {
                    NavigationLink(value: PersonRoute(username: friend.username)) { Label("View profile", systemImage: "person.crop.circle") }
                }
                let muted = model.conversation?.muted ?? false
                Button(muted ? "Unmute" : "Mute", systemImage: muted ? "bell" : "bell.slash") {
                    Task { await model.setMuted(!muted) }
                }
                if model.conversation?.friend != nil {
                    Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = true }
                }
            }
            .columnMenuItems()
        } label: {
            Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink).toolbarGlyph()
        }
        .accessibilityLabel("More")
        .columnToolbarMeasured("chat-more")
    }

    private func perform(_ action: MessageAction, _ message: ChatMessage) {
        switch action {
        case .reply: Motion.run { reply = message }
        case .edit: editing = message
        case .delete: deleting = message
        case .report: reporting = message
        }
    }
}

/// What a message's menu asks the page to do; the rest it does through the model.
enum MessageAction { case reply, edit, delete, report }

private extension View {
    /// A line under the navigation bar that the messages start below, on the bar's own ground.
    @ViewBuilder func topBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .top, spacing: 0) { bar().readableColumn(720) }
        } else {
            safeAreaInset(edge: .top, spacing: 0) { bar().readableColumn(720).background(Theme.frost).onCard() }
        }
    }
}

/// Who the chat is with, floating over it: the friend's photo or the book the club is reading, and
/// the name. A tap opens the friend's page, or the club's.
private struct ChatTitle: View {
    let conversation: Conversation
    /// How wide it may be, all of it.
    let room: CGFloat

    /// What Back and More leave between them on an iPhone where they stand in the bar.
    static func room(in page: CGFloat) -> CGFloat { min(420, max(180, page - 144)) }

    var body: some View {
        Group {
            if let club = conversation.club {
                NavigationLink(value: ClubRoute.club(club.id)) { label }.accessibilityHint("Opens the club")
            } else if let friend = conversation.friend {
                NavigationLink(value: PersonRoute(username: friend.username)) { label }.accessibilityHint("Opens their page")
            } else {
                label
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        // It stands in the bar, which doesn't grow with the text.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var label: some View {
        NoWiderThan(width: room) { pieces }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private var pieces: some View {
        HStack(spacing: 6) {
            if let book = conversation.club?.book {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 28).accessibilityHidden(true)
            } else {
                AvatarImage(url: conversation.friend?.avatarUrl, name: conversation.name)
                    .frame(width: 40, height: 40)
                    // Its tint is see-through, and messages pass behind it.
                    .background(Theme.bg, in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(conversation.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.85)
                if let detail = Chat.subtitle(conversation) {
                    // Where the whole line doesn't fit, the book alone says more than half of both.
                    ViewThatFits(in: .horizontal) {
                        Text(detail)
                        Text(Chat.subtitle(conversation, short: true) ?? detail)
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.inkMuted)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .modifier(FloatingPane())
        }
    }
}

/// As wide as what's in it, up to `width`, also when nothing says how much room there is: a
/// navigation bar asks its title that way, and a frame would answer with the title's full length.
private struct NoWiderThan: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let room = ProposedViewSize(width: min(proposal.width ?? width, width), height: proposal.height)
        return subviews.first?.sizeThatFits(room) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The glass under words that messages pass behind.
private struct FloatingPane: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.themedGlass(in: Capsule(), interactive: true)
        } else {
            content.background(Theme.frost, in: Capsule()).overlay(Capsule().strokeBorder(Theme.line)).onCard()
        }
    }
}

/// How far the chat is pulled left, to show when each message was sent: 0, or 1 for all the way.
/// Read only by the two modifiers below, so a finger moving draws nothing else again.
@MainActor @Observable private final class SentTimes {
    static let reach: CGFloat = 56
    private(set) var pull: CGFloat = 0

    func drag(_ dx: CGFloat) { pull = min(1, max(0, -dx / Self.reach)) }

    func letGo() { Motion.run { pull = 0 } }
}

private struct PulledForTimes: ViewModifier {
    let times: SentTimes

    func body(content: Content) -> some View { content.offset(x: -times.pull * SentTimes.reach) }
}

private struct ShowsWithPull: ViewModifier {
    let times: SentTimes

    func body(content: Content) -> some View { content.opacity(times.pull) }
}

/// The messages themselves, oldest at the top.
private struct MessageList: View {
    let model: ChatModel
    let perform: (MessageAction, ChatMessage) -> Void
    /// The row at the foot of what's showing.
    @State private var place: String?
    /// Where that row was as earlier messages came in above, so it can go back there: the list
    /// itself would stay at its top, now somewhere else in the chat.
    @State private var held: CGRect?
    @State private var height: CGFloat = 0
    /// Not in the first moment: until the chat has moved to its foot, its top is on screen.
    @State private var settled = false
    @State private var times = SentTimes()
    /// The newest message is to stay in sight while the room for the list changes: as the chat opens
    /// and the box takes its place, and as the keyboard comes up. Left to itself a long list keeps
    /// its top in place instead, and the box or the keyboard hides the foot.
    @State private var keepsFoot = true

    /// Rows between the one at the foot of the screen and the newest.
    private func behind(_ row: String?) -> Int {
        guard let row, let i = model.items.lastIndex(where: { $0.id == row }) else { return 0 }
        return model.items.count - 1 - i
    }

    var body: some View {
        ScrollViewReader { list in
            ScrollView {
                LazyVStack(spacing: 0) {
                    start
                    ForEach(model.items) { item in
                        let holdsPlace = model.loadingOlder && item.id == place
                        ChatItemView(item: item, model: model, perform: perform) { id in
                            guard let row = model.row(of: id) else { return }
                            // In the middle: at the foot, "Latest messages" would cover it.
                            Motion.run { list.scrollTo(row, anchor: .center) }
                        }
                        .overlay(alignment: .trailing) { sentTime(item) }
                        .onGeometryChange(for: CGRect?.self) { row in
                            holdsPlace ? row.frame(in: .scrollView) : nil
                        } action: { frame in
                            if let frame { held = frame }
                        }
                    }
                }
                .scrollTargetLayout()
                .modifier(PulledForTimes(times: times))
                .padding(.horizontal, ChatView.margin)
                .padding(.vertical, 12)
                .readableColumn(720)
                // A short chat sits at the foot, by the box you write in.
                .frame(minHeight: height, alignment: .bottom)
                .contentShape(Rectangle())
                .modifier(SidewaysSwipe(leftOnly: true, changed: { times.drag($0) }, ended: { _, _ in times.letGo() }))
            }
            .scrollPosition(id: $place, anchor: .bottom)
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            .overlay(alignment: .bottom) {
                if behind(place) > 8 {
                    Button("Latest messages") { toNewest() }
                        .buttonStyle(.pillSecondary)
                        // Messages pass behind it.
                        .background(Theme.frost, in: Capsule())
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }
            }
            .settles(on: behind(place) > 8)
            .onChange(of: model.items.last?.id) { old, _ in
                // Someone reading further up stays there; whoever is at the foot follows along, and so
                // does whoever just wrote.
                let mine = if case .outgoing = model.items.last { true } else { false }
                if mine || place == nil || place == old || behind(place) <= 2 { toNewest() }
            }
            .onChange(of: model.items.first?.id) { stay(in: list) }
            // Before the list gets shorter: after it, the row at its foot can already be another one.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keepsFoot = behind(place) == 0
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                showFoot(in: list)
                keepsFoot = false
            }
            .onChange(of: height) { showFoot(in: list) }
            .task {
                try? await Task.sleep(for: .milliseconds(100))
                showFoot(in: list)
                try? await Task.sleep(for: .milliseconds(500))
                // Whoever has scrolled up by now stays where they went.
                if behind(place) == 0 { showFoot(in: list) }
                keepsFoot = false
                settled = true
            }
        }
    }

    /// When a message was sent: just past the right edge, until you swipe the chat left.
    @ViewBuilder private func sentTime(_ item: ChatModel.Item) -> some View {
        if case .row(.message(let message, _)) = item {
            Text(Chat.time(message))
                .font(.caption2)
                .foregroundStyle(Theme.inkMuted)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .fixedSize()
                .alignmentGuide(.trailing) { $0[.leading] - 8 }
                .modifier(ShowsWithPull(times: times))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Puts the row at the foot back where it was, once earlier messages are in above it.
    private func stay(in list: ScrollViewProxy) {
        guard let place, let held, held.height < height else { return }
        list.scrollTo(place, anchor: UnitPoint(x: 0, y: held.minY / (height - held.height)))
        self.held = nil
    }

    private func showFoot(in list: ScrollViewProxy) {
        guard keepsFoot, let last = model.items.last?.id else { return }
        if settled {
            Motion.run { list.scrollTo(last, anchor: .bottom) }
        } else {
            list.scrollTo(last, anchor: .bottom)
        }
    }

    private func toNewest() {
        guard let last = model.items.last?.id else { return }
        Motion.run { place = last }
    }

    @ViewBuilder private var start: some View {
        if model.hasOlder {
            Button(model.loadingOlder ? "Loading…" : "Earlier messages") { Task { await model.loadOlder() } }
                .buttonStyle(.smallPill)
                .disabled(model.loadingOlder)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                // As you reach the top, without a tap.
                .task(id: settled && !model.loadingOlder && !model.olderFailed) {
                    guard settled, !model.loadingOlder, !model.olderFailed else { return }
                    await model.loadOlder()
                }
        } else if let conversation = model.conversation {
            Text(Chat.intro(conversation) + " Hold a message to react, reply or report it.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
        }
    }
}

/// Changing what a message says.
private struct EditMessageSheet: View {
    let model: ChatModel
    let message: ChatMessage
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var saving = false
    @State private var error: FormError?

    init(model: ChatModel, message: ChatMessage) {
        self.model = model
        self.message = message
        _text = State(initialValue: message.body ?? "")
    }

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Message", text: $text, axis: .vertical).lineLimit(4 ... 14).glassField()
                    FormErrorText(error)
                }
                .padding(20)
            }
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle("Edit message")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save() }
                        .disabled(words.isEmpty || words.count > Chat.messageLimit || saving)
                }
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(text, from: message.body ?? ""))
        .presentationDetents([.medium, .large])
    }

    private func save() {
        saving = true
        Task {
            do {
                try await model.edit(message, body: words)
                dismiss()
            } catch {
                self.error = FormError("Couldn't save that edit. " + ErrorText.reason(error, unknown: "Try again."))
            }
            saving = false
        }
    }
}

private extension View {
    /// Hides the bottom tab bar, for a page that takes its place.
    func withoutTabBar() -> some View {
        toolbar(.hidden, for: .tabBar).background { TabBarStaysHidden() }
    }
}

/// iOS brings a hidden tab bar back when a Duo with the page open goes from the side column to a
/// bar at the bottom, just after SwiftUI has said `.hidden`, and saying it again changes nothing.
/// So this hides it again as the page is laid out around it. SwiftUI doesn't know, and wouldn't
/// show it for the page under this one, so this gives it back as the page leaves.
private struct TabBarStaysHidden: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Keeper { Keeper() }

    func updateUIViewController(_ keeper: Keeper, context: Context) {
        keeper.railShowing = context.environment.usesSideColumn
    }

    final class Keeper: UIViewController {
        /// The rail draws the tabs, so the bar stays hidden whatever page is showing.
        var railShowing = false
        private var pageShowing = false
        private var hidByHand = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            pageShowing = true
        }

        /// Also after a swipe back that was let go of.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            hideAgain()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            hideAgain()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            pageShowing = false
            guard #available(iOS 18.0, *), hidByHand, !railShowing else { return }
            hidByHand = false
            tabBarController?.setTabBarHidden(false, animated: animated)
        }

        private func hideAgain() {
            guard #available(iOS 18.0, *), pageShowing, let tabs = tabBarController, !tabs.isTabBarHidden else { return }
            tabs.setTabBarHidden(true, animated: false)
            hidByHand = true
        }
    }
}
